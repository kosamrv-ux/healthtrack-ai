defmodule Healthtrack.Wearables.WearableDevice do
  use Ecto.Schema
  import Ecto.Changeset

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id

  @valid_device_types ~w(apple_health fitbit withings garmin philips_monitor zephyr_patch custom)

  schema "wearable_devices" do
    belongs_to :patient, Healthtrack.Patients.Patient

    field :device_type, :string
    field :external_id, :string
    field :model, :string
    field :firmware_version, :string

    # Encrypted OAuth tokens
    field :access_token_encrypted, :binary
    field :refresh_token_encrypted, :binary
    field :token_expires_at, :utc_datetime_usec

    # Webhook auth
    field :webhook_secret_encrypted, :binary

    field :is_active, :boolean, default: true
    field :last_synced_at, :utc_datetime_usec
    field :battery_level, :integer

    timestamps(type: :utc_datetime_usec)
  end

  def changeset(device, attrs) do
    device
    |> cast(attrs, [:patient_id, :device_type, :external_id, :model,
                    :firmware_version, :is_active, :battery_level])
    |> validate_required([:patient_id, :device_type, :external_id])
    |> validate_inclusion(:device_type, @valid_device_types)
    |> validate_number(:battery_level,
       greater_than_or_equal_to: 0,
       less_than_or_equal_to: 100
    )
    |> unique_constraint([:device_type, :external_id],
       message: "this device is already registered"
    )
  end
end
