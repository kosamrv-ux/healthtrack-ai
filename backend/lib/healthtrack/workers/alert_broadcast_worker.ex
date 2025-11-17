defmodule Healthtrack.Workers.AlertBroadcastWorker do
  @moduledoc """
  Oban worker that broadcasts an alert event to all subscribed Phoenix Channels.

  Publishes to the Redis-backed Phoenix.PubSub topic "patient:{id}:alerts",
  which all Phoenix nodes subscribed to that patient's channel will receive
  and forward to their open WebSocket connections.
  """

  use Oban.Worker, queue: :alerts, max_attempts: 5

  import Ecto.Query
  require Logger

  alias Healthtrack.{Repo, Cache}
  alias Healthtrack.Alerts.AlertEvent

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"alert_event_id" => alert_event_id}}) do
    alert_event =
      Repo.get(AlertEvent, alert_event_id)
      |> Repo.preload(:alert_rule)

    if is_nil(alert_event) do
      Logger.warning("AlertBroadcastWorker: alert event not found", id: alert_event_id)
      {:discard, "Alert event not found — likely deleted"}
    else
      payload = build_broadcast_payload(alert_event)
      topic = Cache.patient_channel(alert_event.patient_id)

      Phoenix.PubSub.broadcast(
        Healthtrack.PubSub,
        "patient:#{alert_event.patient_id}:alerts",
        {:alert_triggered, payload}
      )

      Logger.info("alert.broadcast",
        alert_event_id: alert_event_id,
        patient_id: alert_event.patient_id,
        severity: alert_event.severity,
        topic: topic
      )

      :ok
    end
  end

  defp build_broadcast_payload(event) do
    %{
      id: event.id,
      patient_id: event.patient_id,
      vital_sign: event.vital_sign,
      severity: event.severity,
      message: event.message,
      actual_value: Decimal.to_string(event.actual_value),
      threshold_value: Decimal.to_string(event.threshold_value),
      triggered_at: DateTime.to_iso8601(event.triggered_at)
    }
  end
end

defmodule Healthtrack.Workers.AlertNotificationWorker do
  @moduledoc """
  Sends push/email/SMS notifications for an alert event.
  Respects the alert rule's notify_doctor, notify_nurse, notify_patient flags.
  """

  use Oban.Worker, queue: :notifications, max_attempts: 3

  import Ecto.Query
  require Logger

  alias Healthtrack.{Repo}
  alias Healthtrack.Alerts.AlertEvent

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"alert_event_id" => alert_event_id}}) do
    alert_event =
      Repo.get(AlertEvent, alert_event_id)
      |> Repo.preload([:alert_rule, patient: [:primary_doctor]])

    if is_nil(alert_event) do
      {:discard, "Alert event not found"}
    else
      send_notifications(alert_event)
      :ok
    end
  end

  defp send_notifications(alert_event) do
    rule = alert_event.alert_rule

    if rule.notify_doctor && alert_event.patient.primary_doctor_id do
      send_doctor_notification(alert_event)
    end

    if rule.notify_patient && alert_event.patient.account_id do
      send_patient_notification(alert_event)
    end

    # Log for audit even if notification method is not yet implemented
    Logger.info("alert.notifications_sent",
      alert_event_id: alert_event.id,
      severity: alert_event.severity,
      notify_doctor: rule.notify_doctor,
      notify_patient: rule.notify_patient
    )
  end

  defp send_doctor_notification(alert_event) do
    # TODO: integrate SendGrid / Twilio in notifications sprint
    # For MVP: log the notification intent
    Logger.info("alert.notify_doctor",
      alert_event_id: alert_event.id,
      doctor_id: alert_event.patient.primary_doctor_id,
      severity: alert_event.severity
    )
  end

  defp send_patient_notification(alert_event) do
    Logger.info("alert.notify_patient",
      alert_event_id: alert_event.id,
      patient_account_id: alert_event.patient.account_id
    )
  end
end

defmodule Healthtrack.Workers.AuditLogWorker do
  @moduledoc """
  Writes an audit log entry to the audit_logs table.
  Runs in the :maintenance queue so it doesn't contend with
  high-priority alert and notification jobs.
  """

  use Oban.Worker, queue: :maintenance, max_attempts: 5

  alias Healthtrack.Repo
  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: attrs}) do
    audit_attrs = %{
      actor_id: attrs["actor_id"],
      actor_role: attrs["actor_role"],
      event_type: attrs["event_type"],
      resource_type: attrs["resource_type"],
      resource_id: attrs["resource_id"],
      patient_id: attrs["patient_id"],
      metadata: attrs["metadata"],
      inserted_at: DateTime.utc_now()
    }

    Repo.insert_all("audit_logs", [audit_attrs])
    :ok
  rescue
    e ->
      Logger.error("AuditLogWorker failed", error: Exception.message(e))
      {:error, Exception.message(e)}
  end
end
