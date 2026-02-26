defmodule Healthtrack.Vitals.Aggregator do
  @moduledoc """
  Extracted aggregation and statistical analysis logic for vitals readings.

  Previously this logic was inlined in the Vitals context and in the
  AlertEvaluationWorker. Centralising it here:

    1. Removes duplication between the two call-sites.
    2. Makes the statistical functions independently testable.
    3. Provides a single place to tune windowing and downsampling strategies.

  ## Terminology

    - *bucket*  – a fixed-width time window used for downsampling/averaging.
    - *breach*  – a single reading that violates a threshold condition.
    - *streak*  – consecutive breaches ordered newest-first (used for sustained
                  alert evaluation, e.g. "SpO2 < 92 % for 3 readings in a row").
  """

  import Ecto.Query

  alias Healthtrack.Repo
  alias Healthtrack.Vitals.VitalsReading

  @valid_resolutions ~w(5m 15m 1h 6h)

  # ---------------------------------------------------------------------------
  # Public API
  # ---------------------------------------------------------------------------

  @doc """
  Returns the earliest and latest `recorded_at` timestamps for a patient's
  readings within the given range.  Useful for adaptive chart x-axis scaling.
  """
  @spec time_bounds(integer(), DateTime.t(), DateTime.t()) ::
          {:ok, {DateTime.t(), DateTime.t()}} | {:ok, :no_data}
  def time_bounds(patient_id, from_dt, to_dt) do
    result =
      from(v in VitalsReading,
        where: v.patient_id == ^patient_id,
        where: v.recorded_at >= ^from_dt,
        where: v.recorded_at <= ^to_dt,
        select: {min(v.recorded_at), max(v.recorded_at)}
      )
      |> Repo.one()

    case result do
      {nil, nil} -> {:ok, :no_data}
      {first, last} -> {:ok, {first, last}}
    end
  end

  @doc """
  Compute per-vital averages and standard deviations over the requested window.

  Returns a map of the form:

      %{
        heart_rate_bpm: %{mean: 72.4, stddev: 5.1, count: 288},
        spo2_pct:       %{mean: 97.8, stddev: 1.0, count: 288},
        ...
      }

  Only vital signs that have at least one non-null reading in the window are
  included in the output map.
  """
  @spec window_stats(integer(), DateTime.t(), DateTime.t()) :: map()
  def window_stats(patient_id, from_dt, to_dt) do
    vital_fields = VitalsReading.numeric_vital_fields()

    raw =
      from(v in VitalsReading,
        where: v.patient_id == ^patient_id,
        where: v.recorded_at >= ^from_dt,
        where: v.recorded_at <= ^to_dt
      )
      |> Repo.all()

    Enum.reduce(vital_fields, %{}, fn field, acc ->
      values =
        raw
        |> Enum.map(&Map.get(&1, field))
        |> Enum.reject(&is_nil/1)
        |> Enum.map(fn d -> Decimal.to_float(d) end)

      case values do
        [] ->
          acc

        _ ->
          n = length(values)
          mean = Enum.sum(values) / n
          variance = Enum.sum(Enum.map(values, fn v -> (v - mean) * (v - mean) end)) / n
          stddev = :math.sqrt(variance)

          Map.put(acc, field, %{mean: Float.round(mean, 2), stddev: Float.round(stddev, 2), count: n})
      end
    end)
  end

  @doc """
  Count consecutive readings (newest-first) that breach the given threshold
  condition for `vital_sign`.

  `condition` is one of `">", ">=", "<", "<=", "="`.

  Returns an integer — the length of the leading breach streak.  A value of 0
  means the most recent reading is within normal limits.
  """
  @spec consecutive_breach_count(
          patient_id :: integer(),
          vital_sign :: String.t(),
          condition :: String.t(),
          threshold :: number(),
          since :: DateTime.t(),
          limit :: pos_integer()
        ) :: non_neg_integer()
  def consecutive_breach_count(patient_id, vital_sign, condition, threshold, since, limit \\ 10) do
    atom_field = String.to_existing_atom(vital_sign)

    from(v in VitalsReading,
      where: v.patient_id == ^patient_id,
      where: not is_nil(field(v, ^atom_field)),
      where: v.recorded_at >= ^since,
      order_by: [desc: v.recorded_at],
      limit: ^limit,
      select: field(v, ^atom_field)
    )
    |> Repo.all()
    |> Enum.take_while(fn val ->
      numeric = Decimal.to_float(val)
      check_condition(numeric, condition, threshold / 1)
    end)
    |> length()
  end

  @doc """
  Downsample `readings` into fixed-width time buckets, returning averaged values
  per bucket.  Operates on an already-loaded list (no extra DB round-trip).

  `resolution` must be one of #{inspect(@valid_resolutions)}.

  Each returned map has the shape:

      %{bucket: ~U[...], averages: %{heart_rate_bpm: 72.0, ...}, sample_count: 3}
  """
  @spec downsample([VitalsReading.t()], String.t()) :: [map()]
  def downsample(readings, resolution) when resolution in @valid_resolutions do
    bucket_seconds = resolution_to_seconds(resolution)
    vital_fields = VitalsReading.numeric_vital_fields()

    readings
    |> Enum.group_by(fn r ->
      epoch = DateTime.to_unix(r.recorded_at)
      bucket_start = div(epoch, bucket_seconds) * bucket_seconds
      DateTime.from_unix!(bucket_start)
    end)
    |> Enum.map(fn {bucket, rs} ->
      averages =
        Enum.reduce(vital_fields, %{}, fn field, acc ->
          values =
            rs
            |> Enum.map(&Map.get(&1, field))
            |> Enum.reject(&is_nil/1)
            |> Enum.map(&Decimal.to_float/1)

          case values do
            [] -> acc
            _ -> Map.put(acc, field, Float.round(Enum.sum(values) / length(values), 2))
          end
        end)

      %{bucket: bucket, averages: averages, sample_count: length(rs)}
    end)
    |> Enum.sort_by(& &1.bucket, {:asc, DateTime})
  end

  def downsample(_readings, resolution),
    do: raise(ArgumentError, "invalid resolution #{inspect(resolution)}, must be one of #{inspect(@valid_resolutions)}")

  # ---------------------------------------------------------------------------
  # Private helpers
  # ---------------------------------------------------------------------------

  defp check_condition(value, ">", threshold), do: value > threshold
  defp check_condition(value, ">=", threshold), do: value >= threshold
  defp check_condition(value, "<", threshold), do: value < threshold
  defp check_condition(value, "<=", threshold), do: value <= threshold
  defp check_condition(value, "=", threshold), do: value == threshold

  defp resolution_to_seconds("5m"), do: 300
  defp resolution_to_seconds("15m"), do: 900
  defp resolution_to_seconds("1h"), do: 3_600
  defp resolution_to_seconds("6h"), do: 21_600
end
