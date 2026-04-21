defmodule HealthtrackWeb.SSOController do
  use HealthtrackWeb, :controller

  alias Healthtrack.SSO
  alias Healthtrack.Auth.TokenService

  action_fallback HealthtrackWeb.FallbackController

  # GET /api/v1/auth/sso/init?domain=acme.com
  def init(conn, %{"domain" => domain}) do
    with {:ok, sso_info} <- SSO.initiate(domain) do
      json(conn, %{
        data: %{
          provider: sso_info.provider,
          redirect_url: sso_info.redirect_url
        }
      })
    end
  end

  def init(conn, _params) do
    conn
    |> put_status(:bad_request)
    |> json(%{error: "domain parameter is required"})
  end

  # GET /api/v1/auth/sso/callback/:provider
  def callback(conn, %{"provider" => provider} = params) do
    with {:ok, user} <- SSO.handle_callback(provider, params),
         {:ok, tokens} <- TokenService.issue_pair(user) do
      json(conn, %{
        data: %{
          access_token: tokens.access_token,
          refresh_token: tokens.refresh_token,
          expires_in: tokens.expires_in,
          token_type: "Bearer"
        }
      })
    end
  end
end
