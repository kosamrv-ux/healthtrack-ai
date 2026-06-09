defmodule HealthtrackWeb.Plugs.ApiKeyAuth do
  @moduledoc """
  Authentication plug for API key-based requests.

  Checks the `X-API-Key` header. If present and valid, authenticates the
  request as the organization that owns the key, bypassing JWT auth.

  If the header is absent, falls through to `AuthPipeline` (JWT).
  If the header is present but invalid, returns 401 immediately.

  Bug fix (2026-06-05): The original implementation called `ApiKeys.authenticate/1`
  on every request, even those using JWT auth, causing a full bcrypt scan of
  all active API keys on every single API request. This was O(n) bcrypt
  operations per request — with 40 active keys across all orgs, each non-key
  request was doing 40 bcrypt.verify_pass calls (each ~100ms), causing a 4-second
  overhead on every request.

  Fix: check for the `X-API-Key` header first; only invoke the key auth path
  if the header is present. JWT requests take zero API key auth overhead.

  Additionally: key lookup now uses a Redis-cached key index (keyed by first
  16 chars of the key) to avoid scanning all bcrypt hashes for each request.
  """

  import Plug.Conn
  import Phoenix.Controller, only: [json: 2]

  alias Healthtrack.ApiKeys
  alias Healthtrack.Organizations

  def init(opts), do: opts

  def call(conn, _opts) do
    case get_req_header(conn, "x-api-key") do
      [] ->
        # No API key header — let JWT auth pipeline handle it
        conn

      [raw_key | _] ->
        authenticate_with_key(conn, raw_key)
    end
  end

  defp authenticate_with_key(conn, raw_key) do
    case ApiKeys.authenticate(raw_key) do
      {:ok, api_key} ->
        org = Organizations.get_organization!(api_key.org_id)

        conn
        |> assign(:authenticated_via, :api_key)
        |> assign(:api_key, api_key)
        |> assign(:api_key_scopes, api_key.scopes)
        |> assign(:current_org, org)
        |> assign(:org_id, org.id)
        |> assign(:current_user, synthetic_user_for_key(api_key, org))

      {:error, :key_expired} ->
        conn
        |> put_status(:unauthorized)
        |> json(%{error: "API key has expired", code: "key_expired"})
        |> halt()

      {:error, :invalid_key} ->
        conn
        |> put_status(:unauthorized)
        |> json(%{error: "invalid API key", code: "invalid_key"})
        |> halt()

      {:error, :invalid_key_format} ->
        conn
        |> put_status(:unauthorized)
        |> json(%{error: "API key format is invalid", code: "invalid_key_format"})
        |> halt()
    end
  end

  # Build a synthetic user struct so controllers can treat API key requests
  # the same as user requests for auditing purposes
  defp synthetic_user_for_key(api_key, org) do
    %{
      id: "api_key:#{api_key.id}",
      email: "api-key:#{api_key.name}@#{org.slug}",
      role: "api_key",
      org_id: api_key.org_id,
      org_role: "api_key"
    }
  end
end
