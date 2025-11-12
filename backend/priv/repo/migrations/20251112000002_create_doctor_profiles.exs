defmodule Healthtrack.Repo.Migrations.CreateDoctorProfiles do
  use Ecto.Migration

  def change do
    create table(:doctor_profiles, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :account_id, references(:accounts, type: :binary_id, on_delete: :restrict), null: false
      add :npi_number, :string, size: 10, null: false
      add :first_name, :string, size: 100, null: false
      add :last_name, :string, size: 100, null: false
      add :specialty, :string, size: 100
      add :license_number, :string, size: 50
      add :license_state, :string, size: 2
      add :department, :string, size: 100
      add :phone_direct, :string, size: 20
      add :on_call, :boolean, null: false, default: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:doctor_profiles, [:account_id])
    create unique_index(:doctor_profiles, [:npi_number])
    create index(:doctor_profiles, [:on_call], where: "on_call = TRUE")
  end
end
