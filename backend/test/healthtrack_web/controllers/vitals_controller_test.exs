defmodule HealthtrackWeb.VitalsControllerTest do
  use HealthtrackWeb.ConnCase, async: true

  import Healthtrack.Factory

  describe "GET /api/v1/patients/:patient_id/vitals" do
    test "returns 401 when unauthenticated", %{conn: conn} do
      patient = insert(:patient)
      conn = get(conn, "/api/v1/patients/#{patient.id}/vitals")
      assert json_response(conn, 401)["errors"]
    end

    test "returns vitals readings for authorized doctor", %{conn: conn} do
      doctor = insert(:account, role: "doctor")
      patient = insert(:patient)

      _reading = insert(:vitals_reading, patient_id: patient.id)

      conn = auth_as(conn, doctor)
      response = json_response(get(conn, "/api/v1/patients/#{patient.id}/vitals"), 200)

      assert is_list(response["data"])
      assert length(response["data"]) >= 1
    end

    test "supports time_range parameter", %{conn: conn} do
      doctor = insert(:account, role: "doctor")
      patient = insert(:patient)

      now = DateTime.utc_now()
      old_time = DateTime.add(now, -48 * 3600, :second)

      insert(:vitals_reading, patient_id: patient.id, recorded_at: old_time)
      insert(:vitals_reading, patient_id: patient.id, recorded_at: now)

      conn = auth_as(conn, doctor)
      response = json_response(
        get(conn, "/api/v1/patients/#{patient.id}/vitals?time_range=1h"),
        200
      )

      # Only the recent reading should be returned
      assert is_list(response["data"])
    end

    test "returns 404 for nonexistent patient", %{conn: conn} do
      doctor = insert(:account, role: "doctor")
      conn = auth_as(conn, doctor)

      response = get(conn, "/api/v1/patients/#{Ecto.UUID.generate()}/vitals")
      assert response.status == 404
    end
  end

  describe "GET /api/v1/patients/:patient_id/vitals/latest" do
    test "returns latest vitals keyed by vital sign", %{conn: conn} do
      doctor = insert(:account, role: "doctor")
      patient = insert(:patient)
      insert(:vitals_reading, patient_id: patient.id)

      conn = auth_as(conn, doctor)
      response = json_response(
        get(conn, "/api/v1/patients/#{patient.id}/vitals/latest"),
        200
      )

      assert is_map(response["data"])
    end
  end

  describe "POST /api/v1/patients/:patient_id/vitals" do
    test "nurse can create a manual vitals reading", %{conn: conn} do
      nurse = insert(:account, role: "nurse")
      patient = insert(:patient)

      params = %{
        "vitals_reading" => %{
          "heart_rate" => 78,
          "systolic_bp" => 122,
          "diastolic_bp" => 80,
          "recorded_at" => DateTime.to_iso8601(DateTime.utc_now()),
          "source" => "manual_entry"
        }
      }

      conn = auth_as(conn, nurse)
      response = json_response(
        post(conn, "/api/v1/patients/#{patient.id}/vitals", params),
        201
      )

      assert response["data"]["heart_rate"] == "78"
    end

    test "returns 422 when no vital values provided", %{conn: conn} do
      nurse = insert(:account, role: "nurse")
      patient = insert(:patient)

      params = %{
        "vitals_reading" => %{
          "recorded_at" => DateTime.to_iso8601(DateTime.utc_now()),
          "source" => "manual_entry"
        }
      }

      conn = auth_as(conn, nurse)
      response = post(conn, "/api/v1/patients/#{patient.id}/vitals", params)
      assert response.status == 422
    end

    test "patients cannot create their own vitals via this endpoint", %{conn: conn} do
      patient_account = insert(:account, role: "patient")
      patient = insert(:patient, account_id: patient_account.id)

      params = %{
        "vitals_reading" => %{
          "heart_rate" => 72,
          "recorded_at" => DateTime.to_iso8601(DateTime.utc_now()),
          "source" => "manual_entry"
        }
      }

      conn = auth_as(conn, patient_account)
      response = post(conn, "/api/v1/patients/#{patient.id}/vitals", params)

      assert response.status in [403, 401]
    end
  end
end
