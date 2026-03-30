defmodule Healthtrack.Workers.RiskScoringWorker do
  @moduledoc """
  Oban worker that recomputes risk scores for all admitted patients.

  Scheduled every 5 minutes via Oban.Plugins.Cron. Each run fetches
  all admitted patient IDs and enqueues individual per-patient jobs
  so that failure of one patient's score does not affect others.

  Per-patient jobs run in the :default queue with max_attempts: 3.
  Risk score is also recomputed inline (synchronously) when:
  - A new critical or high alert event is created
  - An alert is acknowledged
  """

  use Oban.Worker, queue: :scheduled, max_attempts: 1

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Patients.Patient

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"mode" => "batch"}}) do
    # Enqueue per-patient jobs for all admitted patients
    patient_ids =
      from(p in Patient,
        where: p.status == "admitted",
        where: is_nil(p.deleted_at),
        select: p.id
      )
      |> Repo.all()

    Logger.info("risk_scoring.batch_enqueue", count: length(patient_ids))

    patient_ids
    |> Enum.map(fn id ->
      new(%{"patient_id" => id, "mode" => "single"}, queue: :default, max_attempts: 3)
    end)
    |> Oban.insert_all()

    :ok
  end

  def perform(%Oban.Job{args: %{"patient_id" => patient_id, "mode" => "single"}}) do
    case Healthtrack.Risk.RiskScorer.compute_and_store(patient_id) do
      {:ok, score} ->
        Logger.debug("risk_scoring.computed", patient_id: patient_id, score: score)
        :ok

      {:error, reason} ->
        Logger.warning("risk_scoring.failed", patient_id: patient_id, reason: inspect(reason))
        {:error, reason}
    end
  end
end
