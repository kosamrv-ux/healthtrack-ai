defmodule HealthtrackWeb.WebhookController do
  use HealthtrackWeb, :controller

  alias Healthtrack.Webhooks
  alias Healthtrack.Webhooks.{Webhook, DeliveryWorker}

  action_fallback HealthtrackWeb.FallbackController

  # GET /api/v1/webhooks
  def index(conn, _params) do
    org_id = conn.assigns.org_id
    webhooks = Healthtrack.Repo.all(
      Ecto.Query.from(w in Webhook,
        where: w.org_id == ^org_id,
        order_by: [desc: :inserted_at]
      )
    )
    json(conn, %{data: Enum.map(webhooks, &format_webhook/1)})
  end

  # POST /api/v1/webhooks
  def create(conn, %{"webhook" => params}) do
    org_id = conn.assigns.org_id

    attrs = Map.merge(params, %{"org_id" => org_id})

    case %Webhook{} |> Webhook.changeset(attrs) |> Healthtrack.Repo.insert() do
      {:ok, webhook} ->
        conn
        |> put_status(:created)
        |> json(%{data: format_webhook(webhook)})

      {:error, changeset} ->
        {:error, changeset}
    end
  end

  # GET /api/v1/webhooks/:id
  def show(conn, %{"id" => id}) do
    org_id = conn.assigns.org_id

    case Healthtrack.Repo.get_by(Webhook, id: id, org_id: org_id) do
      nil -> {:error, :not_found}
      webhook -> json(conn, %{data: format_webhook(webhook)})
    end
  end

  # PATCH /api/v1/webhooks/:id
  def update(conn, %{"id" => id, "webhook" => params}) do
    org_id = conn.assigns.org_id

    with webhook when not is_nil(webhook) <- Healthtrack.Repo.get_by(Webhook, id: id, org_id: org_id),
         {:ok, updated} <- webhook |> Webhook.changeset(params) |> Healthtrack.Repo.update() do
      json(conn, %{data: format_webhook(updated)})
    else
      nil -> {:error, :not_found}
      err -> err
    end
  end

  # DELETE /api/v1/webhooks/:id
  def delete(conn, %{"id" => id}) do
    org_id = conn.assigns.org_id

    case Healthtrack.Repo.get_by(Webhook, id: id, org_id: org_id) do
      nil ->
        {:error, :not_found}

      webhook ->
        Healthtrack.Repo.delete(webhook)
        send_resp(conn, :no_content, "")
    end
  end

  # POST /api/v1/webhooks/:id/test
  # Sends a test ping to verify the endpoint is reachable
  def test(conn, %{"id" => id}) do
    org_id = conn.assigns.org_id

    case Healthtrack.Repo.get_by(Webhook, id: id, org_id: org_id) do
      nil ->
        {:error, :not_found}

      webhook ->
        {:ok, _} = DeliveryWorker.enqueue("webhook.test", org_id, %{
          message: "This is a test delivery from HealthTrack AI",
          webhook_id: webhook.id,
          timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
        })

        json(conn, %{data: %{queued: true, message: "Test delivery queued"}})
    end
  end

  defp format_webhook(w) do
    %{
      id: w.id,
      url: w.url,
      events: w.events,
      active: w.active,
      description: w.description,
      retry_count: w.retry_count,
      last_success_at: w.last_success_at && DateTime.to_iso8601(w.last_success_at),
      last_failure_at: w.last_failure_at && DateTime.to_iso8601(w.last_failure_at),
      last_failure_reason: w.last_failure_reason,
      inserted_at: DateTime.to_iso8601(w.inserted_at)
    }
  end
end
