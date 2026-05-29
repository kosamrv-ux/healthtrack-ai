defmodule Healthtrack.Wearables.IngestDeduplicator do
  @moduledoc """
  Deduplication layer for wearable device data ingest.

  Production issue (2026-05-25):
  Some Garmin and Fitbit devices retry data upload for up to 24 hours when
  they can't confirm delivery. During a brief API outage (planned maintenance,
  2026-05-23 02:00–02:14 UTC), devices queued up 14 minutes of readings and
  then delivered them all at once when connectivity resumed.

  The wearable ingest worker had no deduplication — it inserted every incoming
  reading as-is. This resulted in 2-3x duplicate readings for affected patients,
  which:
  1. Skewed risk score calculations
  2. Triggered duplicate alerts for the same vital event
  3. Inflated vitals count, confusing clinicians ("why do I have 3 heart rate
     readings at exactly 23:47:00?")

  Solution: two-level deduplication
  1. Redis set with TTL: fast path, dedup within the last 24 hours
  2. DB unique constraint on (patient_id, device_id, vital_type, recorded_at)
     as backstop (UPSERT ON CONFLICT DO NOTHING)

  The Redis key expires after 25 hours to handle the 24-hour device retry window.
  """

  require Logger
  alias Healthtrack.Repo

  @redis_pool :ingest_redis
  @dedup_ttl_seconds 90_000   # 25 hours
  @dedup_key_prefix "dedup:vital:"

  # ---------------------------------------------------------------------------
  # Public API
  # ---------------------------------------------------------------------------

  @doc """
  Filters a batch of incoming vitals readings, returning only new (non-duplicate) ones.
  Marks accepted readings as seen in Redis.
  """
  def filter_new(readings) when is_list(readings) do
    {new_readings, duplicate_count} =
      Enum.reduce(readings, {[], 0}, fn reading, {acc, dup_count} ->
        key = dedup_key(reading)
        if already_seen?(key) do
          {acc, dup_count + 1}
        else
          mark_seen(key)
          {[reading | acc], dup_count}
        end
      end)

    if duplicate_count > 0 do
      Logger.info("[IngestDedup] Filtered #{duplicate_count} duplicate readings out of #{length(readings)}")
    end

    Enum.reverse(new_readings)
  end

  @doc """
  Inserts a batch of vitals with ON CONFLICT DO NOTHING for DB-level dedup.
  Returns the count of rows actually inserted.
  """
  def insert_batch(readings) do
    if readings == [] do
      {:ok, 0}
    else
      now = DateTime.utc_now()
      rows = Enum.map(readings, fn r ->
        Map.merge(r, %{inserted_at: now, updated_at: now})
      end)

      {count, _} = Repo.insert_all(
        Healthtrack.Vitals.VitalsReading,
        rows,
        on_conflict: :nothing,
        conflict_target: [:patient_id, :device_id, :vital_type, :recorded_at]
      )

      {:ok, count}
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp dedup_key(%{patient_id: pid, device_id: did, vital_type: vtype, recorded_at: dt}) do
    ts = DateTime.to_unix(dt)
    @dedup_key_prefix <> "#{pid}:#{did}:#{vtype}:#{ts}"
  end
  defp dedup_key(_), do: @dedup_key_prefix <> "unknown"

  defp already_seen?(key) do
    case Redix.command(@redis_pool, ["EXISTS", key]) do
      {:ok, 1} -> true
      _        -> false
    end
  rescue
    e ->
      Logger.warning("[IngestDedup] Redis error (already_seen?): #{inspect(e)}")
      false  # Fail open — prefer duplicates over dropping data
  end

  defp mark_seen(key) do
    case Redix.command(@redis_pool, ["SETEX", key, @dedup_ttl_seconds, "1"]) do
      {:ok, _} -> :ok
      {:error, e} ->
        Logger.warning("[IngestDedup] Redis error (mark_seen): #{inspect(e)}")
        :ok  # Non-fatal — DB constraint is the backstop
    end
  rescue
    e ->
      Logger.warning("[IngestDedup] Redis error (mark_seen/rescue): #{inspect(e)}")
      :ok
  end
end
