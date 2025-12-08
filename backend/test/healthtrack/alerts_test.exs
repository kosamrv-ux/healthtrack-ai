defmodule Healthtrack.AlertsTest do
  use Healthtrack.DataCase, async: true

  alias Healthtrack.Alerts
  alias Healthtrack.Alerts.{AlertRule, AlertEvent}

  import Healthtrack.Factory

  describe "create_alert_rule/3" do
    test "doctor creates a valid alert rule" do
      doctor_account = insert(:account, role: "doctor")
      patient = insert(:patient)

      attrs = %{
        "vital_sign" => "heart_rate",
        "condition" => "greater_than",
        "threshold_value" => "120",
        "severity" => "critical",
        "consecutive_breaches_required" => 3
      }

      assert {:ok, rule} = Alerts.create_alert_rule(patient.id, doctor_account, attrs)
      assert rule.vital_sign == "heart_rate"
      assert rule.severity == "critical"
      assert rule.patient_id == patient.id
      assert rule.created_by_id == doctor_account.id
    end

    test "admin creates a valid alert rule" do
      admin = insert(:account, role: "admin")
      patient = insert(:patient)

      attrs = %{
        "vital_sign" => "spo2",
        "condition" => "less_than",
        "threshold_value" => "90",
        "severity" => "critical",
        "consecutive_breaches_required" => 2
      }

      assert {:ok, rule} = Alerts.create_alert_rule(patient.id, admin, attrs)
      assert rule.vital_sign == "spo2"
    end

    test "nurse cannot create alert rules" do
      nurse = insert(:account, role: "nurse")
      patient = insert(:patient)

      attrs = %{
        "vital_sign" => "heart_rate",
        "condition" => "greater_than",
        "threshold_value" => "110",
        "severity" => "warning"
      }

      assert {:error, :forbidden} = Alerts.create_alert_rule(patient.id, nurse, attrs)
    end

    test "returns error for invalid vital sign" do
      doctor = insert(:account, role: "doctor")
      patient = insert(:patient)

      attrs = %{
        "vital_sign" => "not_a_real_vital",
        "condition" => "greater_than",
        "threshold_value" => "100",
        "severity" => "warning"
      }

      assert {:error, changeset} = Alerts.create_alert_rule(patient.id, doctor, attrs)
      assert "is invalid" in errors_on(changeset).vital_sign
    end
  end

  describe "list_alert_rules/1" do
    test "returns alert rules for a patient" do
      patient = insert(:patient)
      doctor = insert(:account, role: "doctor")
      rule1 = insert(:alert_rule, patient_id: patient.id)
      rule2 = insert(:alert_rule, patient_id: patient.id, vital_sign: "spo2")
      _other_rule = insert(:alert_rule)

      rules = Alerts.list_alert_rules(patient.id)
      rule_ids = Enum.map(rules, & &1.id)

      assert rule1.id in rule_ids
      assert rule2.id in rule_ids
      assert length(rules) == 2
    end

    test "returns empty list for patient with no rules" do
      patient = insert(:patient)
      assert [] = Alerts.list_alert_rules(patient.id)
    end
  end

  describe "acknowledge_alert/2" do
    test "clinician can acknowledge an active alert" do
      nurse = insert(:account, role: "nurse")
      patient = insert(:patient)
      rule = insert(:alert_rule, patient_id: patient.id)

      alert = insert(:alert_event,
        patient_id: patient.id,
        alert_rule_id: rule.id,
        acknowledged_at: nil
      )

      assert {:ok, updated} = Alerts.acknowledge_alert(nurse, alert.id)
      assert updated.acknowledged_at != nil
      assert updated.acknowledged_by_id == nurse.id
    end

    test "returns not_found for nonexistent alert" do
      doctor = insert(:account, role: "doctor")
      fake_id = Ecto.UUID.generate()

      assert {:error, :not_found} = Alerts.acknowledge_alert(doctor, fake_id)
    end
  end

  describe "list_active_alerts_for_patient/1" do
    test "returns only unacknowledged alerts for the patient" do
      patient = insert(:patient)
      rule = insert(:alert_rule, patient_id: patient.id)

      active = insert(:alert_event,
        patient_id: patient.id,
        alert_rule_id: rule.id,
        acknowledged_at: nil
      )

      _acked = insert(:alert_event,
        patient_id: patient.id,
        alert_rule_id: rule.id,
        acknowledged_at: DateTime.utc_now()
      )

      alerts = Alerts.list_active_alerts_for_patient(patient.id)
      assert length(alerts) == 1
      assert hd(alerts).id == active.id
    end
  end
end
