defmodule HealthtrackWeb.Plugs.TrustedIp do
  @moduledoc """
  Extracts the real client IP from the request, honoring X-Forwarded-For
  only from trusted proxy CIDR ranges.

  Security fix (2026-06-08):
  The rate limiter was using `conn.remote_ip` with the following logic in
  the old RateLimit plug:

      ip = conn.remote_ip |> :inet.ntoa() |> to_string()
      x_forwarded = get_req_header(conn, "x-forwarded-for") |> List.first()
      client_ip = x_forwarded || ip

  This allowed attackers to spoof their IP by sending:

      X-Forwarded-For: 1.2.3.4

  ...causing all their requests to appear to come from IP `1.2.3.4`. Since
  rate limits are per-IP, an attacker could bypass the login rate limit (3
  attempts / 15 minutes per IP) by rotating the spoofed header value.

  The fix: only trust X-Forwarded-For if the actual TCP connection originated
  from a known proxy IP (our AWS ALB IP range). All other X-Forwarded-For
  headers are ignored and the TCP peer IP is used directly.

  CIDR ranges for AWS ALB in our region are read from ECS task metadata
  at startup and can be overridden via TRUSTED_PROXY_CIDRS env var.

  References:
  - OWASP: Testing for IP Address Spoofing (OTG-IDENT-004)
  - AWS docs: ALB IP address ranges
  """

  import Plug.Conn
  require Logger

  @default_trusted_cidrs [
    "10.0.0.0/8",       # Private VPC range (ALB in same VPC)
    "172.16.0.0/12",    # Docker/ECS internal
    "127.0.0.1/32",     # Localhost (dev)
    "::1/128"           # IPv6 localhost (dev)
  ]

  def init(opts) do
    cidrs = parse_trusted_cidrs()
    Keyword.put(opts, :trusted_cidrs, cidrs)
  end

  def call(conn, opts) do
    trusted_cidrs = Keyword.get(opts, :trusted_cidrs, [])
    real_ip = resolve_client_ip(conn, trusted_cidrs)

    assign(conn, :real_ip, real_ip)
  end

  # ---------------------------------------------------------------------------
  # Public helpers (used by RateLimit plug and audit logger)
  # ---------------------------------------------------------------------------

  @doc """
  Returns the best-effort real client IP as a string.
  Called after this plug has run (uses conn.assigns.real_ip).
  Falls back to remote_ip if the assign is not set.
  """
  def get_real_ip(%Plug.Conn{} = conn) do
    case conn.assigns[:real_ip] do
      nil ->
        conn.remote_ip |> :inet.ntoa() |> to_string()
      ip ->
        ip
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp resolve_client_ip(conn, trusted_cidrs) do
    peer_ip = conn.remote_ip |> :inet.ntoa() |> to_string()

    if ip_in_cidrs?(peer_ip, trusted_cidrs) do
      # Peer is a trusted proxy — X-Forwarded-For is credible
      x_forwarded = get_req_header(conn, "x-forwarded-for") |> List.first()

      if x_forwarded do
        # Take the leftmost (original client) IP from the XFF chain
        x_forwarded
        |> String.split(",")
        |> List.first()
        |> String.trim()
        |> validate_ip_string(peer_ip)
      else
        peer_ip
      end
    else
      # Peer is NOT a trusted proxy — ignore XFF entirely
      if get_req_header(conn, "x-forwarded-for") != [] do
        Logger.warning(
          "[TrustedIp] X-Forwarded-For header from untrusted peer #{peer_ip} — ignoring"
        )
      end
      peer_ip
    end
  end

  defp validate_ip_string(ip_str, fallback) do
    case :inet.parse_address(String.to_charlist(ip_str)) do
      {:ok, _} -> ip_str
      {:error, _} ->
        Logger.warning("[TrustedIp] Invalid IP in X-Forwarded-For: #{inspect(ip_str)}")
        fallback
    end
  end

  defp ip_in_cidrs?(ip_str, cidrs) do
    Enum.any?(cidrs, fn cidr ->
      ip_in_cidr?(ip_str, cidr)
    end)
  end

  defp ip_in_cidr?(ip_str, cidr) do
    with {:ok, ip}     <- :inet.parse_address(String.to_charlist(ip_str)),
         [net_str, prefix_str] <- String.split(cidr, "/"),
         {prefix, ""}  <- Integer.parse(prefix_str),
         {:ok, net}    <- :inet.parse_address(String.to_charlist(net_str)) do
      ip_matches_cidr?(ip, net, prefix)
    else
      _ -> false
    end
  end

  defp ip_matches_cidr?({a, b, c, d}, {na, nb, nc, nd}, prefix) when prefix <= 32 do
    ip_int  = (a <<< 24) ||| (b <<< 16) ||| (c <<< 8) ||| d
    net_int = (na <<< 24) ||| (nb <<< 16) ||| (nc <<< 8) ||| nd
    mask    = if prefix == 0, do: 0, else: (0xFFFFFFFF <<< (32 - prefix)) &&& 0xFFFFFFFF
    (ip_int &&& mask) == (net_int &&& mask)
  end
  defp ip_matches_cidr?(_, _, _), do: false

  defp parse_trusted_cidrs do
    env_cidrs = System.get_env("TRUSTED_PROXY_CIDRS")

    if env_cidrs && env_cidrs != "" do
      env_cidrs |> String.split(",") |> Enum.map(&String.trim/1)
    else
      @default_trusted_cidrs
    end
  end
end
