defmodule Healthtrack.ApiKeys.ApiKey do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @scopes ~w(
    read:patients write:patients
    read:vitals write:vitals
    read:medications write:medications
    read:alerts write:alerts
    read:reports
    webhooks:manage
    org:admin
  )

  schema "api_keys" do
    field :name, :string
    field :key_prefix, :string       # "htk_live_" or "htk_test_"
    field :key_hash, :string         # bcrypt hash of the full key
    field :scopes, {:array, :string}, default: []
    field :active, :boolean, default: true
    field :last_used_at, :utc_datetime
    field :last_used_ip, :string
    field :expires_at, :utc_datetime
    field :description, :string

    belongs_to :organization, Healthtrack.Organizations.Organization, foreign_key: :org_id
    belongs_to :created_by, Healthtrack.Accounts.User, type: :binary_id

    timestamps(type: :utc_datetime)
  end

  def changeset(api_key, attrs) do
    api_key
    |> cast(attrs, [:name, :key_prefix, :key_hash, :scopes, :active, :expires_at, :description, :org_id, :created_by_id])
    |> validate_required([:name, :key_prefix, :key_hash, :scopes, :org_id])
    |> validate_length(:name, min: 2, max: 100)
    |> validate_scopes(:scopes)
    |> validate_expiry(:expires_at)
    |> unique_constraint([:org_id, :name])
  end

  def all_scopes, do: @scopes

  defp validate_scopes(changeset, field) do
    scopes = get_field(changeset, field) || []
    invalid = Enum.reject(scopes, &(&1 in @scopes))
    if invalid == [] and scopes != [] do
      changeset
    else
      add_error(changeset, field, "must contain at least one valid scope from: #{Enum.join(@scopes, ", ")}")
    end
  end

  defp validate_expiry(changeset, field) do
    expires_at = get_field(changeset, field)
    if expires_at && DateTime.compare(expires_at, DateTime.utc_now()) == :lt do
      add_error(changeset, field, "must be in the future")
    else
      changeset
    end
  end
end
