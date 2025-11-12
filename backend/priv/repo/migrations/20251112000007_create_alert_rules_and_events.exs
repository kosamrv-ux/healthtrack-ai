defmodule Healthtrack.Repo.Migrations.CreateAlertRulesAndEvents do
  use Ecto.Migration

  def change do
    create table(:alert_rules, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :patient_id, references(:patients, type: :binary_id, on_delete: :delete_all)
      add :created_by_id, references(:doctor_profiles, type: :binary_id, on_delete: :restrict), null: false

      add :vital_sign, :string, size: 30, null: false
      add :condition, :string, size: 10, null: false
      add :threshold_value, :decimal, precision: 8, scale: 2, null: false
      add :consecutive_readings_required, :integer, null: false, default: 1

      add :severity, :string, size: 10, null: false
      add :escalation_minutes, :integer, null: false, default: 10

      add :notify_doctor, :boolean, null: false, default: true
      add :notify_nurse, :boolean, null: false, default: false
      add :notify_patient, :boolean, null: false, default: false

      add :is_active, :boolean, null: false, default: true

      timestamps(type: :utc_datetime_usec)
    end

    create index(:alert_rules, [:patient_id], where: "is_active = TRUE AND patient_id IS NOT NULL", name: :idx_alert_rules_patient)
    create index(:alert_rules, [:vital_sign], where: "patient_id IS NULL AND is_active = TRUE", name: :idx_alert_rules_global)

    create constraint(:alert_rules, :valid_vital_sign,
      check: "vital_sign IN ('heart_rate_bpm', 'spo2_pct', 'systolic_bp_mmhg', 'diastolic_bp_mmhg', 'respiratory_rate_rpm', 'temperature_celsius', 'glucose_mgdl')"
    )

    create constraint(:alert_rules, :valid_condition,
      check: "condition IN ('>', '>=', '<', '<=', '=')"
    )

    create constraint(:alert_rules, :valid_severity,
      check: "severity IN ('low', 'medium', 'high', 'critical')"
    )

    create table(:alert_events, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :alert_rule_id, references(:alert_rules, type: :binary_id, on_delete: :delete_all), null: false
      add :patient_id, references(:patients, type: :binary_id, on_delete: :delete_all), null: false
      # vitals_reading_id has no FK because vitals_readings is partitioned
      add :vitals_reading_id, :binary_id

      add :vital_sign, :string, size: 30, null: false
      add :threshold_value, :decimal, precision: 8, scale: 2, null: false
      add :actual_value, :decimal, precision: 8, scale: 2, null: false
      add :severity, :string, size: 10, null: false
      add :message, :text, null: false

      add :triggered_at, :utc_datetime_usec, null: false
      add :acknowledged_at, :utc_datetime_usec
      add :acknowledged_by_id, references(:accounts, type: :binary_id, on_delete: :nilify_all)
      add :resolved_at, :utc_datetime_usec

      add :last_escalated_at, :utc_datetime_usec
      add :escalation_count, :integer, null: false, default: 0

      timestamps(type: :utc_datetime_usec)
    end

    create index(:alert_events, [:patient_id, :triggered_at],
      where: "acknowledged_at IS NULL",
      name: :idx_alert_events_patient_active
    )
    create index(:alert_events, [:severity, :triggered_at],
      where: "acknowledged_at IS NULL",
      name: :idx_alert_events_unacked
    )
    create index(:alert_events, [:alert_rule_id])

    create table(:audit_logs, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :actor_id, :binary_id, null: false
      add :actor_role, :string, size: 32, null: false
      add :event_type, :string, size: 100, null: false
      add :resource_type, :string, size: 50
      add :resource_id, :binary_id
      add :patient_id, :binary_id
      add :ip_address, :string, size: 45
      add :user_agent, :text
      add :request_id, :binary_id
      add :metadata, :map

      add :inserted_at, :utc_datetime_usec, null: false, default: fragment("NOW()")
    end

    create index(:audit_logs, [:actor_id, :inserted_at])
    create index(:audit_logs, [:patient_id, :inserted_at])
    create index(:audit_logs, [:event_type, :inserted_at])
    create index(:audit_logs, [:resource_type, :resource_id])
  end
end
