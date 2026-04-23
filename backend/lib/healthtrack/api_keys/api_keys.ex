defmodule Healthtrack.ApiKeys do
  @moduledoc """
  API key management context.

  Keys are never stored in plaintext. On creation, the full key is returned
  once (to be shown to the user), then only the bcrypt hash and a short
  prefix ("htk_live_aBcD1234") are persisted.

  Keys authenticate requests via the ApiKeyAuth plug, which verifies
  the hash and checks scope and expiry.
  """

  import Ecto.Query
  alias Healthtrack.Repo
  alias Healthtrack.ApiKeys.ApiKey
  alias Healthtrack.Audit

  @key_prefix "htk_live_"
  @key_bytes 32

  # ---------------------------------------------------------------------------
  # CRUD
  # ---------------------------------------------------------------------------

  def list_api_keys(org_id) do
    Repo.all(
      from k in ApiKey,
        where: k.org_id == ^org_id,
        order_by: [desc: :inserted_at],
        select: %{k | key_hash: nil}   # never return hash in listings
    )
  end

  def get_api_key!(id, org_id) do
    Repo.get_by!(ApiKey, id: id, org_id: org_id)
  end

  def create_api_key(org_id, user_id, attrs) do
    raw_key = generate_key()
    key_hash = Bcrypt.hash_pwd_salt(raw_key)
    display_prefix = String.slice(raw_key, 0, 16) <> "..."

    params = Map.merge(attrs, %{
      org_id: org_id,
      created_by_id: user_id,
      key_prefix: display_prefix,
      key_hash: key_hash,
      scopes: attrs[:scopes] || attrs["scopes"] || []
    })

    with {:ok, api_key} <- %ApiKey{} |> ApiKey.changeset(params) |> Repo.insert() do
      Audit.log("api_key.created", %{
        api_key_id: api_key.id,
        name: api_key.name,
        org_id: org_id,
        created_by: user_id,
        scopes: api_key.scopes
      })

      # Return the raw key once — it cannot be retrieved again
      {:ok, %{api_key | key_hash: nil}, raw_key}
    end
  end

  def rotate_api_key(id, org_id, user_id) do
    api_key = get_api_key!(id, org_id)
    new_raw_key = generate_key()
    new_hash = Bcrypt.hash_pwd_salt(new_raw_key)
    display_prefix = String.slice(new_raw_key, 0, 16) <> "..."

    with {:ok, updated} <- api_key
         |> Ecto.Changeset.change(key_hash: new_hash, key_prefix: display_prefix)
         |> Repo.update() do
      Audit.log("api_key.rotated", %{api_key_id: id, org_id: org_id, rotated_by: user_id})
      {:ok, %{updated | key_hash: nil}, new_raw_key}
    end
  end

  def revoke_api_key(id, org_id, user_id) do
    api_key = get_api_key!(id, org_id)

    with {:ok, revoked} <- api_key
         |> Ecto.Changeset.change(active: false)
         |> Repo.update() do
      Audit.log("api_key.revoked", %{api_key_id: id, org_id: org_id, revoked_by: user_id})
      {:ok, revoked}
    end
  end

  # ---------------------------------------------------------------------------
  # Authentication
  # ---------------------------------------------------------------------------

  def authenticate(raw_key) when is_binary(raw_key) do
    if String.starts_with?(raw_key, @key_prefix) do
      find_and_verify(raw_key)
    else
      {:error, :invalid_key_format}
    end
  end

  def authenticate(_), do: {:error, :invalid_key_format}

  defp find_and_verify(raw_key) do
    # Load all active keys and check hash — O(n) but orgs typically have < 20 keys.
    # Production improvement: add key fingerprint column for fast lookup.
    active_keys = Repo.all(from k in ApiKey, where: k.active == true)

    Enum.find_value(active_keys, {:error, :invalid_key}, fn key ->
      if Bcrypt.verify_pass(raw_key, key.key_hash) do
        cond do
          key.expires_at && DateTime.compare(DateTime.utc_now(), key.expires_at) == :gt ->
            {:error, :key_expired}
          true ->
            update_last_used(key)
            {:ok, key}
        end
      end
    end)
  end

  defp update_last_used(key) do
    key
    |> Ecto.Changeset.change(last_used_at: DateTime.utc_now())
    |> Repo.update()
  end

  defp generate_key do
    @key_prefix <> (:crypto.strong_rand_bytes(@key_bytes) |> Base.url_encode64(padding: false))
  end
end
