defmodule Healthtrack.Workers.DeadLetterDrainWorker do
  @moduledoc """
  Oban worker that runs every 10 minutes to process discarded jobs.

  Discarded jobs are those that exhausted their max_attempts. This worker:
  1. Queries oban_jobs WHERE state = 'discarded' and not yet drained
  2. Logs each to the audit_logs table with the error details
  3. Pages PagerDuty for :alerts and :notifications queue failures
  4. Marks jobs with a "drained" tag to avoid re-processing

  This ensures no silently-dropped alert evaluation or notification goes
  unnoticed during an incident.
  """

  use Oban.Worker,
    queue: :dead_letter,
    max_attempts: 1,
    tags: ["dead_letter_drainer"]

  require Logger
  import Ecto.Query

  alias Healthtrack.Repo

  # Queues that require paging on-call when jobs are discarded
  @critical_queues ~w[alerts notifications]

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    discarded =
      from(j in Oban.Job,
        where: j.state == "discarded",
        where: not ("drained" in j.tags),
        limit: 100,
        order_by: [asc: j.discarded_at]
      )
      |> Repo.all()

    if Enum.empty?(discarded) do
      Logger.debug("dead_letter_drain: no discarded jobs")
      :ok
    else
      Logger.warning("dead_letter_drain: processing #{length(discarded)} discarded jobs")

      Enum.each(discarded, &process_discarded_job/1)
      :ok
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp process_discarded_job(job) do
    Logger.error("oban.job_discarded",
      job_id: job.id,
      queue: job.queue,
      worker: job.worker,
      attempt: job.attempt,
      discarded_at: job.discarded_at,
      errors: format_errors(job.errors)
    )

    # Write to audit log (best-effort, no raise)
    try do
      Repo.insert_all("audit_logs", [
        %{
          event_type: "oban.job_discarded",
          actor_id: nil,
          resource_type: "ObanJob",
          resource_id: "#{job.id}",
          metadata: Jason.encode!(%{
            queue: job.queue,
            worker: job.worker,
            attempt: job.attempt,
            errors: format_errors(job.errors)
          }),
          inserted_at: DateTime.utc_now(),
          updated_at: DateTime.utc_now()
        }
      ])
    rescue
      e -> Logger.error("dead_letter_drain: audit insert failed", error: inspect(e))
    end

    # Page on-call for critical queues
    if job.queue in @critical_queues do
      maybe_page_oncall(job)
    end

    # Mark as drained
    Repo.update_all(
      from(j in Oban.Job, where: j.id == ^job.id),
      push: [tags: "drained"]
    )
  end

  defp maybe_page_oncall(job) do
    pagerduty_key = System.get_env("PAGERDUTY_INTEGRATION_KEY")

    if pagerduty_key do
      payload = %{
        routing_key: pagerduty_key,
        event_action: "trigger",
        dedup_key: "oban_discard_#{job.id}",
        payload: %{
          summary: "Oban job discarded: #{job.worker} in #{job.queue} queue",
          severity: "error",
          source: "healthtrack-api",
          custom_details: %{
            job_id: job.id,
            queue: job.queue,
            worker: job.worker,
            errors: format_errors(job.errors)
          }
        }
      }

      # Fire-and-forget HTTP call to PagerDuty Events v2 API
      Task.start(fn ->
        :httpc.request(
          :post,
          {~c"https://events.pagerduty.com/v2/enqueue",
           [{~c"content-type", ~c"application/json"}],
           ~c"application/json",
           Jason.encode!(payload)},
          [],
          []
        )
      end)
    else
      Logger.warning("PAGERDUTY_INTEGRATION_KEY not set; skipping on-call page",
        job_id: job.id,
        queue: job.queue
      )
    end
  end

  defp format_errors(nil), do: []
  defp format_errors(errors) when is_list(errors) do
    Enum.map(errors, fn
      %{"error" => e, "attempt" => a} -> %{attempt: a, error: e}
      other -> other
    end)
  end
end
