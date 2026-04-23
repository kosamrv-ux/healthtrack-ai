defmodule Healthtrack.Repo.Migrations.AddApiKeys do
  use Ecto.Migration

  def change do
    create table(:api_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :org_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :created_by_id, references(:users, type: :binary_id, on_delete: :nilify_all)
      add :name, :string, null: false, size: 100
      add :key_prefix, :string, null: false
      add :key_hash, :string, null: false
      add :scopes, {:array, :string}, null: false, default: []
      add :active, :boolean, null: false, default: true
      add :description, :string, size: 500
      add :last_used_at, :utc_datetime
      add :last_used_ip, :string, size: 45
      add :expires_at, :utc_datetime

      timestamps(type: :utc_datetime)
    end

    create index(:api_keys, [:org_id])
    create index(:api_keys, [:active])
    create unique_index(:api_keys, [:org_id, :name])
  end
end
