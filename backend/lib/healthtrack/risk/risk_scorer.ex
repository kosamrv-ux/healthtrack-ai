defmodule Healthtrack.Risk.RiskScorer do
  @moduledoc """
  Service module for computing and persisting patient risk scores.

  Risk scoring was previously inline in the AI triage controller. Extracted
  to its own module to:
  - Enable background pre-computation (RiskScoringWorker)
  - Allow the patient list to sort by risk without hitting the AI service
  - Decouple risk display from triage invocation

  ## Scoring algorithm (v1)

  Risk score is an integer 0–100 computed from a weighted combination of:

  | Factor                        | Weight | Notes                              |
  |-------------------------------|--------|------------------------------------|
  | Unacknowledged critical alerts| 40     | Per-alert, capped at 40            |
  | Unacknowledged high alerts    | 20     | Per-alert, capped at 20            |
  | SpO₂ < 90% in last 6 h       | 25     | Clinical hypoxia threshold         |
  | Heart rate > 120 or < 40 bpm | 15     | Tachycardia / bradycardia          |
  | Systolic BP > 180 or < 80    | 15     | Hypertensive emergency / shock     |
  | Active medication count > 10  | 5      | Polypharmacy indicator             |
  | No vitals in last 2 h         | 10     | Monitoring gap                     |

  Score is capped at 100. The specific weights are v1 heuristics pending
  clinical validation. See ADR-006 for the decision to use heuristic scoring
  vs ML inference for the patient list view.

  ## Persistence

  Scores are stored in `patients.risk_score` and `patients.risk_score_computed_at`.
  The RiskScoringWorker updates scores every 5 minutes per active patient.
  The score is also recomputed synchronously when an alert is created or
  acknowledged to keep the patient list current.
  """

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Patients.Patient
  alias Healthtrack.Alerts.AlertEvent
  alias Healthtrack.Vitals.VitalsReading

  @doc """
  Compute and persist the risk score for a single patient.
  Returns {:ok, score} or {:error, reason}.
  """
  @spec compute_and_store(Ecto.UUID.t()) :: {:ok, integer()} | {:error, term()}
  def compute_and_store(patient_id) do
    score = compute(patient_id)

    result =
      Repo.update_all(
        from(p in Patient, where: p.id == ^patient_id),
        set: [risk_score: score, risk_score_computed_at: DateTime.utc_now()]
      )

    case result do
      {1, _} ->
        Logger.debug("risk_scorer.updated", patient_id: patient_id, score: score)
        {:ok, score}

      {0, _} ->
        {:error, :patient_not_found}
    end
  end

  @doc "Compute risk score for a patient without persisting. Returns 0–100."
  @spec compute(Ecto.UUID.t()) :: integer()
  def compute(patient_id) do
    since_6h = DateTime.add(DateTime.utc_now(), -6 * 3600, :second)
    since_2h = DateTime.add(DateTime.utc_now(), -2 * 3600, :second)

    score = 0
    score = score + unacked_critical_alert_points(patient_id)
    score = score + unacked_high_alert_points(patient_id)
    score = score + spo2_hypoxia_points(patient_id, since_6h)
    score = score + heart_rate_points(patient_id, since_6h)
    score = score + systolic_bp_points(patient_id, since_6h)
    score = score + polypharmacy_points(patient_id)
    score = score + monitoring_gap_points(patient_id, since_2h)

    min(score, 100)
  end

  # ---------------------------------------------------------------------------
  # Scoring sub-components
  # ---------------------------------------------------------------------------

  defp unacked_critical_alert_points(patient_id) do
    count =
      Repo.aggregate(
        from(e in AlertEvent,
          where: e.patient_id == ^patient_id,
          where: e.severity == "critical",
          where: is_nil(e.acknowledged_at)
        ),
        :count
      )

    min(count * 40, 40)
  end

  defp unacked_high_alert_points(patient_id) do
    count =
      Repo.aggregate(
        from(e in AlertEvent,
          where: e.patient_id == ^patient_id,
          where: e.severity == "high",
          where: is_nil(e.acknowledged_at)
        ),
        :count
      )

    min(count * 20, 20)
  end

  defp spo2_hypoxia_points(patient_id, since) do
    low_reading =
      Repo.exists?(
        from(v in VitalsReading,
          where: v.patient_id == ^patient_id,
          where: v.recorded_at >= ^since,
          where: not is_nil(v.spo2_pct),
          where: v.spo2_pct < ^Decimal.new("90.0")
        )
      )

    if low_reading, do: 25, else: 0
  end

  defp heart_rate_points(patient_id, since) do
    abnormal =
      Repo.exists?(
        from(v in VitalsReading,
          where: v.patient_id == ^patient_id,
          where: v.recorded_at >= ^since,
          where: not is_nil(v.heart_rate_bpm),
          where: v.heart_rate_bpm > 120 or v.heart_rate_bpm < 40
        )
      )

    if abnormal, do: 15, else: 0
  end

  defp systolic_bp_points(patient_id, since) do
    abnormal =
      Repo.exists?(
        from(v in VitalsReading,
          where: v.patient_id == ^patient_id,
          where: v.recorded_at >= ^since,
          where: not is_nil(v.systolic_bp_mmhg),
          where: v.systolic_bp_mmhg > 180 or v.systolic_bp_mmhg < 80
        )
      )

    if abnormal, do: 15, else: 0
  end

  defp polypharmacy_points(patient_id) do
    count =
      Repo.aggregate(
        from(m in Healthtrack.Medications.MedicationSchedule,
          where: m.patient_id == ^patient_id,
          where: m.status == "active"
        ),
        :count
      )

    if count > 10, do: 5, else: 0
  end

  defp monitoring_gap_points(patient_id, since_2h) do
    recent_reading =
      Repo.exists?(
        from(v in VitalsReading,
          where: v.patient_id == ^patient_id,
          where: v.recorded_at >= ^since_2h
        )
      )

    if recent_reading, do: 0, else: 10
  end
end
