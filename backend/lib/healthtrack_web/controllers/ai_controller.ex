defmodule HealthtrackWeb.AiController do
  @moduledoc """
  Proxy controller for the Python AI microservice.

  Handles caching in Redis to avoid redundant inference calls.
  Enforces that only doctors and admins can request AI triage.
  """

  use HealthtrackWeb, :controller

  require Logger

  alias Healthtrack.{Cache, Patients}

  action_fallback HealthtrackWeb.FallbackController

  @cache_ttl_seconds 300  # 5 minutes

  @doc """
  GET /api/v1/ai/triage/:patient_id

  Returns an AI triage summary for the given patient.
  Caches results in Redis for 5 minutes to avoid redundant inference.
  """
  def triage(conn, %{"patient_id" => patient_id}) do
    actor = conn.assigns.current_account

    if actor.role not in ["admin", "doctor"] do
      conn
      |> put_status(:forbidden)
      |> json(%{errors: [%{code: "FORBIDDEN", message: "AI triage is only available to clinicians"}]})
    else
      with {:ok, patient} <- Patients.get_patient(actor, patient_id) do
        cache_key = Cache.ai_triage_key(patient_id)

        case Cache.get_json(cache_key) do
          {:ok, cached} when not is_nil(cached) ->
            Logger.debug("ai.triage.cache_hit", patient_id: patient_id)
            conn |> put_status(:ok) |> json(%{data: cached, cached: true})

          _ ->
            fetch_and_cache_triage(conn, actor, patient)
        end
      end
    end
  end

  @doc """
  POST /api/v1/ai/chat

  Streaming AI health assistant chat.
  Returns SSE stream of assistant responses.
  Not yet implemented — returns 501 in MVP.
  """
  def chat(conn, _params) do
    conn
    |> put_status(:not_implemented)
    |> json(%{errors: [%{code: "NOT_IMPLEMENTED", message: "AI chat coming in next sprint"}]})
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp fetch_and_cache_triage(conn, actor, patient) do
    context = Patients.get_recent_context(patient.id)

    ai_url = Application.get_env(:healthtrack, :ai_service_url, "http://localhost:8000")
    timeout = Application.get_env(:healthtrack, :ai_service_timeout_ms, 10_000)

    request_body = %{
      vitals: context.vitals,
      medications: context.medications,
      observation_window_hours: 48
    }

    start_time = System.monotonic_time(:millisecond)

    case Req.post("#{ai_url}/triage/#{patient.id}",
      json: request_body,
      receive_timeout: timeout,
      retry: :transient
    ) do
      {:ok, %{status: 200, body: body}} ->
        elapsed = System.monotonic_time(:millisecond) - start_time

        Logger.info("ai.triage.success",
          patient_id: patient.id,
          actor_id: actor.id,
          urgency: body["urgency_level"],
          latency_ms: elapsed
        )

        Cache.set_json(Cache.ai_triage_key(patient.id), body, @cache_ttl_seconds)

        conn |> put_status(:ok) |> json(%{data: body, cached: false})

      {:ok, %{status: status}} ->
        Logger.error("ai.triage.error", patient_id: patient.id, status: status)
        {:error, :service_unavailable}

      {:error, reason} ->
        Logger.error("ai.triage.failed", patient_id: patient.id, reason: inspect(reason))
        {:error, :service_unavailable}
    end
  end
end
