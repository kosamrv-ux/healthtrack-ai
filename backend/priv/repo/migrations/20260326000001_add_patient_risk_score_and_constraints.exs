defmodule Healthtrack.Repo.Migrations.AddPatientRiskScoreAndConstraints do
  @moduledoc """
  Schema migration: add risk_score column to patients and tighten constraints.

  ## Changes

  1. `patients.risk_score` (integer 0–100) — AI-computed clinical risk score.
     Stored as a denormalised column for fast sorting on the patient list.
     Updated by the AI triage worker after each triage run.
     Indexed for "sort by risk, highest first" query.

  2. `patients.status` CHECK constraint — enforce the finite state machine:
     admitted → discharged | transferred | deceased
     Values already validated at app level; constraint provides DB-level safety.

  3. `vitals_readings.source` NOT NULL constraint — ensure every reading has
     a source tag ('wearable' | 'manual'). Backfills NULLs to 'manual' first.

  4. `alert_rules.severity` CHECK constraint — values: 'low', 'medium',
     'high', 'critical'. Prevents invalid severity from reaching the UI.

  5. `accounts` — add unique index on (email, deleted_at IS NULL) to support
     soft-deleted account re-registration.
  """

  use Ecto.Migration

  @disable_ddl_transaction true
  @disable_migration_lock true

  def up do
    # 1. risk_score column
    alter table(:patients) do
      add_if_not_exists :risk_score, :integer, default: nil, null: true
      add_if_not_exists :risk_score_computed_at, :utc_datetime_usec, null: true
    end

    create_if_not_exists index(
      :patients,
      [{:desc_nulls_last, :risk_score}],
      name: :patients_risk_score_desc_idx,
      concurrently: true
    )

    # 2. patients.status CHECK constraint
    execute """
      ALTER TABLE patients
      ADD CONSTRAINT patients_status_check
      CHECK (status IN ('admitted', 'discharged', 'transferred', 'deceased', 'monitoring'))
    """

    # 3. vitals_readings.source backfill + NOT NULL
    execute "UPDATE vitals_readings SET source = 'manual' WHERE source IS NULL"

    execute """
      ALTER TABLE vitals_readings
      ALTER COLUMN source SET NOT NULL
    """

    # 4. alert_rules.severity CHECK constraint
    execute """
      ALTER TABLE alert_rules
      ADD CONSTRAINT alert_rules_severity_check
      CHECK (severity IN ('low', 'medium', 'high', 'critical'))
    """

    # 5. Accounts unique email (excluding soft-deleted)
    execute """
      CREATE UNIQUE INDEX CONCURRENTLY IF NOT EXISTS accounts_email_active_unique_idx
      ON accounts (lower(email))
      WHERE deleted_at IS NULL
    """
  end

  def down do
    execute "DROP INDEX CONCURRENTLY IF EXISTS accounts_email_active_unique_idx"

    execute """
      ALTER TABLE alert_rules DROP CONSTRAINT IF EXISTS alert_rules_severity_check
    """

    execute """
      ALTER TABLE vitals_readings ALTER COLUMN source DROP NOT NULL
    """

    execute """
      ALTER TABLE patients DROP CONSTRAINT IF EXISTS patients_status_check
    """

    execute "DROP INDEX CONCURRENTLY IF EXISTS patients_risk_score_desc_idx"

    alter table(:patients) do
      remove_if_exists :risk_score, :integer
      remove_if_exists :risk_score_computed_at, :utc_datetime_usec
    end
  end
end
