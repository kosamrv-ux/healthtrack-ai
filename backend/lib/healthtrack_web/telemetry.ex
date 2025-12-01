defmodule HealthtrackWeb.Telemetry do
  use Supervisor
  import Telemetry.Metrics

  def start_link(arg) do
    Supervisor.start_link(__MODULE__, arg, name: __MODULE__)
  end

  @impl true
  def init(_arg) do
    children = [
      # Telemetry poller — samples VM and app metrics every 10s
      {:telemetry_poller, measurements: periodic_measurements(), period: 10_000}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end

  def metrics do
    [
      # Phoenix Metrics
      summary("phoenix.endpoint.start.system_time",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.endpoint.stop.duration",
        unit: {:native, :millisecond}
      ),
      summary("phoenix.router_dispatch.stop.duration",
        tags: [:route],
        unit: {:native, :millisecond}
      ),

      # Database Metrics
      summary("healthtrack.repo.query.total_time",
        unit: {:native, :millisecond},
        description: "The sum of the other measurements"
      ),
      summary("healthtrack.repo.query.decode_time",
        unit: {:native, :millisecond},
        description: "The time spent decoding the data received from the database"
      ),
      summary("healthtrack.repo.query.query_time",
        unit: {:native, :millisecond},
        description: "The time spent executing the query"
      ),
      summary("healthtrack.repo.query.idle_time",
        unit: {:native, :millisecond},
        description: "The time the connection spent waiting before being checked out for the query"
      ),

      # VM Metrics
      summary("vm.memory.total", unit: {:byte, :kilobyte}),
      summary("vm.total_run_queue_lengths.total"),
      summary("vm.total_run_queue_lengths.cpu"),
      summary("vm.total_run_queue_lengths.io"),

      # Custom business metrics
      counter("healthtrack.vitals.reading.created.count",
        description: "Number of vitals readings ingested"
      ),
      counter("healthtrack.alerts.triggered.count",
        tags: [:severity],
        description: "Number of alert events triggered"
      ),
      summary("healthtrack.ai.triage.duration",
        unit: {:native, :millisecond},
        description: "AI triage request latency"
      )
    ]
  end

  defp periodic_measurements do
    [
      # Measure Oban queue depths
      {Oban, :check_queue, [queue: :alerts]},
      {Oban, :check_queue, [queue: :notifications]}
    ]
  end
end
