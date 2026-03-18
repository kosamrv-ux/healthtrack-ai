defmodule HealthtrackWeb.Plugs.SecurityHeaders do
  @moduledoc """
  Sets HTTP security response headers on every request.

  ## Headers applied

  | Header                      | Value                                           | Purpose                          |
  |-----------------------------|-------------------------------------------------|----------------------------------|
  | Strict-Transport-Security   | max-age=63072000; includeSubDomains; preload    | Force HTTPS for 2 years          |
  | X-Content-Type-Options      | nosniff                                         | Prevent MIME sniffing            |
  | X-Frame-Options             | DENY                                            | Clickjacking protection          |
  | X-XSS-Protection            | 0                                               | Disable legacy XSS filter (CSP)  |
  | Referrer-Policy             | strict-origin-when-cross-origin                 | Limit referrer leakage           |
  | Permissions-Policy          | (restrictive set)                               | Disable unused browser features  |
  | Content-Security-Policy     | (see @csp_policy)                               | XSS / injection mitigation       |
  | Cache-Control               | no-store                                        | Prevent PHI caching by proxies   |
  | X-Request-ID                | (already set by RequestLogger)                  | Correlation ID                   |

  ## CSP notes

  The HealthTrack API is JSON-only. The CSP is intentionally restrictive:
  `default-src 'none'` — there is no content to render, so there is no
  reason to allow any resource loading. Browsers should not interpret API
  responses as HTML.

  This is separate from the frontend CSP which is set at the CloudFront
  level (see infra/aws/cloudfront-distribution.json).

  ## Cache-Control

  All API responses set `Cache-Control: no-store, no-cache, must-revalidate`
  to prevent PHI from being stored by intermediate proxies or browser caches.
  Specific endpoints that serve non-PHI public data (e.g., /api/health) may
  override this in the controller.
  """

  import Plug.Conn

  @behaviour Plug

  @hsts "max-age=63072000; includeSubDomains; preload"

  @csp_policy [
    "default-src 'none'",
    "frame-ancestors 'none'",
    "form-action 'none'",
    "base-uri 'none'"
  ] |> Enum.join("; ")

  @permissions_policy [
    "camera=()",
    "microphone=()",
    "geolocation=()",
    "payment=()",
    "usb=()",
    "accelerometer=()",
    "gyroscope=()"
  ] |> Enum.join(", ")

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    conn
    |> put_resp_header("strict-transport-security", @hsts)
    |> put_resp_header("x-content-type-options", "nosniff")
    |> put_resp_header("x-frame-options", "DENY")
    |> put_resp_header("x-xss-protection", "0")
    |> put_resp_header("referrer-policy", "strict-origin-when-cross-origin")
    |> put_resp_header("permissions-policy", @permissions_policy)
    |> put_resp_header("content-security-policy", @csp_policy)
    |> put_resp_header("cache-control", "no-store, no-cache, must-revalidate")
    |> put_resp_header("pragma", "no-cache")
    |> delete_resp_header("x-powered-by")
    |> delete_resp_header("server")
  end
end

defmodule HealthtrackWeb.Plugs.CORS do
  @moduledoc """
  CORS plug with environment-specific origin allowlist.

  ## Allowed origins per environment

  | Environment | Origins                                                      |
  |-------------|--------------------------------------------------------------|
  | production  | https://app.healthtrack.ai                                   |
  | staging     | https://app.staging.healthtrack.ai                           |
  | dev         | http://localhost:5173 (Vite dev server)                      |

  Origins are loaded at startup from application config (set in runtime.exs
  from environment variables) and checked at request time.

  ## Preflight caching

  `Access-Control-Max-Age: 3600` tells browsers to cache preflight responses
  for 1 hour, reducing OPTIONS request overhead from the React SPA.

  ## Credentials

  `Access-Control-Allow-Credentials: true` is set because the SPA sends
  the `Authorization` header with each request (bearer token). This means
  origin must NEVER be `*`.
  """

  import Plug.Conn

  @behaviour Plug

  @allowed_methods "GET, POST, PUT, PATCH, DELETE, OPTIONS"
  @allowed_headers "Authorization, Content-Type, X-Request-ID, X-Healthtrack-Signature"
  @exposed_headers "X-Request-ID, X-RateLimit-Limit, X-RateLimit-Remaining, X-RateLimit-Reset"
  @max_age "3600"

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(%Plug.Conn{method: "OPTIONS"} = conn, _opts) do
    case check_origin(conn) do
      {:ok, origin} ->
        conn
        |> put_cors_headers(origin)
        |> send_resp(204, "")
        |> halt()

      :error ->
        conn
        |> send_resp(403, "")
        |> halt()
    end
  end

  def call(conn, _opts) do
    case check_origin(conn) do
      {:ok, origin} ->
        put_cors_headers(conn, origin)

      :error ->
        # Non-preflight cross-origin request from disallowed origin:
        # continue processing (the browser enforces CORS, not the server),
        # but don't set ACAO header — browser will block the response.
        conn
    end
  end

  # ---------------------------------------------------------------------------
  # Private
  # ---------------------------------------------------------------------------

  defp check_origin(conn) do
    allowed = allowed_origins()
    origin = conn |> get_req_header("origin") |> List.first()

    cond do
      is_nil(origin) ->
        # No Origin header — same-origin or non-browser client; allow
        {:ok, nil}

      origin in allowed ->
        {:ok, origin}

      true ->
        require Logger
        Logger.warning("cors.rejected_origin", origin: origin)
        :error
    end
  end

  defp put_cors_headers(conn, nil), do: conn

  defp put_cors_headers(conn, origin) do
    conn
    |> put_resp_header("access-control-allow-origin", origin)
    |> put_resp_header("access-control-allow-credentials", "true")
    |> put_resp_header("access-control-allow-methods", @allowed_methods)
    |> put_resp_header("access-control-allow-headers", @allowed_headers)
    |> put_resp_header("access-control-expose-headers", @exposed_headers)
    |> put_resp_header("access-control-max-age", @max_age)
    |> put_resp_header("vary", "Origin")
  end

  defp allowed_origins do
    Application.get_env(:healthtrack, :cors_allowed_origins, [
      "http://localhost:5173",  # Vite dev server
      "http://localhost:4000"   # Phoenix dev server
    ])
  end
end
