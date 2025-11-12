defmodule Healthtrack.Cache do
  @moduledoc """
  Redis client wrapper using Redix.

  Provides a supervised connection pool and helper functions for common
  cache operations. All keys follow the namespace convention documented
  in ADR-003.

  Important: PHI must NEVER be stored in Redis. Keys contain only opaque
  UUIDs; values contain non-PHI metadata or serialized structs without
  identifying fields.
  """

  use Supervisor

  require Logger

  @pool_name :healthtrack_redis_pool
  @pool_size 5

  def start_link(init_arg) do
    Supervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
  end

  @impl true
  def init(_init_arg) do
    redis_url = Application.get_env(:healthtrack, :redis_url, "redis://localhost:6379")

    children =
      Enum.map(0..(@pool_size - 1), fn i ->
        Supervisor.child_spec(
          {Redix, {redis_url, [name: connection_name(i)]}},
          id: {Redix, i}
        )
      end)

    Supervisor.init(children, strategy: :one_for_one)
  end

  # ---------------------------------------------------------------------------
  # Public API
  # ---------------------------------------------------------------------------

  @doc "Get a cached value by key. Returns {:ok, value | nil} or {:error, reason}."
  def get(key) do
    command(["GET", key])
  end

  @doc "Set a key with an optional TTL in seconds."
  def set(key, value, ttl_seconds \\ nil) do
    cmd =
      if ttl_seconds do
        ["SET", key, value, "EX", ttl_seconds]
      else
        ["SET", key, value]
      end

    command(cmd)
  end

  @doc "Delete a key."
  def delete(key) do
    command(["DEL", key])
  end

  @doc "Publish a message to a Redis pub/sub channel."
  def publish(channel, message) do
    command(["PUBLISH", channel, message])
  end

  @doc "Increment a counter (used by Hammer rate limiter)."
  def incr(key) do
    command(["INCR", key])
  end

  @doc "Check if a key exists."
  def exists?(key) do
    case command(["EXISTS", key]) do
      {:ok, 1} -> true
      _ -> false
    end
  end

  @doc "Get a JSON-encoded value and decode it."
  def get_json(key) do
    case get(key) do
      {:ok, nil} -> {:ok, nil}
      {:ok, json} -> Jason.decode(json)
      {:error, _} = err -> err
    end
  end

  @doc "JSON-encode a value and store it."
  def set_json(key, value, ttl_seconds \\ nil) do
    case Jason.encode(value) do
      {:ok, json} -> set(key, json, ttl_seconds)
      {:error, _} = err -> err
    end
  end

  # ---------------------------------------------------------------------------
  # Key builders (centralized to avoid key naming drift)
  # ---------------------------------------------------------------------------

  def session_key(token_hash), do: "sessions:#{token_hash}"
  def ai_triage_key(patient_id), do: "ai:triage:#{patient_id}"
  def device_status_key(device_id), do: "device:#{device_id}:status"
  def patient_channel(patient_id), do: "patient:#{patient_id}:vitals"

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp command(cmd) do
    conn = connection_name(:rand.uniform(@pool_size) - 1)

    Redix.command(conn, cmd)
  rescue
    e ->
      Logger.error("Redis command failed", error: inspect(e), command: hd(cmd))
      {:error, :redis_unavailable}
  end

  defp connection_name(i), do: :"#{@pool_name}_#{i}"
end
