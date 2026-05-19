defmodule Healthtrack.Medications.AdherenceTracker do
  @moduledoc """
  Medication adherence computation with timezone-aware scheduling.

  Bug fix (2026-05-17): The adherence rate calculation was comparing scheduled
  dose times in UTC against actual take-times in UTC, which was correct.
  However, the "expected doses for today" computation was using the server's
  UTC day boundary (midnight UTC) rather than the patient's local day boundary.

  For a patient in Hawaii (UTC-10), this meant that a dose scheduled for
  8:00 AM HST was being counted as "yesterday's" dose after 10:00 PM HST
  (= 08:00 UTC next day). This caused phantom missed-dose alerts overnight
  for every Pacific-timezone patient.

  The fix requires:
  1. Patient records now carry a `timezone` field (defaulting to "America/New_York")
  2. All "today's doses" calculations use the patient's local date
  3. Adherence percentages are computed over local-timezone day boundaries
  """

  import Ecto.Query
  alias Healthtrack.Repo
  alias Healthtrack.Medications.{Medication, AdherenceLog}

  @default_timezone "America/New_York"

  # ---------------------------------------------------------------------------
  # Public API
  # ---------------------------------------------------------------------------

  @doc """
  Computes adherence rate for a patient over the last `days` days.
  Returns percentage (0.0 – 100.0) and per-medication breakdown.
  """
  def compute_adherence(patient, days \\ 30) do
    timezone = patient.timezone || @default_timezone
    today_local = today_in_timezone(timezone)
    from_date = Date.add(today_local, -(days - 1))

    medications = Repo.all(
      from m in Medication,
        where: m.patient_id == ^patient.id and m.active == true
    )

    if medications == [] do
      {:ok, %{rate: 100.0, medications: [], days: days}}
    else
      results = Enum.map(medications, fn med ->
        compute_medication_adherence(med, from_date, today_local, timezone)
      end)

      total_expected = Enum.sum(Enum.map(results, & &1.expected))
      total_taken = Enum.sum(Enum.map(results, & &1.taken))

      rate =
        if total_expected == 0 do
          100.0
        else
          Float.round(total_taken / total_expected * 100, 1)
        end

      {:ok, %{rate: rate, medications: results, days: days, timezone: timezone}}
    end
  end

  @doc """
  Returns today's expected doses that are overdue (past scheduled time, not yet logged).
  Uses patient's local timezone to determine "today" and "overdue".
  """
  def overdue_doses_today(patient) do
    timezone = patient.timezone || @default_timezone
    today_local = today_in_timezone(timezone)
    now_local = DateTime.now!(timezone)

    medications = Repo.all(
      from m in Medication,
        where: m.patient_id == ^patient.id and m.active == true
    )

    medications
    |> Enum.flat_map(fn med ->
      expected_times_today(med, today_local)
      |> Enum.filter(fn scheduled_time ->
        # Overdue if scheduled time has passed in patient's local timezone
        DateTime.compare(scheduled_time, now_local) == :lt
      end)
      |> Enum.reject(fn scheduled_time ->
        # Not overdue if already logged within 2-hour window
        already_logged?(med.id, scheduled_time)
      end)
      |> Enum.map(fn t -> %{medication: med, scheduled_at: t} end)
    end)
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp compute_medication_adherence(med, from_date, to_date, timezone) do
    date_range = Date.range(from_date, to_date)

    expected =
      Enum.sum(Enum.map(date_range, fn date ->
        length(expected_times_on_date(med, date))
      end))

    # Count logged doses in the date range (in UTC, since logs store UTC timestamps)
    from_utc = local_date_to_utc_start(from_date, timezone)
    to_utc = local_date_to_utc_end(to_date, timezone)

    taken = Repo.aggregate(
      from a in AdherenceLog,
        where: a.medication_id == ^med.id
          and a.taken_at >= ^from_utc
          and a.taken_at <= ^to_utc
          and a.status == "taken",
      :count
    )

    %{
      medication_id: med.id,
      medication_name: med.name,
      expected: expected,
      taken: min(taken, expected),  # cap at expected (can't over-take)
      rate: if(expected == 0, do: 100.0, else: Float.round(taken / expected * 100, 1))
    }
  end

  defp expected_times_today(med, today_local) do
    expected_times_on_date(med, today_local)
  end

  defp expected_times_on_date(med, date) do
    # Schedule is stored as list of {hour, minute} in patient's timezone
    (med.schedule_times || [])
    |> Enum.map(fn %{"hour" => h, "minute" => m} ->
      {:ok, naive} = NaiveDateTime.new(date, Time.new!(h, m, 0))
      DateTime.from_naive!(naive, med.patient_timezone || @default_timezone)
    end)
  end

  defp already_logged?(medication_id, scheduled_time) do
    window_start = DateTime.add(scheduled_time, -3600, :second)
    window_end = DateTime.add(scheduled_time, 3600, :second)

    Repo.exists?(
      from a in AdherenceLog,
        where: a.medication_id == ^medication_id
          and a.taken_at >= ^window_start
          and a.taken_at <= ^window_end
    )
  end

  defp today_in_timezone(timezone) do
    DateTime.now!(timezone) |> DateTime.to_date()
  rescue
    _ -> Date.utc_today()
  end

  defp local_date_to_utc_start(date, timezone) do
    {:ok, naive} = NaiveDateTime.new(date, ~T[00:00:00])
    DateTime.from_naive!(naive, timezone) |> DateTime.shift_zone!("UTC")
  rescue
    _ -> DateTime.new!(date, ~T[00:00:00], "UTC")
  end

  defp local_date_to_utc_end(date, timezone) do
    {:ok, naive} = NaiveDateTime.new(date, ~T[23:59:59])
    DateTime.from_naive!(naive, timezone) |> DateTime.shift_zone!("UTC")
  rescue
    _ -> DateTime.new!(date, ~T[23:59:59], "UTC")
  end
end
