defmodule Healthtrack.Alerts do
  @moduledoc "Context for alert rules and alert event management."

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Alerts.{AlertRule, AlertEvent}
  alias Healthtrack.Accounts.Account

  def create_alert_rule(%Account{role: role} = actor, attrs) when role in ["admin", "doctor"] do
    %AlertRule{}
    |> AlertRule.changeset(attrs)
    |> Repo.insert()
    |> tap(fn
      {:ok, rule} ->
        Logger.info("alert_rule.created", rule_id: rule.id, actor_id: actor.id)
      _ -> :ok
    end)
  end

  def create_alert_rule(_actor, _attrs), do: {:error, :forbidden}

  def list_active_alerts_for_patient(patient_id) do
    from(e in AlertEvent,
      where: e.patient_id == ^patient_id,
      where: is_nil(e.acknowledged_at),
      order_by: [desc: e.triggered_at],
      preload: [:alert_rule]
    )
    |> Repo.all()
  end

  def list_unacknowledged_alerts(%Account{role: "admin"}) do
    from(e in AlertEvent,
      where: is_nil(e.acknowledged_at),
      order_by: [asc: e.severity, desc: e.triggered_at],
      preload: [:patient, :alert_rule]
    )
    |> Repo.all()
  end

  def list_unacknowledged_alerts(%Account{role: role, id: account_id})
      when role in ["doctor", "nurse"] do
    doctor = Healthtrack.Accounts.get_doctor_profile_by_account(account_id)

    from(e in AlertEvent,
      join: p in assoc(e, :patient),
      where: p.primary_doctor_id == ^doctor.id,
      where: is_nil(e.acknowledged_at),
      order_by: [asc: e.severity, desc: e.triggered_at],
      preload: [:patient, :alert_rule]
    )
    |> Repo.all()
  end

  def acknowledge_alert(%Account{} = actor, alert_event_id) do
    case Repo.get(AlertEvent, alert_event_id) do
      nil ->
        {:error, :not_found}

      event ->
        event
        |> AlertEvent.acknowledge_changeset(actor.id)
        |> Repo.update()
        |> tap(fn
          {:ok, _} ->
            Logger.info("alert.acknowledged",
              alert_event_id: alert_event_id,
              actor_id: actor.id
            )
          _ -> :ok
        end)
    end
  end
end
