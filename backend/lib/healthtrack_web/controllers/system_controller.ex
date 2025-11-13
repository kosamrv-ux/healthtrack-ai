defmodule HealthtrackWeb.SystemController do
  @moduledoc "Health check and system status endpoints."

  use HealthtrackWeb, :controller

  alias Healthtrack.{Repo, Cache}

  @doc """
  GET /api/health

  Unauthenticated. Returns 200 if the API is up and dependencies are reachable.
  Returns 503 if any critical dependency is unavailable.

  Used by:
  - ECS task health checks
  - ALB target group health checks
  - Uptime monitoring (Datadog / CloudWatch Synthetics)
  """
  def health(conn, _params) do
    checks = %{
      database: check_database(),
      redis: check_redis(),
      oban: check_oban()
    }

    all_healthy = Enum.all?(checks, fn {_k, v} -> v == :ok end)

    status = if all_healthy, do: :ok, else: :service_unavailable

    conn
    |> put_status(status)
    |> json(%{
      status: if(all_healthy, do: "healthy", else: "degraded"),
      version: Application.spec(:healthtrack, :vsn) |> to_string(),
      checks: %{
        database: format_check(checks.database),
        redis: format_check(checks.redis),
        oban: format_check(checks.oban)
      },
      timestamp: DateTime.utc_now() |> DateTime.to_iso8601()
    })
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp check_database do
    case Repo.query("SELECT 1", [], timeout: 3_000) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, inspect(reason)}
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp check_redis do
    case Cache.get("__healthcheck__") do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  defp check_oban do
    # Verify Oban's database connection is alive by checking queue counts
    case Oban.check_queue(queue: :alerts) do
      %{} -> :ok
    end
  rescue
    e -> {:error, Exception.message(e)}
  end

  defp format_check(:ok), do: %{status: "ok"}
  defp format_check({:error, reason}), do: %{status: "error", message: reason}
end
