defmodule HealthtrackWeb.AlertController do
  @moduledoc "Alert event management endpoints."

  use HealthtrackWeb, :controller

  alias Healthtrack.Alerts
  alias Healthtrack.Patients

  action_fallback HealthtrackWeb.FallbackController

  @doc "GET /api/v1/alerts — all unacknowledged alerts for the current user's patients."
  def index(conn, _params) do
    actor = conn.assigns.current_account
    alerts = Alerts.list_unacknowledged_alerts(actor)

    conn
    |> put_status(:ok)
    |> json(%{data: Enum.map(alerts, &serialize_alert/1)})
  end

  @doc "GET /api/v1/patients/:patient_id/alerts — alerts for a specific patient."
  def patient_alerts(conn, %{"patient_id" => patient_id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id) do
      alerts = Alerts.list_active_alerts_for_patient(patient_id)

      conn
      |> put_status(:ok)
      |> json(%{data: Enum.map(alerts, &serialize_alert/1)})
    end
  end

  @doc "POST /api/v1/alerts/:id/acknowledge"
  def acknowledge(conn, %{"id" => alert_id}) do
    actor = conn.assigns.current_account

    with {:ok, alert} <- Alerts.acknowledge_alert(actor, alert_id) do
      conn
      |> put_status(:ok)
      |> json(%{data: serialize_alert(alert)})
    end
  end

  defp serialize_alert(alert) do
    %{
      id: alert.id,
      patient_id: alert.patient_id,
      alert_rule_id: alert.alert_rule_id,
      vital_sign: alert.vital_sign,
      severity: alert.severity,
      message: alert.message,
      actual_value: Decimal.to_string(alert.actual_value),
      threshold_value: Decimal.to_string(alert.threshold_value),
      triggered_at: DateTime.to_iso8601(alert.triggered_at),
      acknowledged_at: alert.acknowledged_at && DateTime.to_iso8601(alert.acknowledged_at),
      acknowledged_by_id: alert.acknowledged_by_id,
      resolved_at: alert.resolved_at && DateTime.to_iso8601(alert.resolved_at),
      escalation_count: alert.escalation_count
    }
  end
end
