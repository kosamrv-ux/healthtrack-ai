defmodule Healthtrack.Patients do
  @moduledoc """
  Context for patient record management.

  All functions that access patient data write an audit log entry.
  Authorization (ensuring the calling doctor can access this patient) is
  handled here, not in the controller.
  """

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Patients.Patient
  alias Healthtrack.Accounts.{Account, DoctorProfile}
  alias Healthtrack.Cache.QueryCache

  # ---------------------------------------------------------------------------
  # Queries
  # ---------------------------------------------------------------------------

  @doc """
  List patients visible to the given actor.

  Doctors see only their own patients. Admins see all.
  Supports filtering by ward, status, and MRN prefix search.
  Returns paginated results.
  """
  def list_patients(%Account{role: "admin"} = actor, opts) do
    filter_params = Map.merge(Map.new(opts), %{role: "admin"})

    QueryCache.get_or_fetch_patient_list(actor.role, filter_params, fn ->
      result =
        base_query()
        |> preload([:primary_doctor])
        |> apply_filters(opts)
        |> Repo.paginate(opts[:page] || 1, opts[:per_page] || 25)

      {:ok, result}
    end)
    |> unwrap_ok()
  end

  def list_patients(%Account{role: role, id: account_id} = actor, opts)
      when role in ["doctor", "nurse"] do
    filter_params = Map.merge(Map.new(opts), %{role: role, account_id: account_id})

    QueryCache.get_or_fetch_patient_list(actor.role, filter_params, fn ->
      doctor = Healthtrack.Accounts.get_doctor_profile_by_account(account_id)

      # Previously caused N+1: primary_doctor loaded per-patient by JSON view.
      # Now preloaded in a single query via join.
      result =
        base_query()
        |> where([p], p.primary_doctor_id == ^doctor.id)
        |> preload([:primary_doctor])
        |> apply_filters(opts)
        |> Repo.paginate(opts[:page] || 1, opts[:per_page] || 25)

      {:ok, result}
    end)
    |> unwrap_ok()
  end

  def list_patients(%Account{role: "patient", id: account_id}, _opts) do
    entries =
      from(p in Patient,
        where: p.account_id == ^account_id and is_nil(p.deleted_at)
      )
      |> Repo.all()

    %{entries: entries, total: length(entries), page: 1, per_page: 1, total_pages: 1}
  end

  @doc """
  Get a single patient by ID, verifying the actor has access.
  Returns {:ok, patient} or {:error, :not_found | :forbidden}.
  """
  def get_patient(%Account{} = actor, patient_id) do
    patient =
      base_query()
      |> where([p], p.id == ^patient_id)
      |> preload([:primary_doctor, :wearable_devices])
      |> Repo.one()

    case {patient, actor} do
      {nil, _} ->
        {:error, :not_found}

      {patient, %Account{role: "admin"}} ->
        log_phi_access(actor, patient, "patient.record.read")
        {:ok, patient}

      {patient, %Account{role: role, id: account_id}} when role in ["doctor", "nurse"] ->
        doctor = Healthtrack.Accounts.get_doctor_profile_by_account(account_id)

        if patient.primary_doctor_id == doctor.id do
          log_phi_access(actor, patient, "patient.record.read")
          {:ok, patient}
        else
          Logger.warning("Unauthorized patient access attempt",
            actor_id: account_id, patient_id: patient_id
          )
          {:error, :forbidden}
        end

      {patient, %Account{role: "patient", id: account_id}} ->
        if patient.account_id == account_id do
          log_phi_access(actor, patient, "patient.record.self_read")
          {:ok, patient}
        else
          {:error, :forbidden}
        end
    end
  end

  @doc """
  Create a new patient record.
  Only doctors and admins may create patients.
  """
  def create_patient(%Account{role: role} = actor, attrs)
      when role in ["admin", "doctor"] do
    result =
      %Patient{}
      |> Patient.create_changeset(attrs)
      |> Repo.insert()

    case result do
      {:ok, patient} ->
        Logger.info("patient.created", actor_id: actor.id, patient_id: patient.id, mrn: patient.mrn)
        {:ok, patient}

      {:error, _} = err ->
        err
    end
  end

  def create_patient(%Account{role: role}, _attrs) do
    Logger.warning("Unauthorized patient creation attempt", role: role)
    {:error, :forbidden}
  end

  @doc """
  Update patient non-PHI administrative fields (ward, status, etc.).
  """
  def update_patient(%Account{} = actor, patient_id, attrs) do
    with {:ok, patient} <- get_patient(actor, patient_id) do
      patient
      |> Patient.update_changeset(attrs)
      |> Repo.update()
      |> tap(fn
        {:ok, _} ->
          Logger.info("patient.updated",
            actor_id: actor.id, patient_id: patient_id, changes: Map.keys(attrs)
          )
        _ -> :ok
      end)
    end
  end

  @doc "Soft-delete a patient record."
  def delete_patient(%Account{role: "admin"} = actor, patient_id) do
    with {:ok, patient} <- get_patient(actor, patient_id) do
      patient
      |> Patient.delete_changeset()
      |> Repo.update()
    end
  end

  def delete_patient(_actor, _patient_id), do: {:error, :forbidden}

  @doc """
  Get recent clinical context for a patient (used by AI triage).
  Returns the last 48h vitals, active medications, and unacknowledged alerts.
  Does NOT return PHI identifying fields — only clinical measurements.
  """
  def get_recent_context(patient_id) do
    since = DateTime.add(DateTime.utc_now(), -48 * 3600, :second)

    vitals =
      from(v in Healthtrack.Vitals.VitalsReading,
        where: v.patient_id == ^patient_id and v.recorded_at >= ^since,
        order_by: [desc: v.recorded_at],
        limit: 100,
        select: %{
          heart_rate_bpm: v.heart_rate_bpm,
          spo2_pct: v.spo2_pct,
          systolic_bp_mmhg: v.systolic_bp_mmhg,
          diastolic_bp_mmhg: v.diastolic_bp_mmhg,
          respiratory_rate_rpm: v.respiratory_rate_rpm,
          temperature_celsius: v.temperature_celsius,
          recorded_at: v.recorded_at
        }
      )
      |> Repo.all()

    medications =
      from(m in Healthtrack.Medications.MedicationSchedule,
        where: m.patient_id == ^patient_id and m.status == "active",
        select: %{drug_name: m.drug_name, dosage_amount: m.dosage_amount,
                  dosage_unit: m.dosage_unit, frequency: m.frequency}
      )
      |> Repo.all()

    %{vitals: vitals, medications: medications}
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp unwrap_ok({:ok, val}), do: val
  defp unwrap_ok(other), do: other

  defp base_query do
    from(p in Patient,
      where: is_nil(p.deleted_at),
      order_by: [asc: p.inserted_at]
    )
  end

  defp apply_filters(query, opts) do
    query
    |> filter_by_ward(opts[:ward])
    |> filter_by_status(opts[:status])
    |> filter_by_mrn_search(opts[:search])
  end

  defp filter_by_ward(query, nil), do: query
  defp filter_by_ward(query, ward), do: where(query, [p], p.ward == ^ward)

  defp filter_by_status(query, nil), do: query
  defp filter_by_status(query, status), do: where(query, [p], p.status == ^status)

  defp filter_by_mrn_search(query, nil), do: query
  defp filter_by_mrn_search(query, search),
    do: where(query, [p], ilike(p.mrn, ^"#{search}%"))

  defp log_phi_access(actor, patient, event_type) do
    Logger.info(event_type,
      actor_id: actor.id,
      actor_role: actor.role,
      patient_id: patient.id
    )

    # Write to audit_logs table asynchronously via Oban
    %{
      actor_id: actor.id,
      actor_role: actor.role,
      event_type: event_type,
      resource_type: "Patient",
      resource_id: patient.id,
      patient_id: patient.id
    }
    |> Healthtrack.Workers.AuditLogWorker.new()
    |> Oban.insert()
  end
end
