defmodule Healthtrack.Medications.MedicationSchedule do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  schema "medication_schedules" do
    belongs_to :patient, Healthtrack.Patients.Patient
    belongs_to :prescribed_by, Healthtrack.Accounts.DoctorProfile, foreign_key: :prescribed_by_id

    field :drug_name, :string
    field :drug_code, :string
    field :dosage_amount, :decimal
    field :dosage_unit, :string
    field :route, :string
    field :frequency, :string
    field :scheduled_times, {:array, :time}
    field :patient_timezone, :string, default: "America/New_York"
    field :start_date, :date
    field :end_date, :date
    field :reminder_enabled, :boolean, default: true
    field :reminder_minutes_before, :integer, default: 15
    field :status, :string, default: "active"
    field :discontinue_reason, :string
    field :notes, :string

    timestamps(type: :utc_datetime_usec)
  end

  @valid_routes ~w(oral iv im sc topical inhaled sublingual)
  @valid_frequencies ~w(once daily twice_daily three_daily four_daily every_6h every_8h weekly prn)
  @valid_statuses ~w(active paused completed discontinued)

  def changeset(schedule, attrs) do
    schedule
    |> cast(attrs, [:patient_id, :prescribed_by_id, :drug_name, :drug_code,
                    :dosage_amount, :dosage_unit, :route, :frequency,
                    :scheduled_times, :patient_timezone, :start_date, :end_date,
                    :reminder_enabled, :reminder_minutes_before,
                    :status, :discontinue_reason, :notes])
    |> validate_required([:patient_id, :drug_name, :dosage_amount, :dosage_unit,
                          :route, :frequency, :start_date, :scheduled_times])
    |> validate_inclusion(:route, @valid_routes)
    |> validate_inclusion(:frequency, @valid_frequencies)
    |> validate_inclusion(:status, @valid_statuses)
    |> validate_number(:dosage_amount, greater_than: 0)
    |> validate_number(:reminder_minutes_before, greater_than_or_equal_to: 0, less_than_or_equal_to: 120)
    |> validate_end_after_start()
  end

  def discontinue_changeset(schedule, reason) do
    schedule
    |> change(status: "discontinued", discontinue_reason: reason)
    |> validate_required([:discontinue_reason])
  end

  defp validate_end_after_start(changeset) do
    start_date = get_field(changeset, :start_date)
    end_date = get_field(changeset, :end_date)

    if start_date && end_date && Date.compare(end_date, start_date) == :lt do
      add_error(changeset, :end_date, "must be on or after start date")
    else
      changeset
    end
  end
end
