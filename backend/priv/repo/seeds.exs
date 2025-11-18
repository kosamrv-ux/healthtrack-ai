#!/usr/bin/env elixir
# =============================================================================
# HealthTrack AI — Development Seed Data
# Run with: mix run priv/repo/seeds.exs
# This creates realistic synthetic data for local development and demos.
# All data is clearly synthetic (no real patient PHI).
# =============================================================================

require Logger
alias Healthtrack.Repo
alias Healthtrack.Accounts.{Account, DoctorProfile}
alias Healthtrack.Patients.Patient
alias Healthtrack.Vitals.VitalsReading
alias Healthtrack.Alerts.AlertRule
alias Healthtrack.Medications.MedicationSchedule

Logger.info("Starting seed data creation...")

# =============================================================================
# 1. Admin account
# =============================================================================

{:ok, admin} =
  %Account{}
  |> Account.create_changeset(%{
    email: "admin@healthtrack.dev",
    password: "Admin!Secure2025",
    role: "admin"
  })
  |> Repo.insert(on_conflict: [set: [updated_at: DateTime.utc_now()]], conflict_target: [:email])

Logger.info("Created admin: #{admin.email}")

# =============================================================================
# 2. Doctor accounts + profiles
# =============================================================================

doctors_data = [
  %{
    email: "dr.chen@healthtrack.dev",
    first_name: "Dr. Sarah",
    last_name: "Chen",
    npi_number: "1234567890",
    specialty: "Cardiology",
    department: "Cardiology",
    on_call: true
  },
  %{
    email: "dr.patel@healthtrack.dev",
    first_name: "Dr. Rajan",
    last_name: "Patel",
    npi_number: "2345678901",
    specialty: "Internal Medicine",
    department: "ICU",
    on_call: false
  },
  %{
    email: "dr.morrison@healthtrack.dev",
    first_name: "Dr. Amanda",
    last_name: "Morrison",
    npi_number: "3456789012",
    specialty: "Emergency Medicine",
    department: "ER",
    on_call: true
  }
]

doctors =
  Enum.map(doctors_data, fn data ->
    {:ok, account} =
      %Account{}
      |> Account.create_changeset(%{
        email: data.email,
        password: "Doctor!Secure2025",
        role: "doctor"
      })
      |> Repo.insert(on_conflict: [set: [updated_at: DateTime.utc_now()]], conflict_target: [:email])

    {:ok, profile} =
      %DoctorProfile{}
      |> DoctorProfile.changeset(%{
        account_id: account.id,
        npi_number: data.npi_number,
        first_name: data.first_name,
        last_name: data.last_name,
        specialty: data.specialty,
        department: data.department,
        on_call: data.on_call
      })
      |> Repo.insert(on_conflict: [set: [updated_at: DateTime.utc_now()]], conflict_target: [:npi_number])

    Logger.info("Created doctor: #{data.first_name} #{data.last_name} (#{data.specialty})")
    {account, profile}
  end)

[{_, dr_chen}, {_, dr_patel}, {_, _dr_morrison}] = doctors

# =============================================================================
# 3. Nurse account
# =============================================================================

{:ok, _nurse} =
  %Account{}
  |> Account.create_changeset(%{
    email: "nurse.johnson@healthtrack.dev",
    password: "Nurse!Secure2025",
    role: "nurse"
  })
  |> Repo.insert(on_conflict: :nothing, conflict_target: [:email])

# =============================================================================
# 4. Patients
# =============================================================================

patients_data = [
  %{
    mrn: "MRN-001001",
    first_name: "James",
    last_name: "Hartley",
    dob: ~D[1948-03-12],
    blood_type: "O+",
    ward: "ICU",
    room_number: "ICU-04",
    doctor_id: dr_chen.id,
    diagnoses: ["Congestive Heart Failure", "Hypertension", "Type 2 Diabetes"]
  },
  %{
    mrn: "MRN-001002",
    first_name: "Margaret",
    last_name: "Kowalski",
    dob: ~D[1955-07-28],
    blood_type: "A-",
    ward: "Cardiology",
    room_number: "CARD-12",
    doctor_id: dr_chen.id,
    diagnoses: ["Atrial Fibrillation", "Coronary Artery Disease"]
  },
  %{
    mrn: "MRN-001003",
    first_name: "Roberto",
    last_name: "Navarro",
    dob: ~D[1967-11-05],
    blood_type: "B+",
    ward: "General",
    room_number: "GEN-23",
    doctor_id: dr_patel.id,
    diagnoses: ["COPD", "Pneumonia"]
  },
  %{
    mrn: "MRN-001004",
    first_name: "Yuki",
    last_name: "Tanaka",
    dob: ~D[1972-04-19],
    blood_type: "AB+",
    ward: "General",
    room_number: "GEN-31",
    doctor_id: dr_patel.id,
    diagnoses: ["Sepsis", "Acute Kidney Injury"]
  }
]

