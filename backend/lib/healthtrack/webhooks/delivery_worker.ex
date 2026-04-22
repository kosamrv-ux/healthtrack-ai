defmodule Healthtrack.Webhooks.DeliveryWorker do
  @moduledoc """
  Oban worker that delivers webhook payloads to registered endpoints.

  Retry strategy: 3 attempts with exponential backoff (30s, 5m, 30m).
  Payloads are signed with HMAC-SHA256 using the org's webhook_secret.
  Delivery attempts are logged to the audit trail for HIPAA compliance.
  """

  use Oban.Worker,
    queue: :webhooks,
    max_attempts: 3,
    priority: 3

  import Ecto.Query
  alias Healthtrack.Repo
  alias Healthtrack.Webhooks.Webhook
  alias Healthtrack.Audit

  require Logger

  @delivery_timeout_ms 10_000
  @max_response_body 4096

  @impl Oban.Worker
  def perform(%Oban.Job{
    args: %{
      "event" => event,
      "org_id" => org_id,
      "payload" => payload
    }
  }) do
    webhooks = list_active_webhooks(org_id, event)

    if webhooks == [] do
      :ok
    else
      results = Enum.map(webhooks, &deliver_to_endpoint(&1, event, payload))
      handle_results(results)
    end
  end

  # ---------------------------------------------------------------------------
  # Public helper: enqueue delivery
  # ---------------------------------------------------------------------------

  def enqueue(event, org_id, payload) when is_binary(event) and is_binary(org_id) do
    %{event: event, org_id: org_id, payload: payload, delivered_at: DateTime.utc_now()}
    |> __MODULE__.new()
    |> Oban.insert()
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp list_active_webhooks(org_id, event) do
    Repo.all(
      from w in Webhook,
        where: w.org_id == ^org_id
          and w.active == true
          and fragment("? = ANY(?)", ^event, w.events)
    )
  end

  defp deliver_to_endpoint(%Webhook{} = webhook, event, payload) do
    org = Healthtrack.Organizations.get_organization!(webhook.org_id)
    body = Jason.encode!(%{
      event: event,
      delivered_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      data: payload
    })
    signature = sign_payload(body, org.webhook_secret)

    headers = Map.merge(webhook.headers || %{}, %{
      "Content-Type" => "application/json",
      "X-HealthTrack-Event" => event,
      "X-HealthTrack-Signature-256" => "sha256=#{signature}",
      "X-HealthTrack-Delivery" => Ecto.UUID.generate(),
      "User-Agent" => "HealthTrack-AI/1.0"
    })

    case Req.post(webhook.url, body: body, headers: headers, receive_timeout: @delivery_timeout_ms) do
      {:ok, %{status: status}} when status in 200..299 ->
        update_webhook_success(webhook)
        Audit.log("webhook.delivered", %{webhook_id: webhook.id, event: event, status: status})
        {:ok, webhook.id}

      {:ok, %{status: status, body: resp_body}} ->
        reason = "HTTP #{status}: #{String.slice(resp_body || "", 0, @max_response_body)}"
        update_webhook_failure(webhook, reason)
        Audit.log("webhook.failed", %{webhook_id: webhook.id, event: event, status: status})
        {:error, reason}

      {:error, exception} ->
        reason = Exception.message(exception)
        update_webhook_failure(webhook, reason)
        Audit.log("webhook.error", %{webhook_id: webhook.id, event: event, reason: reason})
        {:error, reason}
    end
  end

  defp sign_payload(body, secret) do
    :crypto.mac(:hmac, :sha256, secret, body)
    |> Base.encode16(case: :lower)
  end

  defp update_webhook_success(webhook) do
    webhook
    |> Ecto.Changeset.change(
      last_success_at: DateTime.utc_now(),
      last_failure_reason: nil,
      retry_count: 0
    )
    |> Repo.update()
  end

  defp update_webhook_failure(webhook, reason) do
    webhook
    |> Ecto.Changeset.change(
      last_failure_at: DateTime.utc_now(),
      last_failure_reason: String.slice(reason, 0, 500),
      retry_count: webhook.retry_count + 1
    )
    |> Repo.update()
  end

  defp handle_results(results) do
    errors = Enum.filter(results, &match?({:error, _}, &1))
    if errors == [], do: :ok, else: {:error, errors}
  end
end
