defmodule HealthtrackWeb.PatientChannel do
  @moduledoc """
  Phoenix Channel for real-time patient data streaming.

  Doctors join "patient:{patient_id}" to receive:
  - vitals:new_reading — when a wearable posts a new reading
  - alert:triggered    — when an alert rule threshold is breached
  - alert:acknowledged — when any clinician acknowledges an alert
  - patient:status_changed — when patient status or location changes

  The channel verifies authorization on join (the authenticated doctor must
  have access to the requested patient). Unauthorized joins are rejected with
  an error tuple — the connection is not established.
  """

  use Phoenix.Channel

  alias Healthtrack.{Accounts, Patients}
  require Logger

  # ---------------------------------------------------------------------------
  # Join
  # ---------------------------------------------------------------------------

  @impl Phoenix.Channel
  def join("patient:" <> patient_id, _payload, socket) do
    actor = socket.assigns.current_account

    case Patients.get_patient(actor, patient_id) do
      {:ok, patient} ->
        # Subscribe to the Redis-backed pub/sub topic for this patient
        Phoenix.PubSub.subscribe(Healthtrack.PubSub, "patient:#{patient_id}:vitals")
        Phoenix.PubSub.subscribe(Healthtrack.PubSub, "patient:#{patient_id}:alerts")

        Logger.info("channel.join",
          channel: "patient:#{patient_id}",
          actor_id: actor.id,
          actor_role: actor.role
        )

        # Send initial state to the joining client
        initial_state = build_initial_state(patient)

        {:ok, initial_state, assign(socket, :patient_id, patient_id)}

      {:error, :not_found} ->
        {:error, %{reason: "Patient not found"}}

      {:error, :forbidden} ->
        Logger.warning("channel.join.unauthorized",
          actor_id: actor.id,
          patient_id: patient_id
        )
        {:error, %{reason: "Not authorized to view this patient"}}
    end
  end

  def join(_, _, _), do: {:error, %{reason: "Invalid channel topic"}}

  # ---------------------------------------------------------------------------
  # Incoming events (client → server)
  # ---------------------------------------------------------------------------

  @impl Phoenix.Channel
  def handle_in("alert:acknowledge", %{"alert_id" => alert_id}, socket) do
    actor = socket.assigns.current_account

    case Healthtrack.Alerts.acknowledge_alert(actor, alert_id) do
      {:ok, alert_event} ->
        # Broadcast to all subscribers so all open dashboards update immediately
        broadcast!(socket, "alert:acknowledged", %{
          alert_id: alert_id,
          acknowledged_by: %{
            id: actor.id,
            role: actor.role
          },
          acknowledged_at: DateTime.utc_now() |> DateTime.to_iso8601()
        })

        {:reply, {:ok, %{acknowledged: true}}, socket}

      {:error, reason} ->
        {:reply, {:error, %{reason: inspect(reason)}}, socket}
    end
  end

  def handle_in(event, _payload, socket) do
    Logger.warning("channel.unknown_event", event: event, patient_id: socket.assigns[:patient_id])
    {:reply, {:error, %{reason: "Unknown event: #{event}"}}, socket}
  end

  # ---------------------------------------------------------------------------
  # Incoming PubSub messages (server → this channel process → client)
  # ---------------------------------------------------------------------------

  @impl Phoenix.Channel
  def handle_info({:vitals_reading, reading}, socket) do
    push(socket, "vitals:new_reading", %{reading: reading})
    {:noreply, socket}
  end

  def handle_info({:alert_triggered, alert_event}, socket) do
    push(socket, "alert:triggered", %{alert: alert_event})
    {:noreply, socket}
  end

  def handle_info({:patient_status_changed, payload}, socket) do
    push(socket, "patient:status_changed", payload)
    {:noreply, socket}
  end

  def handle_info(_msg, socket), do: {:noreply, socket}

  # ---------------------------------------------------------------------------
  # Terminate
  # ---------------------------------------------------------------------------

  @impl Phoenix.Channel
  def terminate(reason, socket) do
    patient_id = socket.assigns[:patient_id]

    if patient_id do
      Phoenix.PubSub.unsubscribe(Healthtrack.PubSub, "patient:#{patient_id}:vitals")
      Phoenix.PubSub.unsubscribe(Healthtrack.PubSub, "patient:#{patient_id}:alerts")
    end

    Logger.debug("channel.leave",
      patient_id: patient_id,
      reason: inspect(reason)
    )

    :ok
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp build_initial_state(patient) do
    %{
      patient_id: patient.id,
      status: patient.status,
      ward: patient.ward,
      room_number: patient.room_number,
      # Latest vitals are fetched client-side via REST; channel provides push-only updates
      connected_at: DateTime.utc_now() |> DateTime.to_iso8601()
    }
  end
end
