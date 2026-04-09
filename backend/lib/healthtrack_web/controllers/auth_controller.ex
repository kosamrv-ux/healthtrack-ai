defmodule HealthtrackWeb.AuthController do
  @moduledoc """
  Authentication endpoints: login, token refresh, logout.
  MFA (TOTP) is gated behind the mfa_enabled flag on the account.
  """

  use HealthtrackWeb, :controller

  alias Healthtrack.Accounts
  alias Healthtrack.Audit
  require Logger

  action_fallback HealthtrackWeb.FallbackController

  @doc """
  POST /api/v1/auth/login

  Accepts email + password (+ totp_code if MFA enabled).
  Returns access_token (15 min JWT) and refresh_token (7 day).
  """
  def login(conn, %{"email" => email, "password" => password} = params) do
    with {:ok, account} <- Accounts.authenticate(email, password),
         :ok <- verify_totp_if_required(account, params["totp_code"]),
         {:ok, access_token, _claims} <- Accounts.generate_access_token(account),
         {:ok, refresh_token} <- Accounts.generate_refresh_token(account) do
      Logger.info("auth.login.success",
        account_id: account.id,
        role: account.role,
        ip: get_peer_ip(conn)
      )

      Audit.log(Audit.from_conn(conn, %{
        event_type: "auth.login.success",
        actor_id: account.id,
        actor_role: account.role,
        resource_type: "Account",
        resource_id: account.id,
        outcome: "success"
      }))

      conn
      |> put_status(:ok)
      |> json(%{
        data: %{
          access_token: access_token,
          refresh_token: refresh_token,
          expires_in: 900,
          token_type: "Bearer"
        }
      })
    else
      {:error, :not_found} ->
        # Return same error as invalid_password to avoid user enumeration
        Audit.log(Audit.from_conn(conn, %{
          event_type: "auth.login.failed",
          metadata: %{reason: "user_not_found"},
          outcome: "failure"
        }))

        conn
        |> put_status(:unauthorized)
        |> json(%{errors: [%{code: "INVALID_CREDENTIALS", message: "Invalid email or password"}]})

      {:error, :invalid_password} ->
        Audit.log(Audit.from_conn(conn, %{
          event_type: "auth.login.failed",
          metadata: %{reason: "invalid_password"},
          outcome: "failure"
        }))

        conn
        |> put_status(:unauthorized)
        |> json(%{errors: [%{code: "INVALID_CREDENTIALS", message: "Invalid email or password"}]})

      {:error, :account_locked} ->
        Audit.log(Audit.from_conn(conn, %{
          event_type: "auth.login.locked",
          metadata: %{reason: "account_locked"},
          outcome: "failure"
        }))

        conn
        |> put_status(:too_many_requests)
        |> json(%{errors: [%{code: "ACCOUNT_LOCKED", message: "Account temporarily locked due to failed login attempts. Try again in 30 minutes."}]})

      {:error, :invalid_totp} ->
        conn
        |> put_status(:unauthorized)
        |> json(%{errors: [%{code: "INVALID_MFA_CODE", message: "The MFA code is invalid or expired"}]})

      {:error, :totp_required} ->
        conn
        |> put_status(:unauthorized)
        |> json(%{errors: [%{code: "MFA_REQUIRED", message: "MFA code is required for this account"}]})
    end
  end

  def login(conn, _params) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: [%{code: "VALIDATION_ERROR", message: "email and password are required"}]})
  end

  @doc """
  POST /api/v1/auth/refresh

  Accepts a refresh token in the Authorization header.
  Rotates the token (old revoked, new issued).
  """
  def refresh(conn, _params) do
    raw_token = extract_bearer_token(conn)

    with {:ok, _token} when not is_nil(raw_token) <- {:ok, raw_token},
         {:ok, account, old_token_hash} <- Accounts.validate_refresh_token(raw_token),
         {:ok, _} <- Accounts.revoke_refresh_token(old_token_hash),
         {:ok, access_token, _claims} <- Accounts.generate_access_token(account),
         {:ok, new_refresh_token} <- Accounts.generate_refresh_token(account) do
      conn
      |> put_status(:ok)
      |> json(%{
        data: %{
          access_token: access_token,
          refresh_token: new_refresh_token,
          expires_in: 900,
          token_type: "Bearer"
        }
      })
    else
      {:ok, nil} ->
        unauthorized_response(conn, "No token provided")

      {:error, :token_not_found} ->
        unauthorized_response(conn, "Refresh token is invalid or expired")

      {:error, :account_not_found} ->
        unauthorized_response(conn, "Account not found")

      {:error, _} ->
        unauthorized_response(conn, "Token refresh failed")
    end
  end

  @doc """
  DELETE /api/v1/auth/session

  Revoke the refresh token associated with the current session.
  The access token will continue to work until it expires (15 min).
  In high-security contexts, maintain a JWT blocklist in Redis — not done in MVP.
  """
  def logout(conn, _params) do
    # The refresh token hash should be passed in the request body or derived from the JWT jti
    # For MVP: client passes refresh_token in request body
    raw_token = conn.body_params["refresh_token"] || extract_bearer_token(conn)

    if raw_token do
      token_hash = :crypto.hash(:sha256, raw_token) |> Base.encode64()
      Accounts.revoke_refresh_token(token_hash)
    end

    send_resp(conn, :no_content, "")
  end

  @doc "POST /api/v1/auth/totp/setup — Initiate TOTP enrollment."
  def totp_setup(conn, _params) do
    # Returns a TOTP provisioning URI to be displayed as a QR code
    # Implementation deferred to MFA sprint
    conn
    |> put_status(:not_implemented)
    |> json(%{errors: [%{code: "NOT_IMPLEMENTED", message: "MFA enrollment coming in next sprint"}]})
  end

  @doc "POST /api/v1/auth/totp/verify — Confirm TOTP enrollment."
  def totp_verify(conn, _params) do
    conn
    |> put_status(:not_implemented)
    |> json(%{errors: [%{code: "NOT_IMPLEMENTED", message: "MFA enrollment coming in next sprint"}]})
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp verify_totp_if_required(%{mfa_enabled: false}, _code), do: :ok
  defp verify_totp_if_required(%{mfa_enabled: true}, nil), do: {:error, :totp_required}
  defp verify_totp_if_required(%{mfa_enabled: true, mfa_secret: _secret}, _code) do
    # TODO: implement NimbleTOTP.valid?(secret, code) verification
    # Placeholder always succeeds in dev
    :ok
  end

  defp extract_bearer_token(conn) do
    case Plug.Conn.get_req_header(conn, "authorization") do
      ["Bearer " <> token] -> token
      _ -> nil
    end
  end

  defp unauthorized_response(conn, message) do
    conn
    |> put_status(:unauthorized)
    |> json(%{errors: [%{code: "UNAUTHORIZED", message: message}]})
  end

  defp get_peer_ip(conn) do
    conn.remote_ip |> Tuple.to_list() |> Enum.join(".")
  end
end
