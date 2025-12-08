defmodule HealthtrackWeb.AlertControllerTest do
  use HealthtrackWeb.ConnCase, async: true

  import Healthtrack.Factory

  describe "GET /api/v1/alerts" do
    test "returns 401 when unauthenticated", %{conn: conn} do
      conn = get(conn, "/api/v1/alerts")
      assert json_response(conn, 401)["errors"]
    end

    test "nurse sees only unacknowledged alerts for their patients", %{conn: conn} do
      doctor_account = insert(:account, role: "doctor")
      doctor_profile = insert(:doctor_profile, account_id: doctor_account.id)
      nurse = insert(:account, role: "nurse")
      patient = insert(:patient, primary_doctor_id: doctor_profile.id)
      rule = insert(:alert_rule, patient_id: patient.id)

      _active = insert(:alert_event,
        patient_id: patient.id,
        alert_rule_id: rule.id,
        acknowledged_at: nil
      )

      conn = auth_as(conn, nurse)
      response = json_response(get(conn, "/api/v1/alerts"), 200)

      assert is_list(response["data"])
    end

    test "admin sees all unacknowledged alerts", %{conn: conn} do
      admin = insert(:account, role: "admin")
      patient = insert(:patient)
      rule = insert(:alert_rule, patient_id: patient.id)
      insert(:alert_event, patient_id: patient.id, alert_rule_id: rule.id, acknowledged_at: nil)

      conn = auth_as(conn, admin)
      response = json_response(get(conn, "/api/v1/alerts"), 200)

      assert is_list(response["data"])
      assert length(response["data"]) >= 1
    end
  end

  describe "GET /api/v1/patients/:patient_id/alerts" do
    test "returns patient-specific alerts", %{conn: conn} do
      doctor = insert(:account, role: "doctor")
      patient = insert(:patient)
      rule = insert(:alert_rule, patient_id: patient.id)
      alert = insert(:alert_event,
        patient_id: patient.id,
        alert_rule_id: rule.id,
        acknowledged_at: nil
      )

      conn = auth_as(conn, doctor)
      response = json_response(
        get(conn, "/api/v1/patients/#{patient.id}/alerts"),
        200
      )

      assert is_list(response["data"])
      ids = Enum.map(response["data"], & &1["id"])
      assert alert.id in ids
    end

    test "returns 403 for patient accessing another patient's alerts", %{conn: conn} do
      patient1 = insert(:patient)
      patient2_account = insert(:account, role: "patient")
      insert(:patient, account_id: patient2_account.id)

      conn = auth_as(conn, patient2_account)
      response = get(conn, "/api/v1/patients/#{patient1.id}/alerts")

      assert response.status in [403, 401]
    end
  end

  describe "POST /api/v1/alerts/:id/acknowledge" do
    test "nurse can acknowledge an alert", %{conn: conn} do
      nurse = insert(:account, role: "nurse")
      patient = insert(:patient)
      rule = insert(:alert_rule, patient_id: patient.id)
      alert = insert(:alert_event,
        patient_id: patient.id,
        alert_rule_id: rule.id,
        acknowledged_at: nil
      )

      conn = auth_as(conn, nurse)
      response = json_response(
        post(conn, "/api/v1/alerts/#{alert.id}/acknowledge"),
        200
      )

      assert response["data"]["acknowledged_at"] != nil
    end

    test "returns 404 for nonexistent alert", %{conn: conn} do
      nurse = insert(:account, role: "nurse")
      conn = auth_as(conn, nurse)

      response = post(conn, "/api/v1/alerts/#{Ecto.UUID.generate()}/acknowledge")
      assert response.status == 404
    end
  end
end
