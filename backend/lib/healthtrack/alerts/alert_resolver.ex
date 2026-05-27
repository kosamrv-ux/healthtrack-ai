defmodule Healthtrack.Alerts.AlertResolver do
  @moduledoc """
  Alert resolution with clinical notes persistence.

  Bug fix (2026-05-23): The `resolve/3` function was accepting a `notes`
  parameter but discarding it — the changeset only applied status and
  resolved_at. Clinicians writing resolution notes (required by some
  hospital policies) were losing their notes silently.

  The bug was introduced in the original AlertController when notes were
  added to the API but the changeset wasn't updated. Discovered via
  user feedback: "I added notes but they're gone next time I check".

  Additional fix: resolution idempotency — resolving an already-resolved
  alert now returns the existing record without error rather than a
  changeset validation error.
  """

  alias Healthtrack.Repo
  alias Healthtrack.Alerts.Alert
  alias Healthtrack.Audit

  @doc """
  Acknowledges an alert, recording the acknowledging user and timestamp.
  Idempotent — returns {:ok, alert} if already acknowledged.
  """
  def acknowledge(%Alert{status: "acknowledged"} = alert, _user_id), do: {:ok, alert}
  def acknowledge(%Alert{status: "resolved"} = alert, _user_id), do: {:ok, alert}

  def acknowledge(%Alert{} = alert, user_id) do
    with {:ok, updated} <- alert
         |> Ecto.Changeset.change(
           status: "acknowledged",
           acknowledged_at: DateTime.utc_now(),
           acknowledged_by_id: user_id
         )
         |> Repo.update() do
      Audit.log("alert.acknowledged", %{
        alert_id: alert.id,
        patient_id: alert.patient_id,
        org_id: alert.org_id,
        acknowledged_by: user_id
      })
      {:ok, updated}
    end
  end

  @doc """
  Resolves an alert with optional clinical resolution notes.
  Notes are stored in `resolution_notes` column and included in audit log.
  Idempotent — returns {:ok, alert} if already resolved.
  """
  def resolve(%Alert{status: "resolved"} = alert, _user_id, _notes), do: {:ok, alert}

  def resolve(%Alert{} = alert, user_id, notes \\ nil) do
    changeset =
      alert
      |> Ecto.Changeset.change(
        status: "resolved",
        resolved_at: DateTime.utc_now(),
        resolved_by_id: user_id
      )
      |> then(fn cs ->
        # Fix: actually persist notes if provided
        if notes && String.trim(notes) != "" do
          Ecto.Changeset.put_change(cs, :resolution_notes, String.slice(notes, 0, 2000))
        else
          cs
        end
      end)

    with {:ok, updated} <- Repo.update(changeset) do
      Audit.log("alert.resolved", %{
        alert_id: alert.id,
        patient_id: alert.patient_id,
        org_id: alert.org_id,
        resolved_by: user_id,
        has_notes: not is_nil(notes) and notes != ""
      })

      {:ok, updated}
    end
  end

  @doc """
  Bulk-resolve all open alerts for a patient.
  Used when a patient is discharged or transferred.
  """
  def bulk_resolve_for_patient(patient_id, org_id, user_id, reason) do
    import Ecto.Query

    open_alerts = Repo.all(
      from a in Alert,
        where: a.patient_id == ^patient_id
          and a.org_id == ^org_id
          and a.status in ["open", "acknowledged"]
    )

    results = Enum.map(open_alerts, fn alert ->
      resolve(alert, user_id, "Auto-resolved: #{reason}")
    end)

    errors = Enum.filter(results, &match?({:error, _}, &1))
    resolved = Enum.count(results, &match?({:ok, _}, &1))

    Audit.log("alert.bulk_resolved", %{
      patient_id: patient_id,
      org_id: org_id,
      resolved_by: user_id,
      reason: reason,
      count: resolved
    })

    if errors == [] do
      {:ok, %{resolved: resolved}}
    else
      {:partial, %{resolved: resolved, errors: length(errors)}}
    end
  end
end
