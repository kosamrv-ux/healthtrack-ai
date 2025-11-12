defmodule Healthtrack.Accounts.Account do
  @moduledoc """
  Ecto schema for authenticated users (doctors, nurses, patients, admins).
  Passwords are hashed with bcrypt via bcrypt_elixir.
  MFA secret is stored encrypted via cloak_ecto.
  """

  use Ecto.Schema
  import Ecto.Changeset

  @type t :: %__MODULE__{}

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @valid_roles ~w(admin doctor nurse patient)
  @max_failed_attempts 5
  @lockout_duration_minutes 30

  schema "accounts" do
    field :email, :string
    field :password_hash, :string
    field :password, :string, virtual: true
    field :role, :string
    field :mfa_secret, :binary  # encrypted
    field :mfa_enabled, :boolean, default: false
    field :last_login_at, :utc_datetime_usec
    field :failed_login_attempts, :integer, default: 0
    field :locked_until, :utc_datetime_usec

    has_one :doctor_profile, Healthtrack.Accounts.DoctorProfile

    timestamps(type: :utc_datetime_usec)
  end

  @doc "Changeset for creating a new account."
  def create_changeset(account, attrs) do
    account
    |> cast(attrs, [:email, :password, :role])
    |> validate_required([:email, :password, :role])
    |> validate_format(:email, ~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/, message: "must be a valid email address")
    |> validate_length(:email, max: 255)
    |> validate_length(:password, min: 12, message: "must be at least 12 characters")
    |> validate_password_strength()
    |> validate_inclusion(:role, @valid_roles, message: "must be one of: #{Enum.join(@valid_roles, ", ")}")
    |> unique_constraint(:email, message: "an account with this email already exists")
    |> put_password_hash()
  end

  @doc "Changeset for updating account metadata (not password or role)."
  def update_changeset(account, attrs) do
    account
    |> cast(attrs, [:mfa_enabled, :last_login_at])
    |> validate_required([])
  end

  @doc "Record a failed login attempt, locking the account if threshold is reached."
  def record_failed_login_changeset(account) do
    new_attempts = account.failed_login_attempts + 1

    locked_until =
      if new_attempts >= @max_failed_attempts do
        DateTime.add(DateTime.utc_now(), @lockout_duration_minutes * 60, :second)
      end

    account
    |> change(failed_login_attempts: new_attempts, locked_until: locked_until)
  end

  @doc "Reset failed login counter on successful login."
  def record_successful_login_changeset(account) do
    account
    |> change(
      failed_login_attempts: 0,
      locked_until: nil,
      last_login_at: DateTime.utc_now()
    )
  end

  @doc "Returns true if the account is currently locked out."
  def locked?(%__MODULE__{locked_until: nil}), do: false

  def locked?(%__MODULE__{locked_until: locked_until}) do
    DateTime.compare(locked_until, DateTime.utc_now()) == :gt
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp put_password_hash(%Ecto.Changeset{valid?: true, changes: %{password: password}} = changeset) do
    put_change(changeset, :password_hash, Bcrypt.hash_pwd_salt(password))
  end

  defp put_password_hash(changeset), do: changeset

  defp validate_password_strength(changeset) do
    case get_change(changeset, :password) do
      nil ->
        changeset

      password ->
        changeset
        |> validate_format(:password, ~r/[A-Z]/, message: "must contain at least one uppercase letter")
        |> validate_format(:password, ~r/[0-9]/, message: "must contain at least one digit")
        |> validate_format(:password, ~r/[^A-Za-z0-9]/, message: "must contain at least one special character")
        |> then(fn cs ->
          if String.contains?(String.downcase(password), ["password", "healthtrack", "123456"]) do
            add_error(cs, :password, "is too common or predictable")
          else
            cs
          end
        end)
    end
  end
end
