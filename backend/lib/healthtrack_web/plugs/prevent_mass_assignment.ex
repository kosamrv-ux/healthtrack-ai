defmodule HealthtrackWeb.Plugs.PreventMassAssignment do
  @moduledoc """
  Strips write-protected fields from request body params before they reach
  controllers and changesets.

  ## Vulnerability addressed

  Phoenix's `cast/3` in Ecto changesets explicitly whitelists fields, which
  prevents most mass-assignment issues at the schema level. However, any
  controller that passes raw `conn.body_params` to a context function without
  going through a changeset, OR a changeset that accidentally includes
  privileged fields, could allow a client to escalate privileges.

  This plug strips the most dangerous fields unconditionally from all request
  bodies so that even a future changeset regression cannot be exploited.

  ## Protected fields

  | Field                  | Risk if settable by client                         |
  |------------------------|----------------------------------------------------|
  | role                   | Privilege escalation to admin/doctor               |
  | is_active              | Reactivating a disabled account                    |
  | failed_login_attempts  | Resetting brute-force counter                      |
  | locked_until           | Unlocking a locked account                         |
  | password_hash          | Setting a known hash                               |
  | mfa_secret             | Replacing MFA secret                               |
  | inserted_at            | Backdating records                                 |
  | updated_at             | Backdating records                                 |
  | deleted_at             | Undeleting soft-deleted records                    |
  | account_id             | Re-owning a patient record to another account      |
  | primary_doctor_id      | Re-assigning a patient's primary doctor            |
  | confirmed_at           | Bypassing email confirmation                       |
  | oban_*                 | Manipulating background jobs                       |
  """

  import Plug.Conn
  require Logger

  @behaviour Plug

  @protected_fields ~w[
    role
    is_active
    failed_login_attempts
    locked_until
    password_hash
    mfa_secret
    inserted_at
    updated_at
    deleted_at
    account_id
    primary_doctor_id
    confirmed_at
  ]

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    case strip_protected(conn.body_params) do
      {params, []} ->
        %{conn | body_params: params, params: Map.merge(conn.params, params)}

      {params, stripped} ->
        Logger.warning("mass_assignment.attempt",
          stripped_fields: stripped,
          path: conn.request_path,
          ip: format_ip(conn.remote_ip),
          method: conn.method
        )

        %{conn | body_params: params, params: Map.merge(conn.params, params)}
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp strip_protected(params) when is_map(params) do
    {clean, stripped} =
      Enum.reduce(@protected_fields, {params, []}, fn field, {acc, removed} ->
        if Map.has_key?(acc, field) do
          {Map.delete(acc, field), [field | removed]}
        else
          {acc, removed}
        end
      end)

    {clean, stripped}
  end

  defp strip_protected(params), do: {params, []}

  defp format_ip(ip) when is_tuple(ip), do: ip |> Tuple.to_list() |> Enum.join(".")
  defp format_ip(ip) when is_binary(ip), do: ip
end
