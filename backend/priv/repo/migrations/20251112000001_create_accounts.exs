defmodule Healthtrack.Repo.Migrations.CreateAccounts do
  use Ecto.Migration

  def change do
    execute "CREATE EXTENSION IF NOT EXISTS pgcrypto", "SELECT 1"

    create table(:accounts, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :email, :string, size: 255, null: false
      add :password_hash, :string, size: 255, null: false
      add :role, :string, size: 32, null: false
      add :mfa_secret, :binary  # Stored encrypted (cloak_ecto)
      add :mfa_enabled, :boolean, null: false, default: false
      add :last_login_at, :utc_datetime_usec
      add :failed_login_attempts, :integer, null: false, default: 0
      add :locked_until, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:accounts, [:email])
    create index(:accounts, [:role])

    # Ensure role is one of the valid values
    create constraint(:accounts, :valid_role,
      check: "role IN ('admin', 'doctor', 'nurse', 'patient')"
    )
  end
end
