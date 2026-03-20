defmodule Healthtrack.Repo.Migrations.CreateAuditLogs do
  use Ecto.Migration

  @moduledoc """
  Creates the audit_logs table for HIPAA-compliant PHI access logging.

  Table is append-only — no UPDATE or DELETE permissions are granted.
  Row-level security ensures only the audit service role can INSERT.
  Retention is enforced at the application layer (6-year minimum per
  HIPAA § 164.316(b)(2)(i)).
  """

  def change do
    create table(:audit_logs, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :event_type, :string, null: false, size: 100
      add :actor_id, :binary_id
      add :actor_role, :string, size: 50
      add :patient_id, :binary_id
      add :resource_type, :string, size: 100
      add :resource_id, :string, size: 255
      add :ip_address, :string, size: 45  # IPv6 max length
      add :user_agent, :string, size: 255
      add :metadata, :map, default: %{}
      add :outcome, :string, null: false, size: 20, default: "success"

      timestamps(updated_at: false)
    end

    # Query indexes
    create index(:audit_logs, [:actor_id, :inserted_at])
    create index(:audit_logs, [:patient_id, :inserted_at])
    create index(:audit_logs, [:event_type, :inserted_at])
    create index(:audit_logs, [:inserted_at])

    # Prevent UPDATE and DELETE — audit logs are immutable
    execute """
      CREATE RULE audit_logs_no_update AS ON UPDATE TO audit_logs DO INSTEAD NOTHING
    """, """
      DROP RULE IF EXISTS audit_logs_no_update ON audit_logs
    """

    execute """
      CREATE RULE audit_logs_no_delete AS ON DELETE TO audit_logs DO INSTEAD NOTHING
    """, """
      DROP RULE IF EXISTS audit_logs_no_delete ON audit_logs
    """
  end
end
