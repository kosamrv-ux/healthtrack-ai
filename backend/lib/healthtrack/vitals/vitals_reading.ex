defmodule Healthtrack.Vitals.VitalsReading do
  @moduledoc """
  Ecto schema for vitals_readings (partitioned table).
  Note: because the table is range-partitioned by recorded_at, both
  id AND recorded_at form the composite primary key.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @primary_key false
  @foreign_key_type :binary_id

  @valid_sources ~w(wearable manual hl7_import ehr_sync)

  schema "vitals_readings" do
    field :id, :binary_id, primary_key: true, autogenerate: true
    belongs_to :patient, Healthtrack.Patients.Patient
    belongs_to :wearable_device, Healthtrack.Wearables.WearableDevice

    field :heart_rate_bpm, :integer
    field :spo2_pct, :decimal
    field :systolic_bp_mmhg, :integer
    field :diastolic_bp_mmhg, :integer
    field :respiratory_rate_rpm, :integer
    field :temperature_celsius, :decimal
    field :glucose_mgdl, :integer

    field :raw_payload, :map
    field :source, :string, default: "wearable"

    field :recorded_at, :utc_datetime_usec, primary_key: true
    field :received_at, :utc_datetime_usec
    field :inserted_at, :utc_datetime_usec
  end

  @doc "Changeset for ingest from wearable webhook."
  def wearable_ingest_changeset(reading, attrs) do
    reading
    |> cast(attrs, [:patient_id, :wearable_device_id, :heart_rate_bpm, :spo2_pct,
                    :systolic_bp_mmhg, :diastolic_bp_mmhg, :respiratory_rate_rpm,
                    :temperature_celsius, :glucose_mgdl, :raw_payload, :recorded_at])
    |> put_change(:source, "wearable")
    |> put_change(:received_at, DateTime.utc_now())
    |> validate_required([:patient_id, :recorded_at])
    |> validate_at_least_one_vital()
    |> validate_vitals_ranges()
    |> validate_recorded_at_not_future()
  end

  @doc "Changeset for manual entry by clinician."
  def manual_entry_changeset(reading, attrs) do
    reading
    |> cast(attrs, [:patient_id, :heart_rate_bpm, :spo2_pct,
                    :systolic_bp_mmhg, :diastolic_bp_mmhg, :respiratory_rate_rpm,
                    :temperature_celsius, :glucose_mgdl, :recorded_at])
    |> put_change(:source, "manual")
    |> put_change(:received_at, DateTime.utc_now())
    |> validate_required([:patient_id, :recorded_at])
    |> validate_at_least_one_vital()
    |> validate_vitals_ranges()
    |> validate_recorded_at_not_future()
  end

  @doc "Return a map of only the vital sign values (non-nil) from a reading."
  def vital_values(%__MODULE__{} = r) do
    %{
      heart_rate_bpm: r.heart_rate_bpm,
      spo2_pct: r.spo2_pct,
      systolic_bp_mmhg: r.systolic_bp_mmhg,
      diastolic_bp_mmhg: r.diastolic_bp_mmhg,
      respiratory_rate_rpm: r.respiratory_rate_rpm,
      temperature_celsius: r.temperature_celsius,
      glucose_mgdl: r.glucose_mgdl
    }
    |> Enum.reject(fn {_k, v} -> is_nil(v) end)
    |> Map.new()
  end

  # ---------------------------------------------------------------------------
  # Private validators
  # ---------------------------------------------------------------------------

  defp validate_at_least_one_vital(changeset) do
    vital_fields = [:heart_rate_bpm, :spo2_pct, :systolic_bp_mmhg, :diastolic_bp_mmhg,
                    :respiratory_rate_rpm, :temperature_celsius, :glucose_mgdl]

    has_any = Enum.any?(vital_fields, fn field ->
      not is_nil(get_field(changeset, field))
    end)

    if has_any do
      changeset
    else
      add_error(changeset, :base, "at least one vital sign value must be provided")
    end
  end

  defp validate_vitals_ranges(changeset) do
    changeset
    |> validate_number(:heart_rate_bpm, greater_than_or_equal_to: 20, less_than_or_equal_to: 300)
    |> validate_number(:spo2_pct, greater_than_or_equal_to: 50.0, less_than_or_equal_to: 100.0)
    |> validate_number(:systolic_bp_mmhg, greater_than_or_equal_to: 40, less_than_or_equal_to: 300)
    |> validate_number(:diastolic_bp_mmhg, greater_than_or_equal_to: 20, less_than_or_equal_to: 200)
    |> validate_number(:respiratory_rate_rpm, greater_than_or_equal_to: 4, less_than_or_equal_to: 60)
    |> validate_number(:temperature_celsius, greater_than_or_equal_to: 30.0, less_than_or_equal_to: 45.0)
    |> validate_number(:glucose_mgdl, greater_than_or_equal_to: 20, less_than_or_equal_to: 600)
  end

  defp validate_recorded_at_not_future(changeset) do
    case get_change(changeset, :recorded_at) do
      nil ->
        changeset

      recorded_at ->
        # Allow up to 5 minutes in the future (device clock drift)
        cutoff = DateTime.add(DateTime.utc_now(), 300, :second)

        if DateTime.compare(recorded_at, cutoff) == :gt do
          add_error(changeset, :recorded_at, "cannot be more than 5 minutes in the future")
        else
          changeset
        end
    end
  end
end
