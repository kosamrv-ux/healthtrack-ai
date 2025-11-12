defmodule Healthtrack.Repo.Migrations.CreatePatients do
  use Ecto.Migration

  def change do
    create table(:patients, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :account_id, references(:accounts, type: :binary_id, on_delete: :nilify_all)
      add :primary_doctor_id, references(:doctor_profiles, type: :binary_id, on_delete: :nilify_all)
      add :mrn, :string, size: 50, null: false

      # PHI — encrypted via cloak_ecto (AES-256-GCM, stored as BYTEA)
      add :first_name_encrypted, :binary, null: false
      add :last_name_encrypted, :binary, null: false
      add :dob_encrypted, :binary, null: false
      add :ssn_last4_encrypted, :binary
      add :phone_encrypted, :binary
      add :email_encrypted, :binary

      # Non-PHI clinical metadata
      add :blood_type, :string, size: 3
      add :height_cm, :decimal, precision: 5, scale: 1
      add :weight_kg, :decimal, precision: 5, scale: 1

      # Admission data
      add :status, :string, size: 20, null: false, default: "active"
      add :admitted_at, :utc_datetime_usec
      add :discharged_at, :utc_datetime_usec
      add :ward, :string, size: 50
      add :room_number, :string, size: 20

      add :deleted_at, :utc_datetime_usec

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:patients, [:mrn])
    create index(:patients, [:primary_doctor_id])
    create index(:patients, [:status], where: "deleted_at IS NULL")
    create index(:patients, [:ward], where: "deleted_at IS NULL")
    create index(:patients, [:deleted_at])

    create constraint(:patients, :valid_status,
      check: "status IN ('active', 'discharged', 'deceased', 'inactive')"
    )

    create constraint(:patients, :valid_blood_type,
      check: "blood_type IN ('A+', 'A-', 'B+', 'B-', 'O+', 'O-', 'AB+', 'AB-') OR blood_type IS NULL"
    )
  end
end
