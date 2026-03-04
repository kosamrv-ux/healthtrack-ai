defmodule Healthtrack.Workers.WorkerConfig do
  @moduledoc """
  Centralised Oban queue and worker configuration.

  ## Queue Design

  | Queue         | Concurrency | Purpose                                           |
  |---------------|-------------|---------------------------------------------------|
  | :alerts       | 20          | Alert evaluation and broadcast — latency critical |
  | :notifications| 10          | Push/SMS/email notifications — slightly lower pri |
  | :ingest       | 30          | Wearable reading pre-processing (bursty)          |
  | :default      | 5           | General background work                           |
  | :scheduled    | 3           | Cron-style recurring jobs                         |
  | :dead_letter  | 2           | Dead-letter queue drainer                         |

  ## Retry Strategy

  Workers that touch external services (notifications, AI calls) use
  exponential backoff capped at 4 h. Pure in-process workers (alert eval)
  retry immediately up to 5 times before routing to dead-letter.

  ## Dead-Letter Handling

  Jobs that exhaust max_attempts are moved to state "discarded" by Oban.
  DeadLetterDrainWorker runs every 10 minutes, logs the failure to the
  audit table, and optionally pages on-call via PagerDuty for
  :alerts and :notifications queue discards.
  """

  @doc """
  Returns the Oban configuration keyword list for use in config/runtime.exs.

  Usage:
      config :healthtrack, Oban,
        repo: Healthtrack.Repo,
        queues: Healthtrack.Workers.WorkerConfig.queues(),
        plugins: Healthtrack.Workers.WorkerConfig.plugins()
  """
  def queues do
    [
      alerts: [limit: 20, paused: false],
      notifications: [limit: 10, paused: false],
      ingest: [limit: 30, paused: false],
      default: [limit: 5, paused: false],
      scheduled: [limit: 3, paused: false],
      dead_letter: [limit: 2, paused: false]
    ]
  end

  def plugins do
    [
      # Prune completed/discarded jobs after 7 days (HIPAA: retain audit trail
      # for 6 years — jobs are a secondary record, audit_logs table is primary)
      {Oban.Plugins.Pruner, max_age: 7 * 24 * 3600},

      # Cron-scheduled jobs
      {Oban.Plugins.Cron,
       crontab: [
         # Medication reminder evaluation — every 5 minutes
         {"*/5 * * * *", Healthtrack.Workers.MedicationReminderWorker},
         # Dead-letter drain — every 10 minutes
         {"*/10 * * * *", Healthtrack.Workers.DeadLetterDrainWorker},
         # Nightly stale wearable device check
         {"0 2 * * *", Healthtrack.Workers.StaleDeviceCheckWorker},
         # Weekly metrics report
         {"0 8 * * 1", Healthtrack.Workers.WeeklyMetricsWorker}
       ]},

      # Rescue orphaned jobs that were executing when a node crashed
      {Oban.Plugins.Lifeline,
       rescue_after: :timer.minutes(5),
       interval: :timer.minutes(1)}
    ]
  end

  @doc """
  Standard retry options for workers that call external services.
  Uses exponential backoff with jitter, capped at 4 hours.
  """
  def external_service_retry_opts do
    [
      max_attempts: 8,
      backoff: fn attempt ->
        # Exponential backoff: 2^attempt seconds + up to 30 s jitter
        base = :math.pow(2, attempt) |> round()
        jitter = :rand.uniform(30)
        min(base + jitter, 4 * 3600)
      end
    ]
  end

  @doc "Retry options for fast in-process workers (alert evaluation)."
  def fast_retry_opts do
    [max_attempts: 5, backoff: fn attempt -> attempt * 2 end]
  end
end
