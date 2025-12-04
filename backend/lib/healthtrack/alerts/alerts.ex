defmodule Healthtrack.Alerts do
  @moduledoc "Context for alert rules and alert event management."

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Alerts.{AlertRule, AlertEvent}
  alias Healthtrack.Accounts.Account

  def list_alert_rules(patient_id) do
    from(r in AlertRule,
      where: r.patient_id == ^patient_id,
      order_by: [asc: r.vital_sign, asc: r.inserted_at]
    )
    |> Repo.all()
  end

  def get_alert_rule(id) do
    case Repo.get(AlertRule, id) do
      nil -> {:error, :not_found}
      rule -> {:ok, rule}
    end
  end

  def create_alert_rule(patient_id, %Account{role: role} = actor, attrs) when role in ["admin", "doctor"] do
    attrs_with_ids = Map.merge(attrs, %{
      "patient_id" => patient_id,
      "created_by_id" => actor.id
    })

    %AlertRule{}
    |> AlertRule.changeset(attrs_with_ids)
    |> Repo.insert()
    |> tap(fn
      {:ok, rule} ->
        Logger.info("alert_rule.created", rule_id: rule.id, actor_id: actor.id, patient_id: patient_id)
      _ -> :ok
    end)
  end

  def create_alert_rule(_patient_id, _actor, _attrs), do: {:error, :forbidden}

  def update_alert_rule(id, attrs) do
    case Repo.get(AlertRule, id) do
      nil -> {:error, :not_found}
      rule ->
        rule
        |> AlertRule.changeset(attrs)
        |> Repo.update()
    end
  end

  def delete_alert_rule(id) do
    case Repo.get(AlertRule, id) do
      nil -> {:error, :not_found}
      rule -> Repo.delete(rule)
    end
  end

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
