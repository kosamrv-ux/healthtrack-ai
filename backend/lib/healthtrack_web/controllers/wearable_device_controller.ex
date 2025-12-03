defmodule HealthtrackWeb.WearableDeviceController do
  @moduledoc """
  Endpoints for listing and managing registered wearable devices per patient.

  OAuth tokens stored in the device record are encrypted with cloak_ecto
  and are never returned in API responses.
  """

  use HealthtrackWeb, :controller

  alias Healthtrack.{Wearables, Patients}

  action_fallback HealthtrackWeb.FallbackController

  @doc "GET /api/v1/patients/:patient_id/devices"
  def index(conn, %{"patient_id" => patient_id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id) do
      devices = Wearables.list_devices_for_patient(patient_id)

      conn
      |> put_status(:ok)
      |> json(%{data: Enum.map(devices, &serialize_device/1)})
    end
  end

  @doc "GET /api/v1/patients/:patient_id/devices/:id"
  def show(conn, %{"patient_id" => patient_id, "id" => id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
         {:ok, device} <- Wearables.get_device(id) do
      conn
      |> put_status(:ok)
      |> json(%{data: serialize_device(device)})
    end
  end

  @doc "POST /api/v1/patients/:patient_id/devices — register a new wearable device."
  def create(conn, %{"patient_id" => patient_id, "device" => device_params}) do
    actor = conn.assigns.current_account

    if actor.role not in ["admin", "doctor", "nurse"] do
      conn
      |> put_status(:forbidden)
      |> json(%{errors: [%{code: "FORBIDDEN", message: "Insufficient permissions to register devices"}]})
    else
      with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
           {:ok, device} <- Wearables.register_device(patient_id, device_params) do
        conn
        |> put_status(:created)
        |> json(%{data: serialize_device(device)})
      end
    end
  end

  @doc "DELETE /api/v1/patients/:patient_id/devices/:id — deactivate a device."
  def delete(conn, %{"patient_id" => patient_id, "id" => id}) do
    actor = conn.assigns.current_account

    if actor.role not in ["admin", "doctor"] do
      conn
      |> put_status(:forbidden)
      |> json(%{errors: [%{code: "FORBIDDEN", message: "Only doctors and admins can deactivate devices"}]})
    else
      with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
           {:ok, _} <- Wearables.deactivate_device(id) do
        send_resp(conn, :no_content, "")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Private — intentionally omits oauth_access_token and oauth_refresh_token
  # ---------------------------------------------------------------------------

  defp serialize_device(device) do
    %{
      id: device.id,
      patient_id: device.patient_id,
      vendor: device.vendor,
      device_model: device.device_model,
      device_external_id: device.device_external_id,
      active: device.active,
      last_synced_at: device.last_synced_at && DateTime.to_iso8601(device.last_synced_at),
      inserted_at: DateTime.to_iso8601(device.inserted_at)
    }
  end
end
