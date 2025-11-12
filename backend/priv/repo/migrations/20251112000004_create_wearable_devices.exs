defmodule Healthtrack.Repo.Migrations.CreateWearableDevices do
  use Ecto.Migration

  def change do
    create table(:wearable_devices, primary_key: false) do
      add :id, :binary_id, primary_key: true, default: fragment("gen_random_uuid()")
      add :patient_id, references(:patients, type: :binary_id, on_delete: :delete_all), null: false
      add :device_type, :string, size: 50, null: false
      add :external_id, :string, size: 255, null: false
      add :model, :string, size: 100
      add :firmware_version, :string, size: 50

      # OAuth tokens — encrypted
      add :access_token_encrypted, :binary
      add :refresh_token_encrypted, :binary
      add :token_expires_at, :utc_datetime_usec

      # Webhook-based auth
      add :webhook_secret_encrypted, :binary

      # Status
      add :is_active, :boolean, null: false, default: true
      add :last_synced_at, :utc_datetime_usec
      add :battery_level, :integer

      timestamps(type: :utc_datetime_usec)
    end

    create index(:wearable_devices, [:patient_id])
    create index(:wearable_devices, [:patient_id], where: "is_active = TRUE", name: :idx_wearable_devices_active)
    create unique_index(:wearable_devices, [:device_type, :external_id])

    create constraint(:wearable_devices, :valid_device_type,
      check: "device_type IN ('apple_health', 'fitbit', 'withings', 'garmin', 'philips_monitor', 'zephyr_patch', 'custom')"
    )

    create constraint(:wearable_devices, :valid_battery_level,
      check: "battery_level IS NULL OR (battery_level >= 0 AND battery_level <= 100)"
    )
  end
end
