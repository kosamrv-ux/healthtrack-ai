defmodule Healthtrack.PatientsTest do
  @moduledoc """
  Tests for the Patients context.
  Covers: creation, retrieval (with authorization scoping), and soft delete.
  """

  use Healthtrack.DataCase, async: true

  alias Healthtrack.{Patients, Accounts}
  alias Healthtrack.Patients.Patient

  describe "create_patient/2" do
    setup do
      doctor_account = insert(:account, role: "doctor")
      doctor_profile = insert(:doctor_profile, account: doctor_account)
      admin = insert(:admin_account)

      {:ok, doctor_account: doctor_account, doctor_profile: doctor_profile, admin: admin}
    end

    test "creates a patient when called by a doctor", %{doctor_account: doctor} do
      attrs = %{
        "mrn" => "MRN-TEST-001",
        "first_name" => "Jane",
        "last_name" => "Doe",
        "date_of_birth" => ~D[1985-03-22],
        "ward" => "ICU"
      }

      assert {:ok, %Patient{} = patient} = Patients.create_patient(doctor, attrs)
      assert patient.mrn == "MRN-TEST-001"
      assert patient.status == "active"
      assert patient.ward == "ICU"
      refute is_nil(patient.first_name_encrypted)
    end

    test "creates a patient when called by an admin", %{admin: admin} do
      attrs = %{
        "mrn" => "MRN-TEST-002",
        "first_name" => "John",
        "last_name" => "Smith",
        "date_of_birth" => ~D[1960-07-14]
      }

      assert {:ok, %Patient{}} = Patients.create_patient(admin, attrs)
    end

    test "returns forbidden when called by a nurse" do
      nurse = insert(:nurse_account)

      attrs = %{
        "mrn" => "MRN-TEST-003",
        "first_name" => "Alice",
        "last_name" => "Johnson",
        "date_of_birth" => ~D[1970-01-01]
      }

      assert {:error, :forbidden} = Patients.create_patient(nurse, attrs)
    end

    test "returns error when MRN is duplicate", %{doctor_account: doctor} do
      insert(:patient, mrn: "MRN-DUPE-001")

      attrs = %{
        "mrn" => "MRN-DUPE-001",
        "first_name" => "Bob",
        "last_name" => "Jones",
        "date_of_birth" => ~D[1975-06-10]
      }

      assert {:error, changeset} = Patients.create_patient(doctor, attrs)
      assert %{mrn: ["a patient with this MRN already exists"]} = errors_on(changeset)
    end

    test "rejects future date of birth", %{doctor_account: doctor} do
      future_dob = Date.add(Date.utc_today(), 30)

      attrs = %{
        "mrn" => "MRN-TEST-004",
        "first_name" => "Future",
        "last_name" => "Person",
        "date_of_birth" => future_dob
      }

      assert {:error, changeset} = Patients.create_patient(doctor, attrs)
      assert %{date_of_birth: ["cannot be in the future"]} = errors_on(changeset)
    end
  end

  describe "get_patient/2" do
    setup do
      doctor_account = insert(:account, role: "doctor")
      doctor = insert(:doctor_profile, account: doctor_account)
      patient = insert(:patient, primary_doctor_id: doctor.id)
      other_doctor_account = insert(:account, role: "doctor")
      _other_doctor = insert(:doctor_profile, account: other_doctor_account)

      {:ok,
       doctor_account: doctor_account,
       patient: patient,
       other_doctor_account: other_doctor_account}
    end

    test "returns patient when doctor is the primary doctor", %{
      doctor_account: doctor,
      patient: patient
    } do
      assert {:ok, found} = Patients.get_patient(doctor, patient.id)
      assert found.id == patient.id
    end

    test "returns forbidden when doctor is not the primary doctor", %{
      other_doctor_account: other_doctor,
      patient: patient
    } do
      assert {:error, :forbidden} = Patients.get_patient(other_doctor, patient.id)
    end

    test "returns not_found for nonexistent patient ID", %{doctor_account: doctor} do
      fake_id = Ecto.UUID.generate()
      assert {:error, :not_found} = Patients.get_patient(doctor, fake_id)
    end

    test "admin can access any patient" do
      admin = insert(:admin_account)
      patient = insert(:patient)

      assert {:ok, found} = Patients.get_patient(admin, patient.id)
      assert found.id == patient.id
    end
  end

  describe "delete_patient/2" do
    test "soft-deletes the patient (sets deleted_at)" do
      admin = insert(:admin_account)
      patient = insert(:patient)

      assert {:ok, deleted} = Patients.delete_patient(admin, patient.id)
      refute is_nil(deleted.deleted_at)
    end

    test "non-admin cannot delete a patient" do
      doctor = insert(:account, role: "doctor")
      patient = insert(:patient)

      assert {:error, :forbidden} = Patients.delete_patient(doctor, patient.id)
    end
  end

  # ---------------------------------------------------------------------------
  # Helper
  # ---------------------------------------------------------------------------

  defp errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {msg, opts} ->
      Regex.replace(~r"%{(\w+)}", msg, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
