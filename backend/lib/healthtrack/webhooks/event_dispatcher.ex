defmodule Healthtrack.Webhooks.EventDispatcher do
  @moduledoc """
  Central dispatcher for webhook events. Enqueues delivery jobs for all
  registered webhooks matching the event type.

  Bug fix (2026-05-30): Webhook delivery was silently failing for orgs that
  had webhooks registered, because the `org_id` was not being passed to
  `DeliveryWorker.enqueue/3`. The worker was using `nil` as the org_id and
  then querying for webhooks on `WHERE org_id IS NULL`, finding none.

  The bug was in the original wiring: events were dispatched from domain
  contexts (e.g., Patients, Vitals) without access to the current org_id,
  which was only available in the request conn assigns.

  Fix: this dispatcher module receives explicit `org_id` and passes it through.
  Domain contexts call `EventDispatcher.dispatch/3` instead of calling
  DeliveryWorker directly.

  Usage:
      EventDispatcher.dispatch("patient.created", org_id, %{patient_id: id, ...})
  """

  alias Healthtrack.Webhooks.DeliveryWorker
  require Logger

  @type event_name :: String.t()
  @type org_id :: String.t()
  @type payload :: map()

  @valid_events ~w(
    patient.created
    patient.updated
    vital.recorded
    vital.alert_triggered
    medication.adherence_missed
    medication.adherence_taken
    alert.created
    alert.resolved
    user.invited
    user.deactivated
    webhook.test
  )

  @doc """
  Dispatches a webhook event for the given organization.

  If no webhooks are registered for the org + event combination, this is
  a no-op (returns :ok without enqueueing any jobs).

  Returns :ok regardless of whether any webhooks are registered, so that
  domain contexts don't need to handle webhook errors.
  """
  @spec dispatch(event_name(), org_id(), payload()) :: :ok
  def dispatch(event, org_id, payload) when is_binary(event) and is_binary(org_id) do
    if event in @valid_events do
      case DeliveryWorker.enqueue(event, org_id, enrich_payload(event, payload)) do
        {:ok, _job} ->
          Logger.debug("[EventDispatcher] Queued #{event} for org=#{org_id}")
          :ok

        {:error, reason} ->
          Logger.error("[EventDispatcher] Failed to enqueue #{event} for org=#{org_id}: #{inspect(reason)}")
          :ok  # Don't propagate webhook errors to domain contexts
      end
    else
      Logger.warning("[EventDispatcher] Unknown event type: #{event}")
      :ok
    end
  end

  def dispatch(event, org_id, _payload) do
    Logger.warning("[EventDispatcher] Invalid args: event=#{inspect(event)}, org_id=#{inspect(org_id)}")
    :ok
  end

  # ---------------------------------------------------------------------------
  # Convenience dispatchers for common events
  # ---------------------------------------------------------------------------

  def patient_created(org_id, patient) do
    dispatch("patient.created", org_id, %{
      patient_id: patient.id,
      mrn: patient.mrn,
      name: "#{patient.first_name} #{patient.last_name}"
    })
  end

  def vital_recorded(org_id, vital) do
    dispatch("vital.recorded", org_id, %{
      vital_id: vital.id,
      patient_id: vital.patient_id,
      vital_type: vital.vital_type,
      value: vital.value,
      recorded_at: DateTime.to_iso8601(vital.recorded_at)
    })
  end

  def alert_created(org_id, alert) do
    dispatch("alert.created", org_id, %{
      alert_id: alert.id,
      patient_id: alert.patient_id,
      type: alert.type,
      severity: alert.severity,
      message: alert.message,
      triggered_at: DateTime.to_iso8601(alert.triggered_at)
    })
  end

  def alert_resolved(org_id, alert, resolved_by_id) do
    dispatch("alert.resolved", org_id, %{
      alert_id: alert.id,
      patient_id: alert.patient_id,
      type: alert.type,
      resolved_by_id: resolved_by_id,
      resolved_at: DateTime.to_iso8601(alert.resolved_at || DateTime.utc_now())
    })
  end

  def medication_missed(org_id, patient_id, medication_name, scheduled_at) do
    dispatch("medication.adherence_missed", org_id, %{
      patient_id: patient_id,
      medication_name: medication_name,
      scheduled_at: DateTime.to_iso8601(scheduled_at)
    })
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp enrich_payload(event, payload) do
    Map.merge(payload, %{
      _event: event,
      _dispatched_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      _version: "1.0"
    })
  end
end
