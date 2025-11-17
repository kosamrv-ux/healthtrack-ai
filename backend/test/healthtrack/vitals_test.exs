defmodule Healthtrack.VitalsTest do
  @moduledoc "Tests for the Vitals context: reading creation and validation."

  use Healthtrack.DataCase, async: true

  alias Healthtrack.Vitals
  alias Healthtrack.Vitals.VitalsReading

  describe "create_manual_reading/2" do
    setup do
      patient = insert(:patient)
      {:ok, patient: patient}
    end

    test "creates a reading with valid vital signs", %{patient: patient} do
      attrs = %{
        "heart_rate_bpm" => 72,
        "spo2_pct" => "98.5",
        "systolic_bp_mmhg" => 120,
        "diastolic_bp_mmhg" => 80,
        "recorded_at" => DateTime.utc_now() |> DateTime.to_iso8601()
      }

      assert {:ok, %VitalsReading{} = reading} =
               Vitals.create_manual_reading(patient.id, attrs)

      assert reading.heart_rate_bpm == 72
      assert reading.systolic_bp_mmhg == 120
      assert reading.source == "manual"
    end

    test "rejects reading with no vital sign values", %{patient: patient} do
      attrs = %{
        "recorded_at" => DateTime.utc_now() |> DateTime.to_iso8601()
      }

      assert {:error, changeset} = Vitals.create_manual_reading(patient.id, attrs)
      assert %{base: ["at least one vital sign value must be provided"]} =
               errors_on(changeset)
    end

    test "rejects heart rate out of physiological range", %{patient: patient} do
      attrs = %{
        "heart_rate_bpm" => 350,
        "recorded_at" => DateTime.utc_now() |> DateTime.to_iso8601()
      }

      assert {:error, changeset} = Vitals.create_manual_reading(patient.id, attrs)
      assert %{heart_rate_bpm: [_msg]} = errors_on(changeset)
    end

    test "rejects SpO2 below minimum threshold", %{patient: patient} do
      attrs = %{
        "spo2_pct" => "10.0",
        "recorded_at" => DateTime.utc_now() |> DateTime.to_iso8601()
      }

      assert {:error, changeset} = Vitals.create_manual_reading(patient.id, attrs)
      assert %{spo2_pct: [_msg]} = errors_on(changeset)
    end

    test "rejects reading more than 5 minutes in the future", %{patient: patient} do
      future_time = DateTime.add(DateTime.utc_now(), 600, :second)

      attrs = %{
        "heart_rate_bpm" => 75,
        "recorded_at" => DateTime.to_iso8601(future_time)
      }

      assert {:error, changeset} = Vitals.create_manual_reading(patient.id, attrs)
      assert %{recorded_at: [_msg]} = errors_on(changeset)
    end
  end

  describe "VitalsReading.vital_values/1" do
    test "returns only non-nil vital sign fields" do
      reading = %VitalsReading{
        heart_rate_bpm: 80,
        spo2_pct: Decimal.new("97.5"),
        systolic_bp_mmhg: nil,
        diastolic_bp_mmhg: nil,
        respiratory_rate_rpm: 16,
        temperature_celsius: nil,
        glucose_mgdl: nil
      }

      values = VitalsReading.vital_values(reading)

      assert Map.keys(values) == [:heart_rate_bpm, :respiratory_rate_rpm, :spo2_pct]
      assert values.heart_rate_bpm == 80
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
