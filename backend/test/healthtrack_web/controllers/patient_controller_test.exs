defmodule HealthtrackWeb.PatientControllerTest do
  @moduledoc """
  Integration tests for patient CRUD endpoints.
  Tests the full request/response cycle including auth, serialization, and HTTP status codes.
  """

  use HealthtrackWeb.ConnCase, async: true

  alias Healthtrack.Repo
  alias Healthtrack.Patients.Patient

  describe "GET /api/v1/patients" do
    test "returns 401 without authentication", %{conn: conn} do
      conn = get(conn, ~p"/api/v1/patients")

      assert conn.status == 401
      assert %{"errors" => [%{"code" => "UNAUTHORIZED"}]} = json_response(conn, 401)
    end

    test "returns paginated patient list for authenticated doctor", %{conn: conn} do
      doctor_account = insert(:account, role: "doctor")
      doctor = insert(:doctor_profile, account: doctor_account)
      insert_list(3, :patient, primary_doctor_id: doctor.id)
      # Another patient assigned to a different doctor — should not appear
      insert(:patient)

      conn =
        conn
        |> auth_as(doctor_account)
        |> get(~p"/api/v1/patients")

      assert conn.status == 200
      body = json_response(conn, 200)
      assert length(body["data"]) == 3
      assert body["meta"]["total"] == 3
      assert body["meta"]["page"] == 1
    end

    test "admin sees all patients", %{conn: conn} do
      admin = insert(:admin_account)
      insert_list(5, :patient)

      conn =
        conn
        |> auth_as(admin)
        |> get(~p"/api/v1/patients")

      assert conn.status == 200
      body = json_response(conn, 200)
      assert body["meta"]["total"] == 5
    end

    test "filters by ward parameter", %{conn: conn} do
      admin = insert(:admin_account)
      insert_list(2, :patient, ward: "ICU")
      insert_list(3, :patient, ward: "General")

      conn =
        conn
        |> auth_as(admin)
        |> get(~p"/api/v1/patients", ward: "ICU")

      assert conn.status == 200
      body = json_response(conn, 200)
      assert body["meta"]["total"] == 2
    end
  end

  describe "GET /api/v1/patients/:id" do
    setup do
      doctor_account = insert(:account, role: "doctor")
      doctor = insert(:doctor_profile, account: doctor_account)
      patient = insert(:patient, primary_doctor_id: doctor.id)

      {:ok, doctor_account: doctor_account, patient: patient}
    end

    test "returns patient data for authorized doctor", %{
      conn: conn,
      doctor_account: doctor,
      patient: patient
    } do
      conn =
        conn
        |> auth_as(doctor)
        |> get(~p"/api/v1/patients/#{patient.id}")

      assert conn.status == 200
      body = json_response(conn, 200)
      assert body["data"]["id"] == patient.id
      assert body["data"]["attributes"]["mrn"] == patient.mrn
    end

    test "returns 403 when doctor does not own the patient", %{conn: conn, patient: patient} do
      other_doctor_account = insert(:account, role: "doctor")
      _other_doctor = insert(:doctor_profile, account: other_doctor_account)

      conn =
        conn
        |> auth_as(other_doctor_account)
        |> get(~p"/api/v1/patients/#{patient.id}")

      assert conn.status == 403
    end

    test "returns 404 for nonexistent patient", %{conn: conn, doctor_account: doctor} do
      conn =
        conn
        |> auth_as(doctor)
        |> get(~p"/api/v1/patients/#{Ecto.UUID.generate()}")

      assert conn.status == 404
    end
  end

  describe "POST /api/v1/patients" do
    test "creates a patient and returns 201", %{conn: conn} do
      doctor_account = insert(:account, role: "doctor")
      _doctor = insert(:doctor_profile, account: doctor_account)

      conn =
        conn
        |> auth_as(doctor_account)
        |> post(~p"/api/v1/patients", %{
          patient: %{
            mrn: "MRN-CTRL-001",
            first_name: "Test",
            last_name: "Patient",
            date_of_birth: "1985-06-15",
            ward: "Cardiology"
          }
        })

      assert conn.status == 201
      body = json_response(conn, 201)
      patient_id = body["data"]["id"]
      assert patient_id != nil

      # Verify it's actually in the DB
      assert %Patient{mrn: "MRN-CTRL-001"} = Repo.get!(Patient, patient_id)
    end

    test "returns 422 when MRN is missing", %{conn: conn} do
      doctor_account = insert(:account, role: "doctor")
      _doctor = insert(:doctor_profile, account: doctor_account)

      conn =
        conn
        |> auth_as(doctor_account)
        |> post(~p"/api/v1/patients", %{
          patient: %{
            first_name: "Test",
            last_name: "Patient",
            date_of_birth: "1985-06-15"
          }
        })

      assert conn.status == 422
      body = json_response(conn, 422)
      error_fields = body["errors"] |> Enum.map(& &1["field"])
      assert :mrn in Enum.map(error_fields, &String.to_atom/1)
    end

    test "returns 403 when nurse attempts to create patient", %{conn: conn} do
      nurse = insert(:nurse_account)

      conn =
        conn
        |> auth_as(nurse)
        |> post(~p"/api/v1/patients", %{
          patient: %{mrn: "X", first_name: "X", last_name: "X", date_of_birth: "1990-01-01"}
        })

      assert conn.status == 403
    end
  end
end