patients =
  Enum.map(patients_data, fn data ->
    {:ok, patient} =
      %Patient{}
      |> Patient.create_changeset(%{
        "mrn" => data.mrn,
        "first_name" => data.first_name,
        "last_name" => data.last_name,
        "date_of_birth" => data.dob,
        "blood_type" => data.blood_type,
        "ward" => data.ward,
        "room_number" => data.room_number,
        "primary_doctor_id" => data.doctor_id,
        "status" => "active"
      })
      |> Repo.insert(on_conflict: :nothing, conflict_target: [:mrn])

    Logger.info("Created patient: #{data.first_name} #{data.last_name} (#{data.mrn})")
    patient
  end)

[james, margaret, roberto, yuki] = patients

# =============================================================================
# 5. Vitals readings — last 24 hours of simulated data
# =============================================================================

now = DateTime.utc_now()

vitals_seeds = [
  # James — ICU patient with abnormal values
  {james.id, "heart_rate_bpm", 118, nil, nil, nil, nil, nil, nil},
  {james.id, "heart_rate_bpm", 122, nil, nil, nil, nil, nil, nil},
  {james.id, "spo2_pct", nil, "94.2", nil, nil, nil, nil, nil},
  {james.id, "spo2_pct", nil, "93.8", nil, nil, nil, nil, nil},
  {james.id, "systolic_bp_mmhg", nil, nil, 158, 95, nil, nil, nil},
  # Margaret — stable cardiac patient
  {margaret.id, "heart_rate_bpm", 68, nil, nil, nil, nil, nil, nil},
  {margaret.id, "spo2_pct", nil, "97.5", nil, nil, nil, nil, nil},
  {margaret.id, "systolic_bp_mmhg", nil, nil, 135, 82, nil, nil, nil},
  # Roberto — respiratory issues
  {roberto.id, "spo2_pct", nil, "91.0", nil, nil, 22, nil, nil},
  {roberto.id, "respiratory_rate_rpm", nil, nil, nil, nil, 26, nil, nil},
  {roberto.id, "temperature_celsius", nil, nil, nil, nil, nil, "38.9", nil},
  # Yuki — sepsis
  {yuki.id, "heart_rate_bpm", 105, nil, nil, nil, nil, nil, nil},
  {yuki.id, "temperature_celsius", nil, nil, nil, nil, nil, "39.4", nil},
  {yuki.id, "systolic_bp_mmhg", nil, nil, 92, 58, nil, nil, nil}
]

Enum.each(Enum.with_index(vitals_seeds), fn {{patient_id, _, hr, spo2, sys, dia, rr, temp, glucose}, idx} ->
  recorded_at = DateTime.add(now, -(idx * 20 * 60), :second)

  attrs = %{
    patient_id: patient_id,
    heart_rate_bpm: hr,
    spo2_pct: spo2 && Decimal.new(spo2),
    systolic_bp_mmhg: sys,
    diastolic_bp_mmhg: dia,
    respiratory_rate_rpm: rr,
    temperature_celsius: temp && Decimal.new(temp),
    glucose_mgdl: glucose,
    source: "wearable",
    recorded_at: recorded_at,
    received_at: recorded_at,
    inserted_at: recorded_at
  }
  |> Enum.reject(fn {_k, v} -> is_nil(v) end)
  |> Map.new()

  Repo.insert_all("vitals_readings", [attrs])
end)

Logger.info("Created #{length(vitals_seeds)} vitals readings")

# =============================================================================
# 6. Alert rules
# =============================================================================

