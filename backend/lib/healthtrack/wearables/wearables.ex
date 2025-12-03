defmodule Healthtrack.Wearables do
  @moduledoc "Context for wearable device registration and lifecycle management."

  import Ecto.Query
  require Logger

  alias Healthtrack.Repo
  alias Healthtrack.Wearables.WearableDevice

  def list_devices_for_patient(patient_id) do
    from(d in WearableDevice,
      where: d.patient_id == ^patient_id,
      order_by: [desc: d.inserted_at]
    )
    |> Repo.all()
  end

  def get_device(id) do
    case Repo.get(WearableDevice, id) do
      nil -> {:error, :not_found}
      device -> {:ok, device}
    end
  end

  def get_device_by_external_id(vendor, external_id) do
    case Repo.get_by(WearableDevice, vendor: vendor, device_external_id: external_id, active: true) do
      nil -> {:error, :not_found}
      device -> {:ok, device}
    end
  end

  def register_device(patient_id, attrs) do
    %WearableDevice{}
    |> WearableDevice.changeset(Map.put(attrs, "patient_id", patient_id))
    |> Repo.insert()
    |> tap(fn
      {:ok, d} ->
        Logger.info("wearable.registered",
          device_id: d.id,
          patient_id: patient_id,
          vendor: d.vendor
        )
      _ -> :ok
    end)
  end

  def update_sync_timestamp(device_id) do
    from(d in WearableDevice, where: d.id == ^device_id)
    |> Repo.update_all(set: [last_synced_at: DateTime.utc_now()])
  end

  def deactivate_device(id) do
    case Repo.get(WearableDevice, id) do
      nil ->
        {:error, :not_found}

      device ->
        device
        |> WearableDevice.changeset(%{"active" => false})
        |> Repo.update()
    end
  end
end
