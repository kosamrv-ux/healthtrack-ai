defmodule Healthtrack.Workers.MedicationReminderWorker do
  @moduledoc """
  Oban worker that scans for medication schedules with upcoming doses
  and enqueues per-patient notification jobs.

  Runs every hour via a periodic Oban cron schedule.
  Does NOT send notifications directly — delegates to AlertNotificationWorker
  so all notification delivery is centralised and retryable.
  """

  use Oban.Worker,
    queue: :notifications,
    max_attempts: 3,
    unique: [period: 3_600, keys: [:worker]]

  require Logger

  alias Healthtrack.Medications
  alias Healthtrack.Workers.AlertNotificationWorker

  @impl Oban.Worker
  def perform(%Oban.Job{}) do
    schedules = Medications.schedules_with_upcoming_doses(1)

    Logger.info("medication_reminder.scan",
      schedules_found: length(schedules)
    )

    Enum.each(schedules, fn schedule ->
      args = %{
        "type" => "medication_reminder",
        "patient_id" => schedule.patient_id,
        "schedule_id" => schedule.id,
        "drug_name" => schedule.drug_name,
        "dosage" => "#{schedule.dosage_amount} #{schedule.dosage_unit}",
        "frequency" => schedule.frequency
      }

      case Oban.insert(AlertNotificationWorker.new(args)) do
        {:ok, _job} ->
          Logger.debug("medication_reminder.enqueued",
            patient_id: schedule.patient_id,
            drug: schedule.drug_name
          )

        {:error, reason} ->
          Logger.error("medication_reminder.enqueue_failed",
            patient_id: schedule.patient_id,
            reason: inspect(reason)
          )
      end
    end)

    :ok
  end
end
