defmodule Healthtrack.Cache.QueryCache do
  @moduledoc """
  High-level query result caching built on top of Healthtrack.Cache (Redis).

  ## Cache Key Taxonomy

    - `v1:patient:{id}:latest_vitals`          — latest vitals per sign, TTL 30 s
    - `v1:patient:{id}:context`                — 48 h clinical context for AI triage, TTL 60 s
    - `v1:patient:{id}:med_list`               — active medication list, TTL 120 s
    - `v1:alerts:unack:{patient_id}`           — unacknowledged alert count, TTL 15 s
    - `v1:patients:list:{actor_role}:{hash}`   — paginated patient list result, TTL 10 s

  All TTLs are intentionally short: this is a clinical system where staleness
  has patient-safety implications. The cache trades a modest DB load reduction
  for near-realtime accuracy.

  ## PHI Handling

  Values MUST NOT contain PHI. Patient names, MRNs, DOBs, and addresses are
  excluded from cached values. Only clinical measurements and opaque UUIDs are
  stored. See ADR-003 for the full policy.
  """

  alias Healthtrack.Cache
  require Logger

  @ttl_latest_vitals 30
  @ttl_patient_context 60
  @ttl_med_list 120
  @ttl_alert_count 15
  @ttl_patient_list 10

  # ---------------------------------------------------------------------------
  # Latest vitals
  # ---------------------------------------------------------------------------

  @doc """
  Fetch latest vitals for `patient_id`, falling through to `fallback/0` on miss.

  ## Example

      {:ok, vitals} = QueryCache.get_or_fetch_latest_vitals(patient_id, fn ->
        Vitals.get_latest_readings(patient_id)
      end)
  """
  @spec get_or_fetch_latest_vitals(Ecto.UUID.t(), (-> {:ok, map()})) ::
          {:ok, map()} | {:error, term()}
  def get_or_fetch_latest_vitals(patient_id, fallback) do
    key = latest_vitals_key(patient_id)
    fetch_or_set(key, @ttl_latest_vitals, fallback)
  end

  @doc "Invalidate latest vitals cache after a new reading is ingested."
  def invalidate_latest_vitals(patient_id) do
    key = latest_vitals_key(patient_id)

    case Cache.delete(key) do
      {:ok, _} ->
        Logger.debug("cache.invalidate", key: key)
        :ok

      {:error, reason} ->
        Logger.warning("cache.invalidate_failed", key: key, reason: inspect(reason))
        :ok
    end
  end

  # ---------------------------------------------------------------------------
  # Patient clinical context (AI triage)
  # ---------------------------------------------------------------------------

  @doc """
  Fetch the 48 h clinical context blob used by the AI triage service.
  Caches for 60 s — enough to de-duplicate burst triage requests while
  keeping clinical data recent.
  """
  @spec get_or_fetch_patient_context(Ecto.UUID.t(), (-> {:ok, map()})) ::
          {:ok, map()} | {:error, term()}
  def get_or_fetch_patient_context(patient_id, fallback) do
    key = patient_context_key(patient_id)
    fetch_or_set(key, @ttl_patient_context, fallback)
  end

  def invalidate_patient_context(patient_id) do
    Cache.delete(patient_context_key(patient_id))
  end

  # ---------------------------------------------------------------------------
  # Medication list
  # ---------------------------------------------------------------------------

  @spec get_or_fetch_med_list(Ecto.UUID.t(), (-> {:ok, list()})) ::
          {:ok, list()} | {:error, term()}
  def get_or_fetch_med_list(patient_id, fallback) do
    key = med_list_key(patient_id)
    fetch_or_set(key, @ttl_med_list, fallback)
  end

  def invalidate_med_list(patient_id) do
    Cache.delete(med_list_key(patient_id))
  end

  # ---------------------------------------------------------------------------
  # Unacknowledged alert count
  # ---------------------------------------------------------------------------

  @spec get_or_fetch_alert_count(Ecto.UUID.t(), (-> {:ok, non_neg_integer()})) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def get_or_fetch_alert_count(patient_id, fallback) do
    key = alert_count_key(patient_id)
    fetch_or_set(key, @ttl_alert_count, fallback)
  end

  def invalidate_alert_count(patient_id) do
    Cache.delete(alert_count_key(patient_id))
  end

  # ---------------------------------------------------------------------------
  # Paginated patient list
  # ---------------------------------------------------------------------------

  @doc """
  Cache a paginated patient list result keyed on actor role + filter params hash.
  TTL is intentionally very short (10 s) to avoid serving stale admit/discharge
  events to clinicians.
  """
  @spec get_or_fetch_patient_list(String.t(), map(), (-> {:ok, map()})) ::
          {:ok, map()} | {:error, term()}
  def get_or_fetch_patient_list(actor_role, filter_params, fallback) do
    hash = :crypto.hash(:sha256, :erlang.term_to_binary(filter_params))
           |> Base.encode16(case: :lower)
           |> binary_part(0, 12)

    key = "v1:patients:list:#{actor_role}:#{hash}"
    fetch_or_set(key, @ttl_patient_list, fallback)
  end

  # ---------------------------------------------------------------------------
  # Private helpers
  # ---------------------------------------------------------------------------

  defp fetch_or_set(key, ttl, fallback) do
    case Cache.get_json(key) do
      {:ok, nil} ->
        cache_miss(key, ttl, fallback)

      {:ok, value} ->
        Logger.debug("cache.hit", key: key)
        {:ok, value}

      {:error, :redis_unavailable} ->
        Logger.warning("cache.redis_unavailable, falling through to DB", key: key)
        fallback.()

      {:error, reason} ->
        Logger.warning("cache.get_error", key: key, reason: inspect(reason))
        fallback.()
    end
  end

  defp cache_miss(key, ttl, fallback) do
    Logger.debug("cache.miss", key: key)

    case fallback.() do
      {:ok, value} ->
        # Best-effort write — don't fail the request on Redis write error
        case Cache.set_json(key, value, ttl) do
          {:ok, _} -> :ok
          {:error, reason} ->
            Logger.warning("cache.set_error", key: key, reason: inspect(reason))
        end

        {:ok, value}

      other ->
        other
    end
  end

  defp latest_vitals_key(patient_id), do: "v1:patient:#{patient_id}:latest_vitals"
  defp patient_context_key(patient_id), do: "v1:patient:#{patient_id}:context"
  defp med_list_key(patient_id), do: "v1:patient:#{patient_id}:med_list"
  defp alert_count_key(patient_id), do: "v1:alerts:unack:#{patient_id}"
end
