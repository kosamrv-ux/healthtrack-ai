defmodule Healthtrack.Repo.Migrations.CreateMedicationSchedules do
  use Ecto.Migration

  def change do
    create table(:medication_schedules, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :patient_id, references(:patients, type: :binary_id, on_delete: :delete_all), null: false
      add :prescribed_by_id, references(:doctor_profiles, type: :binary_id, on_delete: :nilify_all)

      add :drug_name, :string, size: 200, null: false
      add :drug_code, :string, size: 50  # NDC or RxNorm
      add :dosage_amount, :decimal, precision: 8, scale: 2, null: false
      add :dosage_unit, :string, size: 20, null: false
      add :route, :string, size: 30, null: false
      add :frequency, :string, size: 30, null: false
      add :scheduled_times, {:array, :time}, null: false, default: []
      add :patient_timezone, :string, size: 50, null: false, default: "America/New_York"

      add :start_date, :date, null: false
      add :end_date, :date

      add :reminder_enabled, :boolean, null: false, default: true
      add :reminder_minutes_before, :integer, null: false, default: 15

      add :status, :string, size: 20, null: false, default: "active"
      add :discontinue_reason, :text
      add :notes, :text

      timestamps(type: :utc_datetime_usec)
    end

    create index(:medication_schedules, [:patient_id])
    create index(:medication_schedules, [:patient_id, :start_date, :end_date],
      where: "status = 'active'",
      name: :idx_med_schedules_active
    )
    create index(:medication_schedules, [:prescribed_by_id])

    create constraint(:medication_schedules, :valid_route,
      check: "route IN ('oral', 'iv', 'im', 'sc', 'topical', 'inhaled', 'sublingual')"
    )

    create constraint(:medication_schedules, :valid_frequency,
      check: "frequency IN ('once', 'daily', 'twice_daily', 'three_daily', 'four_daily', 'every_6h', 'every_8h', 'weekly', 'prn')"
    )

    create constraint(:medication_schedules, :valid_status,
      check: "status IN ('active', 'paused', 'completed', 'discontinued')"
    )

    create constraint(:medication_schedules, :end_after_start,
      check: "end_date IS NULL OR end_date >= start_date"
    )
  end
end
