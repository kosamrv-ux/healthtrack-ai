defmodule Healthtrack.Medications do
  @moduledoc "Context for medication schedule management and adherence tracking."

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Medications.MedicationSchedule
  alias Healthtrack.Accounts.{Account, DoctorProfile}

  def list_active_schedules(patient_id) do
    from(m in MedicationSchedule,
      where: m.patient_id == ^patient_id,
      where: m.status == "active",
      order_by: [asc: m.drug_name]
    )
    |> Repo.all()
  end

  def create_schedule(patient_id, %Account{} = actor, attrs) do
    doctor = Healthtrack.Accounts.get_doctor_profile_by_account(actor.id)

    attrs_with_ids = Map.merge(attrs, %{
      "patient_id" => patient_id,
      "prescribed_by_id" => doctor && doctor.id
    })

    %MedicationSchedule{}
    |> MedicationSchedule.changeset(attrs_with_ids)
    |> Repo.insert()
    |> tap(fn
      {:ok, s} ->
        Logger.info("medication.created",
          schedule_id: s.id,
          patient_id: patient_id,
          drug: s.drug_name,
          actor_id: actor.id
        )
      _ -> :ok
    end)
  end

  def update_schedule(id, attrs) do
    case Repo.get(MedicationSchedule, id) do
      nil -> {:error, :not_found}
      schedule ->
        schedule
        |> MedicationSchedule.changeset(attrs)
        |> Repo.update()
    end
  end

  def discontinue_schedule(id, reason) do
    case Repo.get(MedicationSchedule, id) do
      nil -> {:error, :not_found}
      schedule ->
        schedule
        |> MedicationSchedule.discontinue_changeset(reason || "Discontinued by clinician")
        |> Repo.update()
    end
  end

  @doc """
  Returns a list of medication schedules with upcoming doses in the next N hours.
  Used by the reminder Oban worker.
  """
  def schedules_with_upcoming_doses(within_hours \\ 1) do
    now = DateTime.utc_now()
    cutoff = DateTime.add(now, within_hours * 3600, :second)

    from(m in MedicationSchedule,
      where: m.status == "active",
      where: m.reminder_enabled == true,
      where: is_nil(m.end_date) or m.end_date >= ^Date.utc_today()
    )
    |> Repo.all()
  end
end
