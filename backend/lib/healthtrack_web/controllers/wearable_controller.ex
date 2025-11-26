defmodule HealthtrackWeb.WearableController do
  @moduledoc """
  Handles incoming webhook payloads from wearable devices.

  Authentication: HMAC-SHA256 signature (not JWT).
  Each request is rate-limited per device_id.
  After validation, delegates to Vitals.ingest_wearable_reading/3.
  """

  use HealthtrackWeb, :controller

  import Ecto.Query
  require Logger

  alias Healthtrack.{Vitals, Repo}
  alias Healthtrack.Wearables.WearableDevice

  action_fallback HealthtrackWeb.FallbackController

  @doc """
  POST /api/v1/wearables/:device_id/readings

  Wearable device ingest endpoint. Accepts standardized vital sign payloads.
  The device_id must correspond to an active, registered WearableDevice in the DB.

  Rate limited to 120 requests/minute per device (see WearableAuth plug).
  """
  def ingest(conn, %{"device_id" => device_id} = params) do
    # Check rate limit for this device
    case Hammer.check_rate("wearable:#{device_id}", 60_000, 120) do
      {:deny, _} ->
        conn
        |> put_status(:too_many_requests)
        |> json(%{errors: [%{code: "RATE_LIMITED", message: "Device is sending data too frequently"}]})

      {:allow, _} ->
        do_ingest(conn, device_id, params)
    end
  end

  defp do_ingest(conn, device_id, params) do
    # Look up the registered device
    device =
      from(d in WearableDevice,
        where: d.id == ^device_id and d.is_active == true
      )
      |> Repo.one()

    case device do
      nil ->
        conn
        |> put_status(:not_found)
        |> json(%{errors: [%{code: "NOT_FOUND", message: "Device not registered or inactive"}]})

      device ->
        # Normalize the payload to our standard field names
        reading_attrs = normalize_payload(params, device.device_type)

        case Vitals.ingest_wearable_reading(device.patient_id, device.id, reading_attrs) do
          {:ok, reading} ->
            Logger.info("wearable.reading.ingested",
              device_id: device_id,
              patient_id: device.patient_id,
              reading_id: reading.id
            )

            # Update device last_synced_at
            device
            |> Ecto.Changeset.change(
              last_synced_at: DateTime.utc_now(),
              battery_level: params["battery_level"]
            )
            |> Repo.update()

            conn
            |> put_status(:created)
            |> json(%{
              data: %{
                reading_id: reading.id,
                recorded_at: DateTime.to_iso8601(reading.recorded_at),
                accepted: true
              }
            })

          {:error, changeset} ->
            Logger.warning("wearable.reading.rejected",
              device_id: device_id,
              errors: inspect(changeset.errors)
            )

            conn
            |> put_status(:unprocessable_entity)
            |> json(%{errors: [%{code: "VALIDATION_ERROR", message: "Reading data is invalid"}]})
        end
    end
  end

  # ---------------------------------------------------------------------------
  # Payload normalization
  # Maps vendor-specific field names to our canonical schema.
  # ---------------------------------------------------------------------------

  defp normalize_payload(params, "fitbit") do
    %{
      heart_rate_bpm: params["heart"]["restingHeartRate"] || params["heart_rate_bpm"],
      spo2_pct: params["spo2"] && Decimal.new("#{params["spo2"]}"),
      recorded_at: parse_datetime(params["dateTime"] || params["recorded_at"])
    }
    |> put_if_present(:raw_payload, params)
  end

  defp normalize_payload(params, "withings") do
    %{
      heart_rate_bpm: params["measures"] && extract_withings_measure(params["measures"], 11),
      systolic_bp_mmhg: params["measures"] && extract_withings_measure(params["measures"], 6),
      diastolic_bp_mmhg: params["measures"] && extract_withings_measure(params["measures"], 9),
      recorded_at: parse_datetime(params["date"] || params["recorded_at"])
    }
    |> put_if_present(:raw_payload, params)
  end

  defp normalize_payload(params, "apple_health") do
    %{
      heart_rate_bpm: params["heartRate"],
      spo2_pct: params["oxygenSaturation"] && Decimal.new("#{params["oxygenSaturation"]}"),
      respiratory_rate_rpm: params["respiratoryRate"],
      systolic_bp_mmhg: params["systolicBloodPressure"],
      diastolic_bp_mmhg: params["diastolicBloodPressure"],
      glucose_mgdl: params["bloodGlucose"],
      recorded_at: parse_datetime(params["startDate"] || params["recorded_at"])
    }
    |> put_if_present(:raw_payload, params)
  end

  defp normalize_payload(params, _device_type) do
    # Generic / custom device — expect our canonical field names
    %{
      heart_rate_bpm: params["heart_rate_bpm"],
      spo2_pct: params["spo2_pct"] && Decimal.new("#{params["spo2_pct"]}"),
      systolic_bp_mmhg: params["systolic_bp_mmhg"],
      diastolic_bp_mmhg: params["diastolic_bp_mmhg"],
      respiratory_rate_rpm: params["respiratory_rate_rpm"],
      temperature_celsius: params["temperature_celsius"] && Decimal.new("#{params["temperature_celsius"]}"),
      glucose_mgdl: params["glucose_mgdl"],
      recorded_at: parse_datetime(params["recorded_at"])
    }
    |> put_if_present(:raw_payload, params)
  end

  defp parse_datetime(nil), do: DateTime.utc_now()
  defp parse_datetime(str) when is_binary(str) do
    case DateTime.from_iso8601(str) do
      {:ok, dt, _} -> dt
      _ -> DateTime.utc_now()
    end
  end
  defp parse_datetime(unix) when is_integer(unix), do: DateTime.from_unix!(unix)

  defp extract_withings_measure(measures, type) when is_list(measures) do
    Enum.find_value(measures, fn m ->
      if m["type"] == type, do: m["value"]
    end)
  end
  defp extract_withings_measure(_, _), do: nil

  defp put_if_present(map, key, value) when not is_nil(value), do: Map.put(map, key, value)
  defp put_if_present(map, _key, _value), do: map
end
