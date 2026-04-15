defmodule Healthtrack.Workers.MedicationReminderWorker do
  @moduledoc """
  Oban worker that scans for medication schedules with upcoming doses
  and enqueues per-patient notification jobs.

  Runs every 5 minutes via Oban.Plugins.Cron (previously: hourly).
  Changed to 5 min in March 2026 — clinical feedback indicated hourly
  reminders were arriving late relative to scheduled dose times.

  Uses Oban.insert_all/2 for batch enqueue instead of per-schedule
  Oban.insert/1 calls — reduces DB round trips from O(n) to 1.

  Does NOT send notifications directly — delegates to AlertNotificationWorker
  so all notification delivery is centralised and retryable.
  """

  use Oban.Worker,
    queue: :scheduled,
    max_attempts: 3,
    unique: [period: 300, keys: [:worker]]  # 5-min window matches cron interval

  require Logger

  alias Healthtrack.Medications
  alias Healthtrack.Workers.AlertNotificationWorker

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    # Fetch schedules due in the next 5-minute window
    schedules = Medications.schedules_with_upcoming_doses(5)

    Logger.info("medication_reminder.scan", schedules_found: length(schedules))

    if Enum.empty?(schedules) do
      :ok
    else
      jobs =
        Enum.map(schedules, fn schedule ->
          AlertNotificationWorker.new(%{
            "type" => "medication_reminder",
            "patient_id" => schedule.patient_id,
            "schedule_id" => schedule.id,
            "drug_name" => schedule.drug_name,
            "dosage" => "#{schedule.dosage_amount} #{schedule.dosage_unit}",
            "frequency" => schedule.frequency,
            "due_at" => schedule.next_dose_at
          })
        end)

      # Batch insert all notification jobs in a single DB transaction
      case Oban.insert_all(jobs) do
        inserted when is_list(inserted) ->
          Logger.info("medication_reminder.enqueued",
            count: length(inserted),
            job_ids: Enum.map(inserted, & &1.id)
          )
          :ok

        {:error, reason} ->
          Logger.error("medication_reminder.batch_enqueue_failed", reason: inspect(reason))
          {:error, reason}
      end
    end
  end
end
