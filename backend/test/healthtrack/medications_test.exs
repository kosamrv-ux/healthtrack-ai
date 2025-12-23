defmodule Healthtrack.MedicationsTest do
  use Healthtrack.DataCase, async: true

  alias Healthtrack.Medications

  import Healthtrack.Factory

  describe "create_schedule/3" do
    test "doctor creates a valid medication schedule" do
      doctor_account = insert(:account, role: "doctor")
      _doctor_profile = insert(:doctor_profile, account_id: doctor_account.id)
      patient = insert(:patient)

      attrs = %{
        "drug_name" => "Metformin",
        "drug_code" => "NDC-0093-0502",
        "dosage_amount" => "500",
        "dosage_unit" => "mg",
        "route" => "oral",
        "frequency" => "twice_daily",
        "start_date" => Date.to_iso8601(Date.utc_today()),
        "reminder_enabled" => true
      }

      assert {:ok, schedule} = Medications.create_schedule(patient.id, doctor_account, attrs)
      assert schedule.drug_name == "Metformin"
      assert schedule.patient_id == patient.id
      assert schedule.status == "active"
    end

    test "returns error when start_date is missing" do
      doctor_account = insert(:account, role: "doctor")
      patient = insert(:patient)

      attrs = %{
        "drug_name" => "Lisinopril",
        "dosage_amount" => "10",
        "dosage_unit" => "mg",
        "route" => "oral",
        "frequency" => "once_daily"
      }

      assert {:error, changeset} = Medications.create_schedule(patient.id, doctor_account, attrs)
      assert errors_on(changeset).start_date
    end

    test "returns error when end_date is before start_date" do
      doctor_account = insert(:account, role: "doctor")
      patient = insert(:patient)

      attrs = %{
        "drug_name" => "Atorvastatin",
        "dosage_amount" => "20",
        "dosage_unit" => "mg",
        "route" => "oral",
        "frequency" => "once_daily",
        "start_date" => Date.to_iso8601(Date.utc_today()),
        "end_date" => Date.to_iso8601(Date.add(Date.utc_today(), -1))
      }

      assert {:error, changeset} = Medications.create_schedule(patient.id, doctor_account, attrs)
      assert errors_on(changeset).end_date
    end
  end

  describe "list_active_schedules/1" do
    test "returns only active schedules for the patient" do
      patient = insert(:patient)
      doctor = insert(:account, role: "doctor")

      active = insert(:medication_schedule, patient_id: patient.id, status: "active")
      _discontinued = insert(:medication_schedule,
        patient_id: patient.id,
        status: "discontinued"
      )

      schedules = Medications.list_active_schedules(patient.id)
      ids = Enum.map(schedules, & &1.id)

      assert active.id in ids
      assert length(schedules) == 1
    end

    test "returns empty list for patient with no schedules" do
      patient = insert(:patient)
      assert [] = Medications.list_active_schedules(patient.id)
    end
  end

  describe "discontinue_schedule/2" do
    test "marks schedule as discontinued with reason" do
      patient = insert(:patient)
      schedule = insert(:medication_schedule, patient_id: patient.id, status: "active")

      assert {:ok, updated} =
               Medications.discontinue_schedule(schedule.id, "Patient reported side effects")

      assert updated.status == "discontinued"
      assert updated.discontinuation_reason == "Patient reported side effects"
    end

    test "returns not_found for nonexistent schedule" do
      assert {:error, :not_found} =
               Medications.discontinue_schedule(Ecto.UUID.generate(), "any reason")
    end
  end
end
