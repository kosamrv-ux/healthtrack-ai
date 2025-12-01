defmodule HealthtrackWeb.MedicationController do
  @moduledoc "CRUD endpoints for medication schedules."

  use HealthtrackWeb, :controller

  alias Healthtrack.{Medications, Patients}

  action_fallback HealthtrackWeb.FallbackController

  def index(conn, %{"patient_id" => patient_id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id) do
      schedules = Medications.list_active_schedules(patient_id)

      conn
      |> put_status(:ok)
      |> json(%{data: Enum.map(schedules, &serialize_schedule/1)})
    end
  end

  def create(conn, %{"patient_id" => patient_id, "medication" => med_params}) do
    actor = conn.assigns.current_account

    if actor.role not in ["admin", "doctor"] do
      conn
      |> put_status(:forbidden)
      |> json(%{errors: [%{code: "FORBIDDEN", message: "Only doctors and admins can prescribe medications"}]})
    else
      with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
           {:ok, schedule} <- Medications.create_schedule(patient_id, actor, med_params) do
        conn
        |> put_status(:created)
        |> json(%{data: serialize_schedule(schedule)})
      end
    end
  end

  def update(conn, %{"patient_id" => patient_id, "id" => id, "medication" => params}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
         {:ok, schedule} <- Medications.update_schedule(id, params) do
      conn |> put_status(:ok) |> json(%{data: serialize_schedule(schedule)})
    end
  end

  def delete(conn, %{"patient_id" => patient_id, "id" => id, "medication" => params}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
         {:ok, _} <- Medications.discontinue_schedule(id, params["reason"]) do
      send_resp(conn, :no_content, "")
    end
  end

  defp serialize_schedule(s) do
    %{
      id: s.id,
      patient_id: s.patient_id,
      drug_name: s.drug_name,
      drug_code: s.drug_code,
      dosage_amount: Decimal.to_string(s.dosage_amount),
      dosage_unit: s.dosage_unit,
      route: s.route,
      frequency: s.frequency,
      start_date: Date.to_iso8601(s.start_date),
      end_date: s.end_date && Date.to_iso8601(s.end_date),
      reminder_enabled: s.reminder_enabled,
      status: s.status
    }
  end
end
