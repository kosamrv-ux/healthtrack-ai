defmodule Healthtrack.Factory do
  @moduledoc """
  ExMachina factory for test data.
  Provides realistic but clearly synthetic data for tests.
  """

  use ExMachina.Ecto, repo: Healthtrack.Repo

  alias Healthtrack.Accounts.{Account, DoctorProfile}
  alias Healthtrack.Patients.Patient
  alias Healthtrack.Vitals.VitalsReading
  alias Healthtrack.Alerts.{AlertRule, AlertEvent}

  # ---------------------------------------------------------------------------
  # Accounts
  # ---------------------------------------------------------------------------

  def account_factory do
    %Account{
      email: sequence(:email, &"user#{&1}@healthtrack-test.example"),
      password_hash: Bcrypt.hash_pwd_salt("Test!Password123"),
      role: "doctor",
      mfa_enabled: false,
      failed_login_attempts: 0
    }
  end

  def admin_account_factory do
    struct!(account_factory(), role: "admin")
  end

  def nurse_account_factory do
    struct!(account_factory(), role: "nurse")
  end

  def patient_account_factory do
    struct!(account_factory(), role: "patient")
  end

  # ---------------------------------------------------------------------------
  # Doctor profiles
  # ---------------------------------------------------------------------------

  def doctor_profile_factory do
    %DoctorProfile{
      account: build(:account),
      npi_number: sequence(:npi, &String.pad_leading("#{10000 + &1}", 10, "0")),
      first_name: "Dr. Jane",
      last_name: sequence(:last_name, &"Smith#{&1}"),
      specialty: Enum.random(["Cardiology", "Internal Medicine", "Emergency Medicine", "Neurology"]),
      department: Enum.random(["ICU", "Cardiology", "ER", "General"]),
      on_call: false
    }
  end

  # ---------------------------------------------------------------------------
  # Patients
  # ---------------------------------------------------------------------------

  def patient_factory do
    mrn = sequence(:mrn, &"MRN-#{String.pad_leading("#{&1}", 6, "0")}")

    %Patient{
      mrn: mrn,
      first_name_encrypted: Base.encode64("TestPatient"),
      last_name_encrypted: Base.encode64("Smith"),
      dob_encrypted: Base.encode64("1980-01-15"),
      status: "active",
      ward: Enum.random(["ICU", "General", "Cardiology", "ER"]),
      room_number: sequence(:room, &"#{100 + &1}")
    }
  end

  def icu_patient_factory do
    struct!(patient_factory(), ward: "ICU", status: "active")
  end

  # ---------------------------------------------------------------------------
  # Vitals readings
  # ---------------------------------------------------------------------------

  def vitals_reading_factory do
    %VitalsReading{
      heart_rate_bpm: Enum.random(55..100),
      spo2_pct: Decimal.new("#{Enum.random(95..100)}.#{Enum.random(0..9)}"),
      systolic_bp_mmhg: Enum.random(110..140),
      diastolic_bp_mmhg: Enum.random(70..90),
      respiratory_rate_rpm: Enum.random(12..20),
      temperature_celsius: Decimal.new("#{Enum.random(365..375) / 10}"),
      source: "wearable",
      recorded_at: DateTime.utc_now() |> DateTime.add(-Enum.random(0..3600), :second),
      received_at: DateTime.utc_now()
    }
  end

  def critical_vitals_factory do
    struct!(vitals_reading_factory(),
      heart_rate_bpm: 145,
      spo2_pct: Decimal.new("88.0"),
      source: "wearable"
    )
  end

  # ---------------------------------------------------------------------------
  # Alert rules
  # ---------------------------------------------------------------------------

  def alert_rule_factory do
    %AlertRule{
      vital_sign: "heart_rate_bpm",
      condition: ">",
      threshold_value: Decimal.new("130"),
      consecutive_readings_required: 1,
      severity: "high",
      escalation_minutes: 10,
      notify_doctor: true,
      notify_nurse: false,
      is_active: true
    }
  end

  def critical_spo2_rule_factory do
    struct!(alert_rule_factory(),
      vital_sign: "spo2_pct",
      condition: "<",
      threshold_value: Decimal.new("90.0"),
      severity: "critical",
      consecutive_readings_required: 2
    )
  end
end
