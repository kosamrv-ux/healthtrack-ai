defmodule HealthtrackWeb.V2.PatientsController do
  @moduledoc """
  API v2 patients endpoint.

  Changes from v1:
  - Envelope changed from `data: [...]` to `{items: [...], meta: {...}}`
  - Patient fields normalized: `full_name` replaces `name`, `date_of_birth` replaces `dob`
  - Included `risk_score` and `last_vital_at` in list response (no extra request needed)
  - Consistent ISO-8601 datetimes (v1 used Unix timestamps in some fields)
  - Filtering by `status`, `risk_level`, `assigned_doctor_id` supported directly
  """

  use HealthtrackWeb, :controller

  import Ecto.Query
  alias Healthtrack.{Repo, Patients}
  alias Healthtrack.Patients.Patient

  action_fallback HealthtrackWeb.FallbackController

  # GET /api/v2/patients
  def index(conn, params) do
    org_id = conn.assigns.org_id

    page     = max(1, parse_int(params["page"], 1))
    per_page = min(100, parse_int(params["per_page"], 25))

    query =
      Patient
      |> where([p], p.org_id == ^org_id)
      |> maybe_filter_status(params["status"])
      |> maybe_filter_risk(params["risk_level"])
      |> maybe_filter_doctor(params["assigned_doctor_id"])
      |> maybe_search(params["q"])
      |> order_by([p], asc: p.last_name, asc: p.first_name)

    total   = Repo.aggregate(query, :count)
    patients = query |> limit(^per_page) |> offset(^((page - 1) * per_page)) |> Repo.all()

    json(conn, %{
      items: Enum.map(patients, &format_patient_v2/1),
      meta: %{
        total: total,
        page: page,
        per_page: per_page,
        total_pages: ceil_div(total, per_page)
      }
    })
  end

  # GET /api/v2/patients/:id
  def show(conn, %{"id" => id}) do
    org_id = conn.assigns.org_id

    case Repo.get_by(Patient, id: id, org_id: org_id) do
      nil     -> {:error, :not_found}
      patient ->
        patient = Repo.preload(patient, [:vitals_readings, :medications, :alerts])
        json(conn, %{item: format_patient_v2_detail(patient)})
    end
  end

  # ---------------------------------------------------------------------------
  # Filters
  # ---------------------------------------------------------------------------

  defp maybe_filter_status(q, nil), do: q
  defp maybe_filter_status(q, s),   do: where(q, [p], p.status == ^s)

  defp maybe_filter_risk(q, nil), do: q
  defp maybe_filter_risk(q, level) do
    case level do
      "high"   -> where(q, [p], p.risk_score >= 70)
      "medium" -> where(q, [p], p.risk_score >= 40 and p.risk_score < 70)
      "low"    -> where(q, [p], p.risk_score < 40)
      _        -> q
    end
  end

  defp maybe_filter_doctor(q, nil), do: q
  defp maybe_filter_doctor(q, id),  do: where(q, [p], p.assigned_doctor_id == ^id)

  defp maybe_search(q, nil), do: q
  defp maybe_search(q, ""),  do: q
  defp maybe_search(q, term) do
    like = "%#{String.replace(term, "%", "\\%")}%"
    where(q, [p], ilike(p.first_name, ^like) or ilike(p.last_name, ^like) or ilike(p.mrn, ^like))
  end

  # ---------------------------------------------------------------------------
  # Formatters
  # ---------------------------------------------------------------------------

  defp format_patient_v2(p) do
    %{
      id:                  p.id,
      full_name:           "#{p.first_name} #{p.last_name}",
      first_name:          p.first_name,
      last_name:           p.last_name,
      date_of_birth:       p.date_of_birth && Date.to_iso8601(p.date_of_birth),
      mrn:                 p.mrn,
      status:              p.status,
      risk_score:          p.risk_score,
      risk_level:          risk_level(p.risk_score),
      assigned_doctor_id:  p.assigned_doctor_id,
      last_vital_at:       p.last_vital_at && DateTime.to_iso8601(p.last_vital_at),
      inserted_at:         DateTime.to_iso8601(p.inserted_at),
      updated_at:          DateTime.to_iso8601(p.updated_at)
    }
  end

  defp format_patient_v2_detail(p) do
    Map.merge(format_patient_v2(p), %{
      vitals_count:      length(p.vitals_readings),
      active_meds_count: Enum.count(p.medications, &(&1.active)),
      open_alerts_count: Enum.count(p.alerts, &(&1.status == "open"))
    })
  end

  defp risk_level(nil), do: "unknown"
  defp risk_level(score) when score >= 70, do: "high"
  defp risk_level(score) when score >= 40, do: "medium"
  defp risk_level(_), do: "low"

  defp parse_int(nil, default), do: default
  defp parse_int(s, default) when is_binary(s) do
    case Integer.parse(s) do
      {n, _} -> n
      :error -> default
    end
  end
  defp parse_int(n, _) when is_integer(n), do: n

  defp ceil_div(_, 0), do: 0
  defp ceil_div(a, b), do: div(a + b - 1, b)
end
