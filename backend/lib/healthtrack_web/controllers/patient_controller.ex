defmodule HealthtrackWeb.PatientController do
  @moduledoc """
  REST endpoints for patient CRUD operations.
  Authorization is delegated to the Patients context, which enforces
  role-based data scoping (doctors see only their patients, etc.).
  """

  use HealthtrackWeb, :controller

  alias Healthtrack.Patients
  alias HealthtrackWeb.{ErrorJSON, PatientJSON}

  action_fallback HealthtrackWeb.FallbackController

  @doc """
  GET /api/v1/patients

  List patients visible to the authenticated user.
  Supports filtering: ward, status, search (MRN prefix), page, per_page.
  """
  def index(conn, params) do
    actor = conn.assigns.current_account

    opts = [
      ward: params["ward"],
      status: params["status"],
      search: params["search"],
      page: parse_int(params["page"], 1),
      per_page: min(parse_int(params["per_page"], 25), 100)
    ]

    %{entries: patients, total: total, page: page, per_page: per_page, total_pages: total_pages} =
      Patients.list_patients(actor, opts)

    conn
    |> put_status(:ok)
    |> render(:index,
      patients: patients,
      meta: %{total: total, page: page, per_page: per_page, total_pages: total_pages}
    )
  end

  @doc """
  GET /api/v1/patients/:id

  Get a single patient with their latest vitals summary and active alert count.
  Writes an audit log entry for PHI access.
  """
  def show(conn, %{"id" => id}) do
    actor = conn.assigns.current_account

    with {:ok, patient} <- Patients.get_patient(actor, id) do
      conn
      |> put_status(:ok)
      |> render(:show, patient: patient)
    end
  end

  @doc """
  POST /api/v1/patients

  Create a new patient record. Only doctors and admins may do this.
  Required fields: mrn, first_name, last_name, date_of_birth.
  """
  def create(conn, %{"patient" => patient_params}) do
    actor = conn.assigns.current_account

    with {:ok, patient} <- Patients.create_patient(actor, patient_params) do
      conn
      |> put_status(:created)
      |> put_resp_header("location", ~p"/api/v1/patients/#{patient.id}")
      |> render(:show, patient: patient)
    end
  end

  @doc """
  PATCH /api/v1/patients/:id

  Update non-PHI administrative fields: ward, room_number, status, primary_doctor_id.
  PHI changes (name, DOB) require a separate elevated-privilege endpoint (not in MVP).
  """
  def update(conn, %{"id" => id, "patient" => patient_params}) do
    actor = conn.assigns.current_account

    with {:ok, patient} <- Patients.update_patient(actor, id, patient_params) do
      conn
      |> put_status(:ok)
      |> render(:show, patient: patient)
    end
  end

  @doc """
  DELETE /api/v1/patients/:id

  Soft-delete a patient record (sets deleted_at). Admin only.
  HIPAA retention rules prevent hard deletion until after the statutory retention period.
  """
  def delete(conn, %{"id" => id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.delete_patient(actor, id) do
      send_resp(conn, :no_content, "")
    end
  end

  # ---------------------------------------------------------------------------
  # Private helpers
  # ---------------------------------------------------------------------------

  defp parse_int(nil, default), do: default
  defp parse_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} when int > 0 -> int
      _ -> default
    end
  end
  defp parse_int(value, _default) when is_integer(value), do: value
end
