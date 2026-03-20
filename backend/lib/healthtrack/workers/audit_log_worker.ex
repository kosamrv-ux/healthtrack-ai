defmodule Healthtrack.Workers.AuditLogWorker do
  @moduledoc """
  Oban worker that persists audit log entries asynchronously.

  Using a background worker decouples the audit write from the request
  lifecycle, avoiding latency impact on clinical hot paths. The trade-off
  is that audit entries are written slightly after the event they describe.

  For auth events (login, session revocation) where we want the audit record
  before responding to the client, use Healthtrack.Audit.log/1 directly.

  Max attempts: 10 with exponential backoff to handle transient DB failures
  without losing audit records. Jobs that exhaust attempts are caught by
  DeadLetterDrainWorker which pages on-call.
  """

  use Oban.Worker,
    queue: :default,
    max_attempts: 10

  alias Healthtrack.Audit.AuditLog
  alias Healthtrack.Repo
  require Logger

  @impl Oban.Worker
  def perform(%Oban.Job{args: attrs}) do
    string_keyed = for {k, v} <- attrs, into: %{}, do: {String.to_existing_atom(k), v}

    case AuditLog.changeset(%AuditLog{}, string_keyed) |> Repo.insert() do
      {:ok, _} ->
        :ok

      {:error, changeset} ->
        Logger.error("audit_log_worker.insert_failed",
          errors: inspect(changeset.errors),
          event_type: attrs["event_type"]
        )
        {:error, "validation failed"}
    end
  end
end
