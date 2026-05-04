defmodule HealthtrackWeb.V2.VitalsController do
  @moduledoc """
  API v2 vitals endpoint.

  Changes from v1:
  - Unified `items` + `meta` envelope (consistent with all v2 endpoints)
  - `recorded_at` is always ISO-8601 UTC (v1 returned local-tz strings in some edge cases)
  - `unit` field included per vital type
  - Stats endpoint returns p50/p95 in addition to mean/stddev
  - Device source included in each reading
  """

  use HealthtrackWeb, :controller

  import Ecto.Query
  alias Healthtrack.{Repo, Vitals}
  alias Healthtrack.Vitals.VitalsReading

  action_fallback HealthtrackWeb.FallbackController

  @vital_units %{
    "heart_rate"       => "bpm",
    "systolic_bp"      => "mmHg",
    "diastolic_bp"     => "mmHg",
    "oxygen_saturation" => "%",
    "temperature"      => "°C",
    "respiratory_rate" => "breaths/min",
    "blood_glucose"    => "mg/dL"
  }

  # GET /api/v2/patients/:patient_id/vitals
  def index(conn, %{"patient_id" => patient_id} = params) do
    org_id   = conn.assigns.org_id
    page     = max(1, parse_int(params["page"], 1))
    per_page = min(500, parse_int(params["per_page"], 50))

    query =
      VitalsReading
      |> where([v], v.patient_id == ^patient_id and v.org_id == ^org_id)
      |> maybe_filter_vital_type(params["vital_type"])
      |> maybe_filter_range(params["from"], params["to"])
      |> order_by([v], desc: v.recorded_at)

    total    = Repo.aggregate(query, :count)
    readings = query |> limit(^per_page) |> offset(^((page - 1) * per_page)) |> Repo.all()

    json(conn, %{
      items: Enum.map(readings, &format_reading_v2/1),
      meta: %{
        total: total,
        page: page,
        per_page: per_page,
        total_pages: ceil_div(total, per_page),
        patient_id: patient_id
      }
    })
  end

  # GET /api/v2/patients/:patient_id/vitals/stats
  def stats(conn, %{"patient_id" => patient_id} = params) do
    org_id = conn.assigns.org_id
    hours  = parse_int(params["hours"], 24)

    cutoff = DateTime.add(DateTime.utc_now(), -hours * 3600, :second)

    readings =
      VitalsReading
      |> where([v], v.patient_id == ^patient_id and v.org_id == ^org_id and v.recorded_at >= ^cutoff)
      |> Repo.all()

    stats = compute_stats(readings)

    json(conn, %{
      data: %{
        patient_id:  patient_id,
        window_hours: hours,
        reading_count: length(readings),
        vitals: stats
      }
    })
  end

  # ---------------------------------------------------------------------------
  # Filters
  # ---------------------------------------------------------------------------

  defp maybe_filter_vital_type(q, nil), do: q
  defp maybe_filter_vital_type(q, t),   do: where(q, [v], v.vital_type == ^t)

  defp maybe_filter_range(q, nil, nil), do: q
  defp maybe_filter_range(q, from_str, nil) do
    case parse_dt(from_str) do
      nil -> q
      dt  -> where(q, [v], v.recorded_at >= ^dt)
    end
  end
  defp maybe_filter_range(q, from_str, to_str) do
    q
    |> maybe_filter_range(from_str, nil)
    |> then(fn qq ->
      case parse_dt(to_str) do
        nil -> qq
        dt  -> where(qq, [v], v.recorded_at <= ^dt)
      end
    end)
  end

  defp parse_dt(nil), do: nil
  defp parse_dt(s) do
    case DateTime.from_iso8601(s) do
      {:ok, dt, _} -> dt
      _ -> nil
    end
  end

  # ---------------------------------------------------------------------------
  # Stats computation
  # ---------------------------------------------------------------------------

  defp compute_stats(readings) do
    readings
    |> Enum.group_by(& &1.vital_type)
    |> Enum.map(fn {type, rs} ->
      values = Enum.map(rs, & &1.value)
      sorted = Enum.sort(values)
      n      = length(values)
      mean   = if n > 0, do: Enum.sum(values) / n, else: nil
      stddev = if n > 1, do: :math.sqrt(Enum.sum(Enum.map(values, fn v -> :math.pow(v - mean, 2) end)) / (n - 1)), else: nil
      p50    = percentile(sorted, 50)
      p95    = percentile(sorted, 95)

      {type, %{
        count:  n,
        min:    List.first(sorted),
        max:    List.last(sorted),
        mean:   mean && Float.round(mean, 2),
        stddev: stddev && Float.round(stddev, 2),
        p50:    p50,
        p95:    p95,
        unit:   Map.get(@vital_units, type, "")
      }}
    end)
    |> Enum.into(%{})
  end

  defp percentile([], _), do: nil
  defp percentile(sorted, pct) do
    idx = round(pct / 100 * (length(sorted) - 1))
    Enum.at(sorted, idx)
  end

  # ---------------------------------------------------------------------------
  # Formatters
  # ---------------------------------------------------------------------------

  defp format_reading_v2(r) do
    %{
      id:          r.id,
      vital_type:  r.vital_type,
      value:       r.value,
      unit:        Map.get(@vital_units, r.vital_type, ""),
      recorded_at: DateTime.to_iso8601(r.recorded_at),
      source:      r.source || "manual",
      device_id:   r.device_id,
      patient_id:  r.patient_id
    }
  end

  defp parse_int(nil, d), do: d
  defp parse_int(s, d) when is_binary(s) do
    case Integer.parse(s) do {n, _} -> n; :error -> d end
  end
  defp parse_int(n, _) when is_integer(n), do: n

  defp ceil_div(_, 0), do: 0
  defp ceil_div(a, b), do: div(a + b - 1, b)
end
