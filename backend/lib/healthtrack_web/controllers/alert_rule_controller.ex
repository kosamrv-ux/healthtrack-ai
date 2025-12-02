defmodule HealthtrackWeb.AlertRuleController do
  @moduledoc """
  CRUD endpoints for alert rules (thresholds per vital sign per patient).

  Only admins and doctors can create/update/delete rules.
  Nurses and patients can read rules that apply to them.
  """

  use HealthtrackWeb, :controller

  alias Healthtrack.{Alerts, Patients}

  action_fallback HealthtrackWeb.FallbackController

  @doc "GET /api/v1/patients/:patient_id/alert_rules"
  def index(conn, %{"patient_id" => patient_id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id) do
      rules = Alerts.list_alert_rules(patient_id)

      conn
      |> put_status(:ok)
      |> json(%{data: Enum.map(rules, &serialize_rule/1)})
    end
  end

  @doc "GET /api/v1/patients/:patient_id/alert_rules/:id"
  def show(conn, %{"patient_id" => patient_id, "id" => id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
         {:ok, rule} <- Alerts.get_alert_rule(id) do
      conn
      |> put_status(:ok)
      |> json(%{data: serialize_rule(rule)})
    end
  end

  @doc "POST /api/v1/patients/:patient_id/alert_rules"
  def create(conn, %{"patient_id" => patient_id, "alert_rule" => rule_params}) do
    actor = conn.assigns.current_account

    if actor.role not in ["admin", "doctor"] do
      conn
      |> put_status(:forbidden)
      |> json(%{errors: [%{code: "FORBIDDEN", message: "Only doctors and admins can create alert rules"}]})
    else
      with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
           {:ok, rule} <- Alerts.create_alert_rule(patient_id, actor, rule_params) do
        conn
        |> put_status(:created)
        |> json(%{data: serialize_rule(rule)})
      end
    end
  end

  @doc "PATCH /api/v1/patients/:patient_id/alert_rules/:id"
  def update(conn, %{"patient_id" => patient_id, "id" => id, "alert_rule" => params}) do
    actor = conn.assigns.current_account

    if actor.role not in ["admin", "doctor"] do
      conn
      |> put_status(:forbidden)
      |> json(%{errors: [%{code: "FORBIDDEN", message: "Only doctors and admins can update alert rules"}]})
    else
      with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
           {:ok, rule} <- Alerts.update_alert_rule(id, params) do
        conn
        |> put_status(:ok)
        |> json(%{data: serialize_rule(rule)})
      end
    end
  end

  @doc "DELETE /api/v1/patients/:patient_id/alert_rules/:id"
  def delete(conn, %{"patient_id" => patient_id, "id" => id}) do
    actor = conn.assigns.current_account

    if actor.role not in ["admin", "doctor"] do
      conn
      |> put_status(:forbidden)
      |> json(%{errors: [%{code: "FORBIDDEN", message: "Only doctors and admins can delete alert rules"}]})
    else
      with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
           {:ok, _} <- Alerts.delete_alert_rule(id) do
        send_resp(conn, :no_content, "")
      end
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp serialize_rule(rule) do
    %{
      id: rule.id,
      patient_id: rule.patient_id,
      vital_sign: rule.vital_sign,
      condition: rule.condition,
      threshold_value: Decimal.to_string(rule.threshold_value),
      severity: rule.severity,
      consecutive_breaches_required: rule.consecutive_breaches_required,
      enabled: rule.enabled,
      created_by_id: rule.created_by_id,
      inserted_at: DateTime.to_iso8601(rule.inserted_at)
    }
  end
end
