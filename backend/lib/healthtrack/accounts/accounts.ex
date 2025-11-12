defmodule Healthtrack.Accounts do
  @moduledoc """
  Context for account management and authentication.
  Owns: Account, DoctorProfile, token issuance and verification.
  """

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Accounts.{Account, DoctorProfile}
  alias Healthtrack.Cache
  alias Healthtrack.Guardian

  # ---------------------------------------------------------------------------
  # Account lookup
  # ---------------------------------------------------------------------------

  @doc "Get an account by ID. Returns nil if not found."
  def get_account(id), do: Repo.get(Account, id)

  @doc "Get an account by email. Returns nil if not found."
  def get_account_by_email(email) when is_binary(email) do
    Repo.get_by(Account, email: String.downcase(email))
  end

  @doc "Get an account with doctor profile preloaded."
  def get_account_with_profile(id) do
    Repo.get(Account, id) |> Repo.preload(:doctor_profile)
  end

  # ---------------------------------------------------------------------------
  # Authentication
  # ---------------------------------------------------------------------------

  @doc """
  Authenticate a user by email and password.

  Returns {:ok, account, access_token, refresh_token} on success.
  Returns {:error, reason} on failure. Reasons:
    - :not_found — no account with that email
    - :invalid_password — email found but password wrong
    - :account_locked — too many failed attempts
  """
  def authenticate(email, password) when is_binary(email) and is_binary(password) do
    account = get_account_by_email(email)

    cond do
      is_nil(account) ->
        # Constant-time comparison to prevent timing attacks even on non-existent accounts
        Bcrypt.no_user_verify()
        {:error, :not_found}

      Account.locked?(account) ->
        Logger.warning("Login attempt on locked account", account_id: account.id)
        {:error, :account_locked}

      Bcrypt.verify_pass(password, account.password_hash) ->
        {:ok, updated} =
          account
          |> Account.record_successful_login_changeset()
          |> Repo.update()

        log_audit(account, "account.login.success")
        {:ok, updated}

      true ->
        account
        |> Account.record_failed_login_changeset()
        |> Repo.update()

        log_audit(account, "account.login.failed")
        {:error, :invalid_password}
    end
  end

  @doc """
  Create a new account.
  """
  def create_account(attrs) do
    %Account{}
    |> Account.create_changeset(attrs)
    |> Repo.insert()
  end

  # ---------------------------------------------------------------------------
  # Doctor profiles
  # ---------------------------------------------------------------------------

  @doc "Create a doctor profile for an existing account."
  def create_doctor_profile(attrs) do
    %DoctorProfile{}
    |> DoctorProfile.changeset(attrs)
    |> Repo.insert()
  end

  @doc "Get a doctor profile by account ID."
  def get_doctor_profile_by_account(account_id) do
    Repo.get_by(DoctorProfile, account_id: account_id)
  end

  @doc "List all on-call doctors."
  def list_on_call_doctors do
    from(dp in DoctorProfile,
      where: dp.on_call == true,
      preload: [:account]
    )
    |> Repo.all()
  end

  # ---------------------------------------------------------------------------
  # Token management
  # ---------------------------------------------------------------------------

  @doc "Issue a Guardian access token for the given account."
  def generate_access_token(account) do
    Guardian.encode_and_sign(account, %{role: account.role})
  end

  @doc "Verify and decode an access token. Returns {:ok, account} or {:error, reason}."
  def verify_access_token(token) do
    case Guardian.decode_and_verify(token) do
      {:ok, claims} ->
        case get_account(claims["sub"]) do
          nil -> {:error, :account_not_found}
          account -> {:ok, account}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc "Generate and store a refresh token in Redis."
  def generate_refresh_token(account) do
    raw_token = :crypto.strong_rand_bytes(64) |> Base.url_encode64()
    token_hash = :crypto.hash(:sha256, raw_token) |> Base.encode64()

    payload = Jason.encode!(%{
      actor_id: account.id,
      role: account.role,
      issued_at: DateTime.utc_now() |> DateTime.to_iso8601()
    })

    ttl = 7 * 24 * 60 * 60  # 7 days

    case Cache.set(Cache.session_key(token_hash), payload, ttl) do
      {:ok, _} -> {:ok, raw_token}
      {:error, _} -> {:error, :cache_unavailable}
    end
  end

  @doc "Validate a refresh token. Returns {:ok, account} or {:error, reason}."
  def validate_refresh_token(raw_token) do
    token_hash = :crypto.hash(:sha256, raw_token) |> Base.encode64()

    case Cache.get_json(Cache.session_key(token_hash)) do
      {:ok, nil} ->
        {:error, :token_not_found}

      {:ok, %{"actor_id" => actor_id}} ->
        case get_account(actor_id) do
          nil -> {:error, :account_not_found}
          account -> {:ok, account, token_hash}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  @doc "Revoke a refresh token (logout)."
  def revoke_refresh_token(token_hash) do
    Cache.delete(Cache.session_key(token_hash))
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp log_audit(account, event_type) do
    Logger.info(event_type, account_id: account.id, role: account.role)
  end
end
