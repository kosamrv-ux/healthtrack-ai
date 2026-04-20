defmodule Healthtrack.Organizations.Organization do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @plans ~w(starter professional enterprise)
  @valid_settings_keys ~w(
    require_mfa
    session_timeout_minutes
    ip_allowlist
    data_retention_days
    export_enabled
    audit_log_retention_days
  )

  schema "organizations" do
    field :name, :string
    field :slug, :string
    field :plan, :string, default: "starter"
    field :max_patients, :integer, default: 500
    field :max_users, :integer, default: 20
    field :sso_enabled, :boolean, default: false
    field :sso_provider, :string
    field :sso_domain, :string
    field :webhook_secret, :string
    field :settings, :map, default: %{}
    field :active, :boolean, default: true
    field :trial_ends_at, :utc_datetime

    has_many :users, Healthtrack.Accounts.User, foreign_key: :org_id
    has_many :patients, Healthtrack.Patients.Patient, foreign_key: :org_id

    timestamps(type: :utc_datetime)
  end

  def changeset(org, attrs) do
    org
    |> cast(attrs, [
      :name, :slug, :plan, :max_patients, :max_users,
      :sso_enabled, :sso_provider, :sso_domain,
      :webhook_secret, :settings, :active, :trial_ends_at
    ])
    |> validate_required([:name, :slug, :plan])
    |> validate_inclusion(:plan, @plans)
    |> validate_length(:name, min: 2, max: 120)
    |> validate_format(:slug, ~r/^[a-z0-9-]+$/, message: "must be lowercase alphanumeric with hyphens")
    |> validate_length(:slug, min: 2, max: 63)
    |> validate_number(:max_patients, greater_than: 0)
    |> validate_number(:max_users, greater_than: 0)
    |> maybe_validate_sso()
    |> unique_constraint(:slug)
    |> generate_webhook_secret()
  end

  def enterprise_plan?(%__MODULE__{plan: "enterprise"}), do: true
  def enterprise_plan?(_), do: false

  def trial_expired?(%__MODULE__{trial_ends_at: nil}), do: false
  def trial_expired?(%__MODULE__{trial_ends_at: ends_at}) do
    DateTime.compare(DateTime.utc_now(), ends_at) == :gt
  end

  defp maybe_validate_sso(changeset) do
    if get_field(changeset, :sso_enabled) do
      changeset
      |> validate_required([:sso_provider, :sso_domain])
      |> validate_inclusion(:sso_provider, ["okta", "google_workspace", "azure_ad", "onelogin"])
      |> validate_format(:sso_domain, ~r/^[a-z0-9.-]+\.[a-z]{2,}$/)
    else
      changeset
    end
  end

  defp generate_webhook_secret(changeset) do
    if get_field(changeset, :webhook_secret) == nil do
      put_change(changeset, :webhook_secret, :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false))
    else
      changeset
    end
  end
end
