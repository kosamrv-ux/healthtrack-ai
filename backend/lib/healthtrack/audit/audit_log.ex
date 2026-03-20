defmodule Healthtrack.Audit.AuditLog do
  @moduledoc """
  Schema for the audit_logs table.

  Every access to PHI and every sensitive write operation is recorded here.
  Audit records are append-only — there are no update or delete operations
  on this table. Retention: 6 years (HIPAA § 164.316(b)(2)(i)).

  ## Event taxonomy

  Prefixed by resource type, e.g.:

    patient.record.read           — clinician read patient record
    patient.record.self_read      — patient read their own record
    patient.created               — new patient registered
    patient.deleted               — patient soft-deleted
    vitals.reading.created        — vitals reading ingested
    vitals.reading.manual         — manual vitals entry by clinician
    medication.schedule.created   — new medication prescribed
    medication.schedule.discontinued — medication discontinued
    alert.rule.created            — new alert rule defined
    alert.event.acknowledged      — alert acknowledged by clinician
    auth.login.success            — successful login
    auth.login.failed             — failed login attempt
    auth.login.locked             — account locked after failed attempts
    auth.mfa.verified             — MFA verification success
    auth.session.revoked          — session logged out or force-revoked
    auth.token.refreshed          — access token refreshed
    admin.account.created         — new staff account created
    admin.account.role_changed    — staff role elevated
    oban.job_discarded            — background job permanently failed
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "audit_logs" do
    field :event_type, :string
    field :actor_id, :binary_id
    field :actor_role, :string
    field :patient_id, :binary_id
    field :resource_type, :string
    field :resource_id, :string
    field :ip_address, :string
    field :user_agent, :string
    field :metadata, :map, default: %{}
    field :outcome, :string, default: "success"  # success | failure | error

    timestamps(updated_at: false)  # inserted_at only — no updates ever
  end

  @required_fields [:event_type, :outcome]
  @optional_fields [:actor_id, :actor_role, :patient_id, :resource_type,
                    :resource_id, :ip_address, :user_agent, :metadata]

  def changeset(audit_log, attrs) do
    audit_log
    |> cast(attrs, @required_fields ++ @optional_fields)
    |> validate_required(@required_fields)
    |> validate_inclusion(:outcome, ["success", "failure", "error"])
    |> validate_length(:event_type, max: 100)
    |> validate_length(:actor_role, max: 50)
  end
end