[{doctor_chen_account, dr_chen_profile} | _] = doctors

alert_rules_data = [
  %{
    vital_sign: "heart_rate_bpm",
    condition: ">",
    threshold_value: Decimal.new("130"),
    severity: "high",
    patient_id: james.id,
    created_by_id: dr_chen.id
  },
  %{
    vital_sign: "spo2_pct",
    condition: "<",
    threshold_value: Decimal.new("92.0"),
    severity: "critical",
    consecutive_readings_required: 2,
    patient_id: james.id,
    created_by_id: dr_chen.id
  },
  %{
    vital_sign: "respiratory_rate_rpm",
    condition: ">",
    threshold_value: Decimal.new("24"),
    severity: "medium",
    patient_id: roberto.id,
    created_by_id: dr_patel.id
  },
  # Global default rules (no patient_id)
  %{
    vital_sign: "heart_rate_bpm",
    condition: ">",
    threshold_value: Decimal.new("150"),
    severity: "critical",
    patient_id: nil,
    created_by_id: dr_chen.id
  }
]

Enum.each(alert_rules_data, fn attrs ->
  %AlertRule{}
  |> AlertRule.changeset(attrs)
  |> Repo.insert(on_conflict: :nothing)
end)

Logger.info("Created #{length(alert_rules_data)} alert rules")

# =============================================================================
# 7. Medication schedules
# =============================================================================

med_seeds = [
  %{
    patient_id: james.id,
    prescribed_by_id: dr_chen.id,
    drug_name: "Furosemide",
    drug_code: "RxNorm:4603",
    dosage_amount: Decimal.new("40"),
    dosage_unit: "mg",
    route: "oral",
    frequency: "twice_daily",
    scheduled_times: [~T[08:00:00], ~T[20:00:00]],
    start_date: Date.utc_today() |> Date.add(-7),
    status: "active"
  },
  %{
    patient_id: james.id,
    prescribed_by_id: dr_chen.id,
    drug_name: "Lisinopril",
    drug_code: "RxNorm:29046",
    dosage_amount: Decimal.new("10"),
    dosage_unit: "mg",
    route: "oral",
    frequency: "daily",
    scheduled_times: [~T[08:00:00]],
    start_date: Date.utc_today() |> Date.add(-14),
    status: "active"
  },
  %{
    patient_id: margaret.id,
    prescribed_by_id: dr_chen.id,
    drug_name: "Metoprolol Succinate",
    drug_code: "RxNorm:866427",
    dosage_amount: Decimal.new("25"),
    dosage_unit: "mg",
    route: "oral",
    frequency: "daily",
    scheduled_times: [~T[09:00:00]],
    start_date: Date.utc_today() |> Date.add(-30),
    status: "active"
  },
  %{
    patient_id: roberto.id,
    prescribed_by_id: dr_patel.id,
    drug_name: "Azithromycin",
    drug_code: "RxNorm:308460",
    dosage_amount: Decimal.new("500"),
    dosage_unit: "mg",
    route: "iv",
    frequency: "daily",
    scheduled_times: [~T[12:00:00]],
    start_date: Date.utc_today() |> Date.add(-3),
    end_date: Date.utc_today() |> Date.add(4),
    status: "active"
  }
]

Enum.each(med_seeds, fn attrs ->
  %MedicationSchedule{}
  |> MedicationSchedule.changeset(attrs)
  |> Repo.insert(on_conflict: :nothing)
end)

Logger.info("Created #{length(med_seeds)} medication schedules")

Logger.info("""

=============================================================================
Seed data created successfully!

Login credentials:
  Admin:   admin@healthtrack.dev / Admin!Secure2025
  Doctor:  dr.chen@healthtrack.dev / Doctor!Secure2025
  Doctor:  dr.patel@healthtrack.dev / Doctor!Secure2025
  Nurse:   nurse.johnson@healthtrack.dev / Nurse!Secure2025

Patients:
  James Hartley  (MRN-001001) — ICU, Dr. Chen
  Margaret Kowalski (MRN-001002) — Cardiology, Dr. Chen
  Roberto Navarro (MRN-001003) — General, Dr. Patel
  Yuki Tanaka (MRN-001004) — General, Dr. Patel
=============================================================================
""")
