defmodule Healthtrack.Repo.Migrations.AddOrganizations do
  use Ecto.Migration

  def change do
    create table(:organizations, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :slug, :string, null: false
      add :plan, :string, null: false, default: "starter"
      add :max_patients, :integer, null: false, default: 500
      add :max_users, :integer, null: false, default: 20
      add :sso_enabled, :boolean, null: false, default: false
      add :sso_provider, :string
      add :sso_domain, :string
      add :webhook_secret, :string
      add :settings, :map, null: false, default: %{}
      add :active, :boolean, null: false, default: true
      add :trial_ends_at, :utc_datetime
      add :inserted_at, :utc_datetime, null: false
      add :updated_at, :utc_datetime, null: false
    end

    create unique_index(:organizations, [:slug])
    create index(:organizations, [:active])

    # Add org_id to users
    alter table(:users) do
      add :org_id, references(:organizations, type: :binary_id, on_delete: :restrict)
      add :org_role, :string, default: "member"
    end

    create index(:users, [:org_id])

    # Add org_id to patients
    alter table(:patients) do
      add :org_id, references(:organizations, type: :binary_id, on_delete: :restrict)
    end

    create index(:patients, [:org_id])

    # Add org_id to vitals
    alter table(:vitals) do
      add :org_id, references(:organizations, type: :binary_id, on_delete: :restrict)
    end

    create index(:vitals, [:org_id])

    # Add org_id to medications
    alter table(:medications) do
      add :org_id, references(:organizations, type: :binary_id, on_delete: :restrict)
    end

    create index(:medications, [:org_id])

    # Add org_id to alerts
    alter table(:alerts) do
      add :org_id, references(:organizations, type: :binary_id, on_delete: :restrict)
    end

    create index(:alerts, [:org_id])
  end
end
