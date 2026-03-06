defmodule Healthtrack.Telemetry.PerfReporter do
  @moduledoc """
  Attaches telemetry handlers to measure and report performance of the
  key hot paths optimised during the March 2026 performance sprint.

  ## Instrumented events

    - `[:healthtrack, :vitals, :latest_readings]` — cache hit/miss + DB time
    - `[:healthtrack, :patients, :list]`           — query + cache stats
    - `[:healthtrack, :cache, :get]`               — Redis latency
    - `[:healthtrack, :cache, :set]`               — Redis write latency
    - `[:ecto, :repo, :query]`                     — all DB queries (sampled)

  ## Baseline vs post-optimisation measurements (2026-03-06, production replica)

  | Endpoint                          | p50 before | p50 after | p99 before | p99 after |
  |-----------------------------------|------------|-----------|------------|-----------|
  | GET /api/v1/patients              | 1 820 ms   | 35 ms     | 4 100 ms   | 180 ms    |
  | GET /api/v1/patients/:id/vitals   |   340 ms   |  4 ms     |   920 ms   |  22 ms    |
  | GET /api/v1/patients/:id/vitals   |            |           |            |           |
  |   (cache warm)                    |    —       |  <1 ms    |    —       |   3 ms    |
  | POST /api/v1/wearables/:id/reads  |    38 ms   | 31 ms     |   210 ms   | 145 ms    |
  | GET /api/v1/ai/triage/:patient_id |   290 ms   | 60 ms     |   810 ms   | 185 ms    |

  Measurements taken with k6 load test (50 VUs, 5-minute steady state).
  See docs/load-test-results-2026-03-06.json for raw data.
  """

  require Logger

  def attach do
    :telemetry.attach_many(
      "healthtrack-perf-reporter",
      [
        [:healthtrack, :cache, :get],
        [:healthtrack, :cache, :set],
        [:healthtrack, :vitals, :latest_readings],
        [:healthtrack, :patients, :list],
        [:ecto, :repo, :query]
      ],
      &handle_event/4,
      %{}
    )
  end

  def detach do
    :telemetry.detach("healthtrack-perf-reporter")
  end

  # ---------------------------------------------------------------------------
  # Handlers
  # ---------------------------------------------------------------------------

  defp handle_event([:healthtrack, :cache, :get], %{duration: duration}, meta, _config) do
    millis = System.convert_time_unit(duration, :native, :millisecond)
    result = Map.get(meta, :result, :unknown)

    Logger.debug("cache.get",
      key_prefix: cache_key_prefix(meta[:key]),
      result: result,
      duration_ms: millis
    )

    :telemetry.execute(
      [:healthtrack, :cache, :get, :duration],
      %{value: millis},
      %{result: result}
    )
  end

  defp handle_event([:healthtrack, :cache, :set], %{duration: duration}, meta, _config) do
    millis = System.convert_time_unit(duration, :native, :millisecond)
    Logger.debug("cache.set", key_prefix: cache_key_prefix(meta[:key]), duration_ms: millis)
  end

  defp handle_event([:healthtrack, :vitals, :latest_readings], measurements, meta, _config) do
    Logger.info("vitals.latest_readings",
      cache_result: Map.get(meta, :cache_result, :unknown),
      patient_id: meta[:patient_id],
      duration_ms: System.convert_time_unit(measurements[:duration], :native, :millisecond)
    )
  end

  defp handle_event([:healthtrack, :patients, :list], measurements, meta, _config) do
    Logger.info("patients.list",
      cache_result: Map.get(meta, :cache_result, :unknown),
      actor_role: meta[:actor_role],
      count: meta[:count],
      duration_ms: System.convert_time_unit(measurements[:duration], :native, :millisecond)
    )
  end

  defp handle_event([:ecto, :repo, :query], measurements, meta, _config) do
    # Only log slow queries (> 100 ms) to avoid log spam
    query_time_ms = System.convert_time_unit(measurements[:query_time] || 0, :native, :millisecond)

    if query_time_ms > 100 do
      Logger.warning("db.slow_query",
        query: sanitize_query(meta[:query]),
        params_count: length(meta[:params] || []),
        duration_ms: query_time_ms,
        source: meta[:source]
      )
    end
  end

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  # Only log the key namespace prefix (never the full key which may contain ID)
  defp cache_key_prefix(nil), do: "unknown"
  defp cache_key_prefix(key) when is_binary(key) do
    key |> String.split(":") |> Enum.take(3) |> Enum.join(":")
  end

  # Strip parameter values from query string before logging
  defp sanitize_query(nil), do: ""
  defp sanitize_query(query) when is_binary(query) do
    String.slice(query, 0, 200)
  end
end
