defmodule Healthtrack.Alerts.AlertEvent do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "alert_events" do
    belongs_to :alert_rule, Healthtrack.Alerts.AlertRule
    belongs_to :patient, Healthtrack.Patients.Patient
    belongs_to :acknowledged_by, Healthtrack.Accounts.Account, foreign_key: :acknowledged_by_id

    field :vitals_reading_id, :binary_id
    field :vital_sign, :string
    field :threshold_value, :decimal
    field :actual_value, :decimal
    field :severity, :string
    field :message, :string
    field :triggered_at, :utc_datetime_usec
    field :acknowledged_at, :utc_datetime_usec
    field :resolved_at, :utc_datetime_usec
    field :last_escalated_at, :utc_datetime_usec
    field :escalation_count, :integer, default: 0

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(event, attrs) do
    event
    |> cast(attrs, [:alert_rule_id, :patient_id, :vitals_reading_id, :vital_sign,
                    :threshold_value, :actual_value, :severity, :message, :triggered_at])
    |> validate_required([:alert_rule_id, :patient_id, :vital_sign, :threshold_value,
                          :actual_value, :severity, :message, :triggered_at])
  end

  def acknowledge_changeset(event, account_id) do
    event
    |> change(
      acknowledged_at: DateTime.utc_now(),
      acknowledged_by_id: account_id
    )
    |> validate_required([:acknowledged_by_id])
  end
end
