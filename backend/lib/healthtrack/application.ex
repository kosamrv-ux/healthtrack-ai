defmodule Healthtrack.Application do
  @moduledoc """
  HealthTrack AI OTP Application.

  Starts the supervision tree in the following order:
  1. Telemetry supervisor (metrics, reporting)
  2. Database connection pool (Ecto Repo)
  3. Redis connection pool (Redix)
  4. Phoenix PubSub (backed by Redis in multi-node deployments)
  5. Oban background job processor
  6. Phoenix HTTP endpoint
  """

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      Healthtrack.Repo,
      {DNSCluster, query: Application.get_env(:healthtrack, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Healthtrack.PubSub},
      HealthtrackWeb.Telemetry,
      {Oban, Application.fetch_env!(:healthtrack, Oban)},
      Healthtrack.Cache,
      HealthtrackWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: Healthtrack.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    HealthtrackWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
