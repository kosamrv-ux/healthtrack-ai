defmodule Healthtrack.Audit do
  @moduledoc """
  Public API for audit logging.

  All PHI access and sensitive write operations MUST call `log/1` or `log_async/1`.
  Use `log_async/1` (Oban) for non-critical paths to avoid adding latency.
  Use `log/1` for auth events where we want the log written before responding.

  ## Usage

      # Synchronous (auth events)
      Healthtrack.Audit.log(%{
        event_type: "auth.login.failed",
        actor_id: nil,
        ip_address: "1.2.3.4",
        metadata: %{username_hash: hash, reason: "invalid_password"},
        outcome: "failure"
      })

      # Async via Oban (PHI access)
      Healthtrack.Audit.log_async(%{
        event_type: "patient.record.read",
        actor_id: account.id,
        actor_role: account.role,
        patient_id: patient.id,
        resource_type: "Patient",
        resource_id: patient.id,
        ip_address: ip
      })
  """

  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Audit.AuditLog

  @doc """
  Write an audit log entry synchronously.
  Returns {:ok, audit_log} or {:error, changeset}.
  Never raises — on error, logs and returns error tuple.
  """
  @spec log(map()) :: {:ok, AuditLog.t()} | {:error, Ecto.Changeset.t()}
  def log(attrs) do
    attrs
    |> Map.put_new(:outcome, "success")
    |> then(&AuditLog.changeset(%AuditLog{}, &1))
    |> Repo.insert()
    |> tap(fn
      {:ok, _} -> :ok
      {:error, cs} ->
        Logger.error("audit.log_failed", errors: inspect(cs.errors), event: attrs[:event_type])
    end)
  end

  @doc """
  Enqueue an audit log write via Oban (non-blocking).
  Safe to call inside a transaction — the job is inserted into the same txn
  and only dispatched after commit.
  """
  @spec log_async(map()) :: {:ok, Oban.Job.t()} | {:error, term()}
  def log_async(attrs) do
    attrs
    |> Map.put_new(:outcome, "success")
    |> sanitize_metadata()
    |> Healthtrack.Workers.AuditLogWorker.new()
    |> Oban.insert()
  end

  @doc """
  Build a standardised audit log entry from a Plug.Conn for auth events.
  Extracts IP address and User-Agent automatically.
  """
  @spec from_conn(Plug.Conn.t(), map()) :: map()
  def from_conn(conn, attrs) do
    ip = conn.remote_ip |> Tuple.to_list() |> Enum.join(".")
    ua = conn |> Plug.Conn.get_req_header("user-agent") |> List.first("unknown")

    Map.merge(%{ip_address: ip, user_agent: String.slice(ua, 0, 255)}, attrs)
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  # Ensure metadata doesn't contain PHI before serialising
  defp sanitize_metadata(%{metadata: meta} = attrs) when is_map(meta) do
    # Remove any accidental PHI keys
    phi_keys = ~w[name date_of_birth ssn mrn address phone email]
    sanitized = Map.drop(meta, phi_keys)
    %{attrs | metadata: sanitized}
  end

  defp sanitize_metadata(attrs), do: attrs
end
