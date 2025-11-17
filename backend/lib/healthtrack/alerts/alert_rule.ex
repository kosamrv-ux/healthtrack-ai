defmodule Healthtrack.Alerts.AlertRule do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @valid_vital_signs ~w(heart_rate_bpm spo2_pct systolic_bp_mmhg diastolic_bp_mmhg
                         respiratory_rate_rpm temperature_celsius glucose_mgdl)
  @valid_conditions ~w(> >= < <= =)
  @valid_severities ~w(low medium high critical)

  schema "alert_rules" do
    belongs_to :patient, Healthtrack.Patients.Patient
    belongs_to :created_by, Healthtrack.Accounts.DoctorProfile, foreign_key: :created_by_id
    has_many :alert_events, Healthtrack.Alerts.AlertEvent

    field :vital_sign, :string
    field :condition, :string
    field :threshold_value, :decimal
    field :consecutive_readings_required, :integer, default: 1
    field :severity, :string
    field :escalation_minutes, :integer, default: 10
    field :notify_doctor, :boolean, default: true
    field :notify_nurse, :boolean, default: false
    field :notify_patient, :boolean, default: false
    field :is_active, :boolean, default: true

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(rule, attrs) do
    rule
    |> cast(attrs, [:patient_id, :created_by_id, :vital_sign, :condition, :threshold_value,
                    :consecutive_readings_required, :severity, :escalation_minutes,
                    :notify_doctor, :notify_nurse, :notify_patient, :is_active])
    |> validate_required([:created_by_id, :vital_sign, :condition, :threshold_value, :severity])
    |> validate_inclusion(:vital_sign, @valid_vital_signs)
    |> validate_inclusion(:condition, @valid_conditions)
    |> validate_inclusion(:severity, @valid_severities)
    |> validate_number(:consecutive_readings_required, greater_than_or_equal_to: 1, less_than_or_equal_to: 10)
    |> validate_number(:escalation_minutes, greater_than_or_equal_to: 1, less_than_or_equal_to: 1440)
    |> validate_threshold_range()
  end

  defp validate_threshold_range(changeset) do
    vital_sign = get_field(changeset, :vital_sign)
    threshold = get_field(changeset, :threshold_value)

    if vital_sign && threshold do
      {min, max} = threshold_bounds(vital_sign)
      threshold_float = Decimal.to_float(threshold)

      if threshold_float < min or threshold_float > max do
        add_error(changeset, :threshold_value,
          "must be between #{min} and #{max} for #{vital_sign}"
        )
      else
        changeset
      end
    else
      changeset
    end
  end

  defp threshold_bounds("heart_rate_bpm"), do: {20, 300}
  defp threshold_bounds("spo2_pct"), do: {50.0, 100.0}
  defp threshold_bounds("systolic_bp_mmhg"), do: {40, 300}
  defp threshold_bounds("diastolic_bp_mmhg"), do: {20, 200}
  defp threshold_bounds("respiratory_rate_rpm"), do: {4, 60}
  defp threshold_bounds("temperature_celsius"), do: {30.0, 45.0}
  defp threshold_bounds("glucose_mgdl"), do: {20, 600}
  defp threshold_bounds(_), do: {0, 99_999}
end
