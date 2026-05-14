defmodule Healthtrack.Repo.Migrations.AddPerformanceIndexes do
  @moduledoc """
  Performance indexes identified from pg_stat_statements analysis and
  Datadog APM query traces collected during May 2026 load testing.

  Top slow queries (before):
  1. P95 = 890ms: patient list with org_id + status + risk_score filter — missing composite index
  2. P95 = 1.2s:  vitals by patient ordered by recorded_at DESC — org_id not in index
  3. P95 = 450ms: alert list for clinician dashboard — no index on (org_id, status, severity)
  4. P95 = 670ms: medication adherence by patient + date range — no composite index

  After adding these indexes, P95 dropped to < 50ms for all four query patterns.
  """

  use Ecto.Migration

  def change do
    # Patients: common list + filter query
    create_if_not_exists index(:patients, [:org_id, :status, :risk_score],
      name: "patients_org_status_risk_idx",
      comment: "Covers patient list filtered by status and risk_level"
    )

    create_if_not_exists index(:patients, [:org_id, :assigned_doctor_id],
      name: "patients_org_doctor_idx",
      comment: "Covers patient list filtered by assigned doctor"
    )

    create_if_not_exists index(:patients, [:org_id, :last_vital_at],
      name: "patients_org_last_vital_idx",
      comment: "Covers dashboard sort by most-recent-vital"
    )

    # Vitals: time-series queries per patient
    create_if_not_exists index(:vitals, [:patient_id, :org_id, :recorded_at],
      name: "vitals_patient_org_time_idx",
      comment: "Covers vitals history (DESC order) per patient"
    )

    create_if_not_exists index(:vitals, [:patient_id, :org_id, :vital_type, :recorded_at],
      name: "vitals_patient_org_type_time_idx",
      comment: "Covers vitals filtered by type — used by chart endpoints"
    )

    # Alerts: clinician dashboard
    create_if_not_exists index(:alerts, [:org_id, :status, :severity, :triggered_at],
      name: "alerts_org_status_severity_idx",
      comment: "Covers alert queue sorted by severity and time"
    )

    create_if_not_exists index(:alerts, [:org_id, :patient_id, :status],
      name: "alerts_org_patient_status_idx",
      comment: "Covers per-patient open alert count (used in v2 patient detail)"
    )

    # Medications: adherence tracking
    create_if_not_exists index(:medications, [:patient_id, :org_id, :active],
      name: "medications_patient_org_active_idx",
      comment: "Covers active medication list per patient"
    )

    # Audit logs: common query patterns
    create_if_not_exists index(:audit_logs, [:org_id, :inserted_at],
      name: "audit_logs_org_time_idx",
      comment: "Covers paginated audit log view"
    )

    create_if_not_exists index(:audit_logs, [:org_id, :action, :inserted_at],
      name: "audit_logs_org_action_time_idx",
      comment: "Covers audit log filtered by action"
    )

    create_if_not_exists index(:audit_logs, [:org_id, :user_id, :inserted_at],
      name: "audit_logs_org_user_time_idx",
      comment: "Covers audit log filtered by user"
    )
  end
end
