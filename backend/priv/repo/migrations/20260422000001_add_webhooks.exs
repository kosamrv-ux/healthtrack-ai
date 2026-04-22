defmodule Healthtrack.Repo.Migrations.AddWebhooks do
  use Ecto.Migration

  def change do
    create table(:webhooks, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :org_id, references(:organizations, type: :binary_id, on_delete: :delete_all), null: false
      add :url, :string, null: false
      add :events, {:array, :string}, null: false, default: []
      add :active, :boolean, null: false, default: true
      add :description, :string, size: 255
      add :headers, :map, default: %{}
      add :retry_count, :integer, null: false, default: 0
      add :last_success_at, :utc_datetime
      add :last_failure_at, :utc_datetime
      add :last_failure_reason, :string, size: 500

      timestamps(type: :utc_datetime)
    end

    create index(:webhooks, [:org_id])
    create index(:webhooks, [:org_id, :active])
  end
end
