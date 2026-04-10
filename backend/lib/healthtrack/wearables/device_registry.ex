defmodule Healthtrack.Wearables.DeviceRegistry do
  @moduledoc """
  Registry for tracking active wearable device connections and their
  last-seen timestamps.

  Uses Redis as a distributed registry so all ECS tasks share state.
  Device presence information is non-PHI (only device ID and timestamp).

  ## Key design

    `v1:device:{device_id}:presence` — JSON blob, TTL = 90 s

  A device is considered "online" if its presence key exists in Redis.
  Wearable ingest updates the presence key on every reading (effectively
  a heartbeat). Devices that stop sending readings for 90 s are considered
  offline.

  ## Usage

      # Called by WearableController on successful ingest
      DeviceRegistry.heartbeat(device_id)

      # Check if a device is currently online
      DeviceRegistry.online?(device_id)

      # List all online devices for a patient
      DeviceRegistry.online_devices_for_patient(patient_id)
  """

  alias Healthtrack.Cache
  require Logger

  @presence_ttl_seconds 90

  @doc "Record a device heartbeat (called on successful vitals ingest)."
  @spec heartbeat(String.t()) :: :ok
  def heartbeat(device_id) do
    key = presence_key(device_id)
    payload = Jason.encode!(%{
      device_id: device_id,
      last_seen_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      node: node_name()
    })

    case Cache.set(key, payload, @presence_ttl_seconds) do
      {:ok, _} -> :ok
      {:error, reason} ->
        Logger.warning("device_registry.heartbeat_failed",
          device_id: device_id, reason: inspect(reason))
        :ok
    end
  end

  @doc "Returns true if the device has sent a reading in the last 90 seconds."
  @spec online?(String.t()) :: boolean()
  def online?(device_id) do
    Cache.exists?(presence_key(device_id))
  end

  @doc "Get the last-seen metadata for a device."
  @spec last_seen(String.t()) :: {:ok, map() | nil} | {:error, term()}
  def last_seen(device_id) do
    Cache.get_json(presence_key(device_id))
  end

  @doc "Mark a device as manually offline (e.g., when it is deregistered)."
  @spec mark_offline(String.t()) :: :ok
  def mark_offline(device_id) do
    case Cache.delete(presence_key(device_id)) do
      {:ok, _} ->
        Logger.info("device_registry.marked_offline", device_id: device_id)
        :ok

      {:error, reason} ->
        Logger.warning("device_registry.mark_offline_failed",
          device_id: device_id, reason: inspect(reason))
        :ok
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp presence_key(device_id), do: "v1:device:#{device_id}:presence"

  defp node_name do
    case :inet.gethostname() do
      {:ok, hostname} -> List.to_string(hostname)
      _ -> "unknown"
    end
  end
end
