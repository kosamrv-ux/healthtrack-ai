defmodule HealthtrackWeb.FhirController do
  @moduledoc """
  Receives incoming FHIR R4 subscription notifications from EHR systems.

  POST /api/v1/integrations/fhir/webhook
  POST /api/v1/integrations/fhir/webhook/:source  (source: epic | cerner | athena)

  Authentication:
  - X-Hub-Signature-256 header (HMAC-SHA256 of body with per-integration secret)
  - Integration secrets are stored per-org in the `integrations` table

  Important: raw body must be read before any JSON parsing to validate HMAC.
  This is why the route uses a custom parser config that preserves raw_body.
  """

  use HealthtrackWeb, :controller

  alias Healthtrack.Integrations.FhirWebhookHandler
  alias Healthtrack.Audit

  require Logger

  action_fallback HealthtrackWeb.FallbackController

  # Supported EHR sources
  @valid_sources ~w(epic cerner athena generic)

  def webhook(conn, %{"source" => source} = params) when source in @valid_sources do
    handle_inbound(conn, params, source)
  end

  def webhook(conn, params) do
    handle_inbound(conn, params, "generic")
  end

  defp handle_inbound(conn, _params, source) do
    org_id = conn.assigns.org_id
    raw_body = conn.assigns[:raw_body] || ""
    signature = get_req_header(conn, "x-hub-signature-256") |> List.first()
    secret = get_integration_secret(org_id, source)

    with :ok <- verify_signature(raw_body, signature, secret),
         {:ok, payload} <- Jason.decode(raw_body),
         {:ok, result} <- FhirWebhookHandler.handle(payload, org_id, source) do
      Audit.log("fhir.webhook.received", %{
        org_id: org_id,
        source: source,
        processed: result[:processed] || 0
      })

      json(conn, %{
        data: %{
          status: "accepted",
          source: source,
          processed: result[:processed] || 0
        }
      })
    else
      {:error, :signature_mismatch} ->
        Logger.warning("[FHIR] Signature mismatch from source=#{source} org=#{org_id}")
        Audit.log("fhir.webhook.rejected", %{org_id: org_id, source: source, reason: "signature_mismatch"})

        conn
        |> put_status(:unauthorized)
        |> json(%{error: "signature verification failed", code: "signature_mismatch"})

      {:error, :missing_or_malformed_signature} ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "X-Hub-Signature-256 header required", code: "missing_signature"})

      {:error, %Jason.DecodeError{}} ->
        conn
        |> put_status(:bad_request)
        |> json(%{error: "request body is not valid JSON", code: "invalid_json"})

      {:partial, result} ->
        # Some entries processed, some failed — still 200 to prevent EHR retry storms
        json(conn, %{
          data: %{
            status: "partial",
            processed: result.processed,
            errors: result.errors
          }
        })

      err ->
        Logger.error("[FHIR] Unexpected error from source=#{source}: #{inspect(err)}")
        conn
        |> put_status(:internal_server_error)
        |> json(%{error: "processing failed", code: "server_error"})
    end
  end

  defp verify_signature(_body, nil, _secret) do
    {:error, :missing_or_malformed_signature}
  end

  defp verify_signature(body, signature, secret) when is_binary(secret) do
    FhirWebhookHandler.verify_signature(body, signature, secret)
  end

  defp verify_signature(_body, _signature, nil) do
    # No secret configured for this integration — reject
    {:error, :signature_mismatch}
  end

  defp get_integration_secret(org_id, source) do
    import Ecto.Query
    Healthtrack.Repo.one(
      from i in Healthtrack.Integrations.Integration,
        where: i.org_id == ^org_id and i.provider == ^source and i.active == true,
        select: i.webhook_secret
    )
  rescue
    _ -> nil
  end
end
