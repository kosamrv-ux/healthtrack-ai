defmodule Healthtrack.Workers.AlertEvaluationWorker do
  @moduledoc """
  Oban worker that evaluates alert rules after a new vitals reading is ingested.

  Flow:
  1. Load the vitals reading from the DB
  2. Load all active alert rules for this patient (patient-specific + global defaults)
  3. For each rule, check if the reading's vital sign breaches the threshold
  4. If consecutive_readings_required > 1, count recent consecutive breaches
  5. If a new breach is detected, insert an AlertEvent and enqueue AlertBroadcastWorker

  This worker is enqueued in the :alerts queue with high priority.
  """

  use Oban.Worker, queue: :alerts, max_attempts: 3

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Vitals.VitalsReading
  alias Healthtrack.Alerts.{AlertRule, AlertEvent}
  alias Healthtrack.Workers.{AlertBroadcastWorker, AlertNotificationWorker}

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"patient_id" => patient_id, "reading_id" => _reading_id, "recorded_at" => recorded_at_str}}) do
    # For partitioned tables we look up by patient_id + recorded_at window
    {:ok, recorded_at, _} = DateTime.from_iso8601(recorded_at_str)
    window_start = DateTime.add(recorded_at, -5, :second)
    window_end = DateTime.add(recorded_at, 5, :second)

    reading =
      from(v in VitalsReading,
        where: v.patient_id == ^patient_id,
        where: v.recorded_at >= ^window_start,
        where: v.recorded_at <= ^window_end,
        order_by: [desc: v.recorded_at],
        limit: 1
      )
      |> Repo.one()

    if is_nil(reading) do
      Logger.warning("AlertEvaluationWorker: reading not found", patient_id: patient_id)
      :ok
    else
      evaluate_rules_for_reading(reading)
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp evaluate_rules_for_reading(reading) do
    rules = load_active_rules(reading.patient_id)
    vital_values = VitalsReading.vital_values(reading)

    Enum.each(rules, fn rule ->
      evaluate_single_rule(reading, rule, vital_values)
    end)

    :ok
  end

  defp load_active_rules(patient_id) do
    from(r in AlertRule,
      where: r.is_active == true,
      where: is_nil(r.patient_id) or r.patient_id == ^patient_id
    )
    |> Repo.all()
  end

  defp evaluate_single_rule(reading, rule, vital_values) do
    vital_key = String.to_existing_atom(rule.vital_sign)
    actual_value = Map.get(vital_values, vital_key)

    if is_nil(actual_value) do
      # Reading doesn't contain this vital — skip
      :ok
    else
      numeric_actual = to_float(actual_value)
      numeric_threshold = Decimal.to_float(rule.threshold_value)

      breaches = if rule.consecutive_readings_required > 1 do
        # Count consecutive breaches in the last 10 minutes
        since = DateTime.add(reading.recorded_at, -600, :second)
        Healthtrack.Vitals.count_consecutive_breaches(
          reading.patient_id, rule.vital_sign, rule.condition,
          rule.threshold_value, since
        )
      else
        if condition_matches?(numeric_actual, rule.condition, numeric_threshold), do: 1, else: 0
      end

      if breaches >= rule.consecutive_readings_required do
        # Check if there's already an unacknowledged alert for this rule + patient
        # to avoid flooding (debounce)
        unless active_alert_exists?(rule.id, reading.patient_id) do
          create_alert_event(reading, rule, numeric_actual)
        end
      end
    end
  end

  defp create_alert_event(reading, rule, actual_value) do
    message = build_alert_message(rule, actual_value)

    attrs = %{
      alert_rule_id: rule.id,
      patient_id: reading.patient_id,
      vitals_reading_id: reading.id,
      vital_sign: rule.vital_sign,
      threshold_value: rule.threshold_value,
      actual_value: Decimal.new("#{actual_value}"),
      severity: rule.severity,
      message: message,
      triggered_at: DateTime.utc_now()
    }

    case Repo.insert(AlertEvent.changeset(%AlertEvent{}, attrs)) do
      {:ok, event} ->
        Logger.info("alert.triggered",
          alert_event_id: event.id,
          patient_id: reading.patient_id,
          vital_sign: rule.vital_sign,
          severity: rule.severity,
          actual_value: actual_value
        )

        # Enqueue broadcast and notification jobs
        %{alert_event_id: event.id}
        |> AlertBroadcastWorker.new(queue: :alerts)
        |> Oban.insert()

        %{alert_event_id: event.id}
        |> AlertNotificationWorker.new(queue: :notifications)
        |> Oban.insert()

      {:error, changeset} ->
        Logger.error("alert.create_failed", errors: inspect(changeset.errors))
    end
  end

  defp active_alert_exists?(alert_rule_id, patient_id) do
    from(e in AlertEvent,
      where: e.alert_rule_id == ^alert_rule_id,
      where: e.patient_id == ^patient_id,
      where: is_nil(e.acknowledged_at),
      limit: 1
    )
    |> Repo.exists?()
  end

  defp build_alert_message(rule, actual_value) do
    sign_label =
      case rule.vital_sign do
        "heart_rate_bpm" -> "Heart rate"
        "spo2_pct" -> "SpO₂"
        "systolic_bp_mmhg" -> "Systolic BP"
        "diastolic_bp_mmhg" -> "Diastolic BP"
        "respiratory_rate_rpm" -> "Respiratory rate"
        "temperature_celsius" -> "Temperature"
        "glucose_mgdl" -> "Blood glucose"
        other -> other
      end

    units =
      case rule.vital_sign do
        "heart_rate_bpm" -> "bpm"
        "spo2_pct" -> "%"
        v when v in ["systolic_bp_mmhg", "diastolic_bp_mmhg"] -> "mmHg"
        "respiratory_rate_rpm" -> "rpm"
        "temperature_celsius" -> "°C"
        "glucose_mgdl" -> "mg/dL"
        _ -> ""
      end

    "#{sign_label} #{rule.condition} #{rule.threshold_value} #{units} (actual: #{:erlang.float_to_binary(actual_value, decimals: 1)} #{units})"
  end

  defp condition_matches?(actual, ">", threshold), do: actual > threshold
  defp condition_matches?(actual, ">=", threshold), do: actual >= threshold
  defp condition_matches?(actual, "<", threshold), do: actual < threshold
  defp condition_matches?(actual, "<=", threshold), do: actual <= threshold
  defp condition_matches?(actual, "=", threshold), do: actual == threshold

  defp to_float(%Decimal{} = d), do: Decimal.to_float(d)
  defp to_float(n) when is_integer(n), do: n * 1.0
  defp to_float(n) when is_float(n), do: n
end
