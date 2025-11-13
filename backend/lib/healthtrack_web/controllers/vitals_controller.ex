defmodule HealthtrackWeb.VitalsController do
  @moduledoc """
  Endpoints for vitals readings: time-range queries, latest snapshot, manual entry.
  """

  use HealthtrackWeb, :controller

  alias Healthtrack.{Vitals, Patients}
  require Logger

  action_fallback HealthtrackWeb.FallbackController

  @doc """
  GET /api/v1/patients/:patient_id/vitals

  Required query params:
    - from: ISO 8601 datetime (UTC)
    - to:   ISO 8601 datetime (UTC)

  Optional:
    - vital_signs: comma-separated list (heart_rate_bpm,spo2_pct,...)
    - resolution: 5m | 15m | 1h | 6h (downsample for chart rendering)
  """
  def index(conn, %{"patient_id" => patient_id} = params) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
         {:ok, from_dt} <- parse_datetime(params["from"], "from"),
         {:ok, to_dt} <- parse_datetime(params["to"], "to"),
         :ok <- validate_time_range(from_dt, to_dt) do
      opts = [
        from: from_dt,
        to: to_dt,
        vital_signs: parse_vital_signs(params["vital_signs"]),
        resolution: params["resolution"]
      ]

      readings = Vitals.list_readings(patient_id, opts)

      conn
      |> put_status(:ok)
      |> json(%{
        data: Enum.map(readings, &serialize_reading/1),
        meta: %{
          patient_id: patient_id,
          from: DateTime.to_iso8601(from_dt),
          to: DateTime.to_iso8601(to_dt),
          count: length(readings)
        }
      })
    end
  end

  @doc """
  GET /api/v1/patients/:patient_id/vitals/latest

  Returns the most recent non-nil value for each vital sign.
  Used for the patient summary card in the dashboard.
  """
  def latest(conn, %{"patient_id" => patient_id}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
         {:ok, latest} <- Vitals.get_latest_readings(patient_id) do
      conn
      |> put_status(:ok)
      |> json(%{
        data: %{
          patient_id: patient_id,
          vitals: latest
        }
      })
    end
  end

  @doc """
  POST /api/v1/patients/:patient_id/vitals

  Manual vitals entry by a clinician. Triggers alert evaluation.
  At least one vital sign value must be provided.
  """
  def create(conn, %{"patient_id" => patient_id, "vitals" => vitals_params}) do
    actor = conn.assigns.current_account

    with {:ok, _patient} <- Patients.get_patient(actor, patient_id),
         {:ok, reading} <- Vitals.create_manual_reading(patient_id, vitals_params) do
      Logger.info("vitals.manual_entry",
        actor_id: actor.id,
        patient_id: patient_id,
        reading_id: reading.id
      )

      conn
      |> put_status(:created)
      |> json(%{data: serialize_reading(reading)})
    end
  end

  def create(conn, _params) do
    conn
    |> put_status(:unprocessable_entity)
    |> json(%{errors: [%{code: "VALIDATION_ERROR", message: "vitals parameters are required"}]})
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp parse_datetime(nil, field_name) do
    {:error, {:validation, field_name, "is required"}}
  end

  defp parse_datetime(value, field_name) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _offset} -> {:ok, dt}
      {:error, _} ->
        {:error, {:validation, field_name, "must be a valid ISO 8601 datetime (e.g., 2025-11-01T00:00:00Z)"}}
    end
  end

  defp validate_time_range(from_dt, to_dt) do
    cond do
      DateTime.compare(to_dt, from_dt) != :gt ->
        {:error, {:validation, "to", "must be after 'from'"}}

      DateTime.diff(to_dt, from_dt) > 30 * 24 * 3600 ->
        {:error, {:validation, "to", "time range cannot exceed 30 days"}}

      true ->
        :ok
    end
  end

  defp parse_vital_signs(nil), do: nil
  defp parse_vital_signs(""), do: nil

  defp parse_vital_signs(csv) do
    valid = ~w(heart_rate_bpm spo2_pct systolic_bp_mmhg diastolic_bp_mmhg
               respiratory_rate_rpm temperature_celsius glucose_mgdl)

    signs = String.split(csv, ",") |> Enum.map(&String.trim/1)
    Enum.filter(signs, &(&1 in valid))
  end

  defp serialize_reading(%Healthtrack.Vitals.VitalsReading{} = r) do
    %{
      id: r.id,
      patient_id: r.patient_id,
      wearable_device_id: r.wearable_device_id,
      heart_rate_bpm: r.heart_rate_bpm,
      spo2_pct: r.spo2_pct && Decimal.to_string(r.spo2_pct),
      systolic_bp_mmhg: r.systolic_bp_mmhg,
      diastolic_bp_mmhg: r.diastolic_bp_mmhg,
      respiratory_rate_rpm: r.respiratory_rate_rpm,
      temperature_celsius: r.temperature_celsius && Decimal.to_string(r.temperature_celsius),
      glucose_mgdl: r.glucose_mgdl,
      source: r.source,
      recorded_at: DateTime.to_iso8601(r.recorded_at),
      received_at: r.received_at && DateTime.to_iso8601(r.received_at)
    }
  end

  defp serialize_reading(map) when is_map(map), do: map
end
