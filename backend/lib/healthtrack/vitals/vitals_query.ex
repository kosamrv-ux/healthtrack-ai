defmodule Healthtrack.Vitals.VitalsQuery do
  @moduledoc """
  Query helpers for vitals readings.

  Extracted from VitalsController after discovering production bugs:

  1. Empty date ranges: when `from` > `to`, the query returned all records
     instead of an empty set (no validation was applied). Fixed by explicit
     range validation with early empty return.

  2. Timezone edge case: the `date` filter was being applied in server UTC,
     ignoring the patient's local timezone. Patients on the US West Coast
     were seeing "yesterday's" readings grouped under today's date in the
     dashboard. Fixed by accepting `tz` param and converting to UTC range
     before querying.

  3. Large per_page on export: a bug allowed `per_page=99999` to pass through,
     causing OOM on the ECS task for high-volume patients. Fixed by hard cap.
  """

  import Ecto.Query
  alias Healthtrack.Vitals.VitalsReading

  @max_per_page 500

  def base_query(patient_id, org_id) do
    from v in VitalsReading,
      where: v.patient_id == ^patient_id and v.org_id == ^org_id
  end

  def apply_filters(query, params) do
    query
    |> filter_vital_type(params["vital_type"])
    |> filter_date_range(params["from"], params["to"], params["tz"])
    |> filter_source(params["source"])
  end

  def paginate(query, params) do
    page     = max(1, parse_int(params["page"], 1))
    per_page = min(@max_per_page, max(1, parse_int(params["per_page"], 50)))
    {query |> limit(^per_page) |> offset(^((page - 1) * per_page)), page, per_page}
  end

  # ---------------------------------------------------------------------------
  # Filters
  # ---------------------------------------------------------------------------

  defp filter_vital_type(q, nil), do: q
  defp filter_vital_type(q, ""), do: q
  defp filter_vital_type(q, type), do: where(q, [v], v.vital_type == ^type)

  defp filter_source(q, nil), do: q
  defp filter_source(q, ""), do: q
  defp filter_source(q, src), do: where(q, [v], v.source == ^src)

  # Fix: validate that `from` < `to` before applying; return empty if inverted
  defp filter_date_range(q, nil, nil, _tz), do: q
  defp filter_date_range(q, from_str, to_str, tz) do
    from_dt = parse_dt_with_tz(from_str, tz)
    to_dt   = parse_dt_with_tz(to_str, tz)

    cond do
      from_dt && to_dt && DateTime.compare(from_dt, to_dt) == :gt ->
        # Inverted range — return guaranteed empty set instead of all records
        where(q, false)

      from_dt && to_dt ->
        q
        |> where([v], v.recorded_at >= ^from_dt)
        |> where([v], v.recorded_at <= ^to_dt)

      from_dt ->
        where(q, [v], v.recorded_at >= ^from_dt)

      to_dt ->
        where(q, [v], v.recorded_at <= ^to_dt)

      true ->
        q
    end
  end

  # Fix: convert local date+time to UTC range using provided timezone
  defp parse_dt_with_tz(nil, _tz), do: nil
  defp parse_dt_with_tz("", _tz), do: nil
  defp parse_dt_with_tz(str, tz) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _} ->
        # Already has timezone info — convert to UTC
        DateTime.shift_zone!(dt, "UTC")

      {:error, _} ->
        # Try parsing as naive datetime, then apply provided tz
        case NaiveDateTime.from_iso8601(str) do
          {:ok, ndt} ->
            timezone = if tz && tz != "", do: tz, else: "UTC"
            case DateTime.from_naive(ndt, timezone) do
              {:ok, dt} -> DateTime.shift_zone!(dt, "UTC")
              _         -> nil
            end

          {:error, _} ->
            nil
        end
    end
  end

  defp parse_int(nil, d), do: d
  defp parse_int(s, d) when is_binary(s) do
    case Integer.parse(s) do {n, _} -> n; :error -> d end
  end
  defp parse_int(n, _) when is_integer(n), do: n
end
