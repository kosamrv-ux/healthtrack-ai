defmodule HealthtrackWeb.Plugs.TenantScope do
  @moduledoc """
  Plug that resolves and assigns the current organization (tenant) from the
  authenticated user's `org_id`.

  Must run after `AuthPipeline` so `conn.assigns.current_user` is available.

  On success, assigns:
    - `conn.assigns.current_org` — the `%Organization{}` struct
    - `conn.assigns.org_id`      — the org UUID (convenience shortcut)

  Returns 403 if the user has no org, or 503 if the org is deactivated/over trial.
  """

  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]

  alias Healthtrack.Organizations

  def init(opts), do: opts

  def call(conn, _opts) do
    user = conn.assigns[:current_user]

    cond do
      is_nil(user) ->
        conn
        |> put_status(:forbidden)
        |> json(%{error: "authentication required"})
        |> halt()

      is_nil(user.org_id) ->
        conn
        |> put_status(:forbidden)
        |> json(%{error: "user is not associated with an organization"})
        |> halt()

      true ->
        resolve_org(conn, user.org_id)
    end
  end

  defp resolve_org(conn, org_id) do
    org = Organizations.get_organization!(org_id)

    cond do
      not org.active ->
        conn
        |> put_status(:service_unavailable)
        |> json(%{error: "organization account is deactivated"})
        |> halt()

      Organizations.trial_expired?(org) ->
        conn
        |> put_status(:payment_required)
        |> json(%{error: "trial period has ended — please upgrade your plan"})
        |> halt()

      true ->
        conn
        |> assign(:current_org, org)
        |> assign(:org_id, org.id)
    end
  rescue
    Ecto.NoResultsError ->
      conn
      |> put_status(:not_found)
      |> json(%{error: "organization not found"})
      |> halt()
  end
end
