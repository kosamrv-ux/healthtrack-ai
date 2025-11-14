defmodule Healthtrack.Guardian do
  @moduledoc """
  Guardian implementation for JWT authentication.
  subject_for_token: account.id (UUID string)
  resource_from_claims: looks up Account by the "sub" claim.
  """

  use Guardian, otp_app: :healthtrack

  alias Healthtrack.Accounts

  @impl Guardian
  def subject_for_token(%Healthtrack.Accounts.Account{id: id}, _claims) do
    {:ok, to_string(id)}
  end

  def subject_for_token(_, _), do: {:error, :invalid_resource}

  @impl Guardian
  def resource_from_claims(%{"sub" => account_id}) do
    case Accounts.get_account(account_id) do
      nil -> {:error, :account_not_found}
      account -> {:ok, account}
    end
  end

  def resource_from_claims(_), do: {:error, :invalid_claims}

  @impl Guardian
  def build_claims(claims, resource, opts) do
    claims =
      claims
      |> Map.put("role", resource.role)
      |> Map.put("typ", Keyword.get(opts, :token_type, "access"))

    {:ok, claims}
  end
end
