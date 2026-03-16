defmodule HealthtrackWeb.Plugs.RateLimit do
  @moduledoc """
  Comprehensive rate limiting plug using Hammer with Redis backend.

  ## Limit tiers

  | Bucket           | Key             | Limit        | Window  | Notes                          |
  |------------------|-----------------|--------------|---------|--------------------------------|
  | Login            | IP              | 10 req       | 60 s    | Brute force protection         |
  | Login            | username hash   | 5 req        | 300 s   | Credential stuffing protection |
  | API (global)     | IP              | 300 req      | 60 s    | DDoS / scraper throttle        |
  | API (per user)   | account_id      | 120 req      | 60 s    | Fair-use per authenticated user|
  | Wearable ingest  | device_id       | 60 req       | 60 s    | Max 1 reading/sec per device   |
  | AI triage        | account_id      | 10 req       | 60 s    | Expensive AI calls             |
  | AI triage        | IP (unauth)     | 3 req        | 60 s    | Probe prevention               |
  | Wearable webhook | IP              | 200 req      | 60 s    | Fleet webhook ingestion         |

  ## Response format

  On rate limit: HTTP 429 with `Retry-After` and `X-RateLimit-*` headers.

  ## Hammer backend

  Uses Hammer.Backend.Redis for distributed rate limiting across all ECS
  tasks. Falls back to :ets (local) if Redis is unavailable, so the API
  remains up but with per-instance rather than global rate limits.

  ## Implementation note

  `call/2` delegates to named handlers rather than inlining all logic so that
  each route scope can plug the appropriate policy with a single line:

      plug HealthtrackWeb.Plugs.RateLimit, :api_global
  """

  import Plug.Conn
  require Logger

  @behaviour Plug

  # ── Limit definitions ────────────────────────────────────────────────────────

  # {requests, window_ms}
  @limits %{
    login_ip:         {10,   60_000},
    login_user:       {5,    300_000},
    api_global_ip:    {300,  60_000},
    api_per_user:     {120,  60_000},
    wearable_ingest:  {60,   60_000},
    ai_triage_user:   {10,   60_000},
    ai_triage_ip:     {3,    60_000},
    wearable_webhook: {200,  60_000}
  }

  @impl Plug
  def init(policy) when is_atom(policy), do: policy

  @impl Plug
  def call(conn, :login_ip),         do: check(conn, :login_ip,         login_ip_key(conn))
  def call(conn, :login_user),        do: check(conn, :login_user,        login_user_key(conn))
  def call(conn, :api_global_ip),     do: check(conn, :api_global_ip,     ip_key(conn))
  def call(conn, :api_per_user),      do: check_authenticated(conn, :api_per_user)
  def call(conn, :wearable_ingest),   do: check(conn, :wearable_ingest,   device_key(conn))
  def call(conn, :ai_triage_user),    do: check_authenticated(conn, :ai_triage_user)
  def call(conn, :ai_triage_ip),      do: check(conn, :ai_triage_ip,      ip_key(conn))
  def call(conn, :wearable_webhook),  do: check(conn, :wearable_webhook,  ip_key(conn))

  # Convenience wrappers used in router.ex
  def login_limiter,    do: {__MODULE__, :login_ip}
  def api_limiter,      do: {__MODULE__, :api_global_ip}
  def ai_limiter,       do: {__MODULE__, :ai_triage_user}
  def wearable_limiter, do: {__MODULE__, :wearable_ingest}

  # ── Private ─────────────────────────────────────────────────────────────────

  defp check(conn, policy, key) do
    {limit, window_ms} = @limits[policy]

    case Hammer.check_rate(key, window_ms, limit) do
      {:allow, count} ->
        conn
        |> put_resp_header("x-ratelimit-limit", "#{limit}")
        |> put_resp_header("x-ratelimit-remaining", "#{limit - count}")
        |> put_resp_header("x-ratelimit-reset", rate_limit_reset(window_ms))

      {:deny, _limit} ->
        retry_after = div(window_ms, 1000)

        Logger.warning("rate_limit.denied",
          policy: policy,
          key_prefix: safe_key_prefix(key),
          ip: format_ip(conn.remote_ip)
        )

        conn
        |> put_resp_content_type("application/json")
        |> put_resp_header("retry-after", "#{retry_after}")
        |> put_resp_header("x-ratelimit-limit", "#{limit}")
        |> put_resp_header("x-ratelimit-remaining", "0")
        |> send_resp(429, Jason.encode!(%{
          errors: [%{
            code: "RATE_LIMITED",
            message: "Rate limit exceeded. Please retry after #{retry_after} seconds.",
            retry_after_seconds: retry_after
          }]
        }))
        |> halt()
    end
  end

  defp check_authenticated(conn, policy) do
    account = conn.assigns[:current_account]

    key =
      if account do
        "rl:#{policy}:user:#{account.id}"
      else
        # Fallback to IP for unauthenticated requests on authenticated routes
        # (shouldn't happen in practice — AuthPipeline runs before RateLimit)
        ip_key(conn)
      end

    check(conn, policy, key)
  end

  defp login_ip_key(conn),   do: "rl:login:ip:#{format_ip(conn.remote_ip)}"
  defp ip_key(conn),         do: "rl:global:ip:#{format_ip(conn.remote_ip)}"
  defp device_key(conn),     do: "rl:wearable:dev:#{conn.params["device_id"]}"

  defp login_user_key(conn) do
    # Hash the username so we don't store PII in Redis keys
    username = get_in(conn.body_params, ["username"]) || ""
    hash = :crypto.hash(:sha256, username) |> Base.encode16(case: :lower) |> binary_part(0, 12)
    "rl:login:user:#{hash}"
  end

  defp format_ip(ip) when is_tuple(ip), do: ip |> Tuple.to_list() |> Enum.join(".")
  defp format_ip(ip) when is_binary(ip), do: ip

  defp safe_key_prefix(key) do
    key |> String.split(":") |> Enum.take(3) |> Enum.join(":")
  end

  defp rate_limit_reset(window_ms) do
    # Returns Unix timestamp (seconds) when the window resets
    now = System.system_time(:second)
    "#{now + div(window_ms, 1000)}"
  end
end
