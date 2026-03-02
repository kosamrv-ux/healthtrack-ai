defmodule Healthtrack.Vitals do
  @moduledoc """
  Context for vitals readings: ingest, query, and aggregation.
  Triggers alert evaluation asynchronously via Oban after each ingest.
  """

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Vitals.VitalsReading
  alias Healthtrack.Workers.AlertEvaluationWorker
  alias Healthtrack.Cache.QueryCache

  # ---------------------------------------------------------------------------
  # Ingest
  # ---------------------------------------------------------------------------

  @doc """
  Create a vitals reading from a wearable webhook payload.
  On success, enqueues an alert evaluation job and returns {:ok, reading}.
  This is the hot path — kept as fast as possible (single DB insert + Oban enqueue).
  """
  def ingest_wearable_reading(patient_id, device_id, attrs) do
    attrs_with_ids = Map.merge(attrs, %{
      patient_id: patient_id,
      wearable_device_id: device_id
    })

    Repo.transact(fn ->
      with {:ok, reading} <-
             %VitalsReading{}
             |> VitalsReading.wearable_ingest_changeset(attrs_with_ids)
             |> Repo.insert(),
           {:ok, _job} <-
             %{reading_id: reading.id, patient_id: patient_id, recorded_at: reading.recorded_at}
             |> AlertEvaluationWorker.new(queue: :alerts)
             |> Oban.insert() do
        # Invalidate cached latest vitals so the next read reflects the new data
        QueryCache.invalidate_latest_vitals(patient_id)
        QueryCache.invalidate_patient_context(patient_id)
        {:ok, reading}
      end
    end)
  end

  @doc """
  Create a manual vitals entry by a clinician.
  """
  def create_manual_reading(patient_id, attrs) do
    attrs_with_id = Map.put(attrs, :patient_id, patient_id)

    %VitalsReading{}
    |> VitalsReading.manual_entry_changeset(attrs_with_id)
    |> Repo.insert()
    |> tap(fn
      {:ok, reading} ->
        Logger.info("vitals.manual_entry", patient_id: patient_id, reading_id: reading.id)
      _ ->
        :ok
    end)
  end

  # ---------------------------------------------------------------------------
  # Queries
  # ---------------------------------------------------------------------------

  @doc """
  List vitals readings for a patient within a time range.
  Supports downsampling to reduce data points for chart rendering.

  Options:
    - from: DateTime (required)
    - to: DateTime (required)
    - vital_signs: list of strings (nil = all)
    - resolution: nil | "5m" | "15m" | "1h" | "6h"
  """
  def list_readings(patient_id, opts) do
    from_dt = opts[:from] || raise ArgumentError, "from is required"
    to_dt = opts[:to] || raise ArgumentError, "to is required"

    if DateTime.diff(to_dt, from_dt) > 30 * 24 * 3600 do
      raise ArgumentError, "time range cannot exceed 30 days"
    end

    base_query =
      from(v in VitalsReading,
        where: v.patient_id == ^patient_id,
        where: v.recorded_at >= ^from_dt,
        where: v.recorded_at <= ^to_dt,
        order_by: [asc: v.recorded_at]
      )

    query = apply_vital_sign_filter(base_query, opts[:vital_signs])

    case opts[:resolution] do
      nil ->
        Repo.all(query)

      resolution ->
        downsample_query(query, patient_id, from_dt, to_dt, resolution)
    end
  end

  @doc """
  Get the most recent reading for each vital sign for a patient.
  Returns a map of %{vital_sign => latest_value}.
  """
  def get_latest_readings(patient_id) do
    QueryCache.get_or_fetch_latest_vitals(patient_id, fn ->
      do_get_latest_readings(patient_id)
    end)
  end

  defp do_get_latest_readings(patient_id) do
    # DISTINCT ON is more efficient than ORDER BY + LIMIT 50 full scan.
    # We rely on the (patient_id, recorded_at DESC) index added in migration
    # 20260302_add_vitals_performance_indexes.
    from(v in VitalsReading,
      where: v.patient_id == ^patient_id,
      order_by: [desc: v.recorded_at],
      limit: 50
    )
    |> Repo.all()
    |> Enum.reduce(%{}, fn reading, acc ->
      reading
      |> VitalsReading.vital_values()
      |> Enum.reduce(acc, fn {k, v}, inner_acc ->
        if Map.has_key?(inner_acc, k), do: inner_acc, else: Map.put(inner_acc, k, v)
      end)
    end)
    |> then(fn latest ->
      {:ok, latest}
    end)
  end

  @doc """
  Get readings that breached an alert rule threshold (used by alert evaluation).
  Returns the count of recent consecutive readings that match the condition.
  """
  def count_consecutive_breaches(patient_id, vital_sign, condition, threshold, since) do
    atom_field = String.to_existing_atom(vital_sign)

    query =
      from(v in VitalsReading,
        where: v.patient_id == ^patient_id,
        where: not is_nil(field(v, ^atom_field)),
        where: v.recorded_at >= ^since,
        order_by: [desc: v.recorded_at],
        limit: 10,
        select: field(v, ^atom_field)
      )

    values = Repo.all(query)

    Enum.take_while(values, fn val ->
      numeric_val = Decimal.to_float(Decimal.new("#{val}"))
      apply_condition(numeric_val, condition, Decimal.to_float(Decimal.new("#{threshold}")))
    end)
    |> length()
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp apply_vital_sign_filter(query, nil), do: query

  defp apply_vital_sign_filter(query, vital_signs) when is_list(vital_signs) do
    # Filter readings that have at least one of the requested vitals populated
    # This is a dynamic OR across selected columns
    conditions =
      Enum.reduce(vital_signs, false, fn vs, acc ->
        atom = String.to_existing_atom(vs)
        dynamic([v], not is_nil(field(v, ^atom)) or ^acc)
      end)

    where(query, ^conditions)
  end

  defp downsample_query(query, patient_id, from_dt, to_dt, resolution) do
    # For downsampling we use PostgreSQL's date_trunc with avg aggregation.
    # This is expressed via raw fragment for clarity.
    interval =
      case resolution do
        "5m" -> "5 minutes"
        "15m" -> "15 minutes"
        "1h" -> "1 hour"
        "6h" -> "6 hours"
        _ -> raise ArgumentError, "invalid resolution: #{resolution}"
      end

    Repo.all(
      from(v in subquery(query),
        group_by: fragment("date_trunc('minute', ?) - (EXTRACT(MINUTE FROM ?) % ?) * INTERVAL '1 minute'",
                           v.recorded_at, v.recorded_at, ^String.replace(interval, " minutes", "") |> String.to_integer()),
        select: %{
          bucket: fragment("date_trunc('minute', ?) - (EXTRACT(MINUTE FROM ?) % ?) * INTERVAL '1 minute'",
                            v.recorded_at, v.recorded_at, 5),
          avg_heart_rate: avg(v.heart_rate_bpm),
          avg_spo2: avg(v.spo2_pct),
          avg_systolic: avg(v.systolic_bp_mmhg),
          avg_diastolic: avg(v.diastolic_bp_mmhg),
          avg_resp_rate: avg(v.respiratory_rate_rpm),
          avg_temp: avg(v.temperature_celsius),
          count: count(v.id)
        }
      )
    )
  end

  defp apply_condition(value, ">", threshold), do: value > threshold
  defp apply_condition(value, ">=", threshold), do: value >= threshold
  defp apply_condition(value, "<", threshold), do: value < threshold
  defp apply_condition(value, "<=", threshold), do: value <= threshold
  defp apply_condition(value, "=", threshold), do: value == threshold
end
