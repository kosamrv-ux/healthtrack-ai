defmodule HealthtrackWeb.Plugs.AuthPipeline do
  @moduledoc """
  Guardian-based authentication plug pipeline.
  Extracts the JWT from the Authorization: Bearer header,
  verifies it, and assigns current_account to the connection.
  """

  use Guardian.Plug.Pipeline,
    otp_app: :healthtrack,
    module: Healthtrack.Guardian,
    error_handler: HealthtrackWeb.Plugs.AuthErrorHandler

  plug Guardian.Plug.VerifyHeader, claims: %{"typ" => "access"}
  plug Guardian.Plug.EnsureAuthenticated
  plug Guardian.Plug.LoadResource, allow_blank: false
  plug HealthtrackWeb.Plugs.AssignCurrentAccount
end

defmodule HealthtrackWeb.Plugs.AssignCurrentAccount do
  @moduledoc "Assigns the authenticated account to conn.assigns.current_account."

  import Plug.Conn
  alias Healthtrack.Guardian

  def init(opts), do: opts

  def call(conn, _opts) do
    account = Guardian.Plug.current_resource(conn)
    assign(conn, :current_account, account)
  end
end

defmodule HealthtrackWeb.Plugs.AuthErrorHandler do
  @moduledoc "Returns 401 JSON response when Guardian authentication fails."

  import Plug.Conn

  @behaviour Guardian.Plug.ErrorHandler

  @impl Guardian.Plug.ErrorHandler
  def auth_error(conn, {type, reason}, _opts) do
    message =
      case type do
        :unauthenticated -> "Authentication token is missing"
        :invalid_token -> "Authentication token is invalid or expired"
        _ -> "Authentication failed: #{inspect(reason)}"
      end

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(401, Jason.encode!(%{errors: [%{code: "UNAUTHORIZED", message: message}]}))
    |> halt()
  end
end

defmodule HealthtrackWeb.Plugs.RequireRole do
  @moduledoc "Halts with 403 if the current account's role is not in the allowed list."

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, roles: allowed_roles) do
    account = conn.assigns[:current_account]

    if account && account.role in allowed_roles do
      conn
    else
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(403, Jason.encode!(%{
        errors: [%{
          code: "FORBIDDEN",
          message: "This action requires one of the following roles: #{Enum.join(allowed_roles, ", ")}"
        }]
      }))
      |> halt()
    end
  end
end

defmodule HealthtrackWeb.Plugs.RateLimit do
  @moduledoc "Rate limiting plug using Hammer."

  import Plug.Conn

  @doc "Returns a plug that limits login attempts."
  def login_limiter do
    {__MODULE__, :check_login_rate, []}
  end

  def init(action), do: action

  def call(conn, :check_login_rate) do
    ip = conn.remote_ip |> Tuple.to_list() |> Enum.join(".")
    bucket = "login:#{ip}"

    case Hammer.check_rate(bucket, 60_000, 10) do
      {:allow, _count} ->
        conn

      {:deny, _limit} ->
        conn
        |> put_resp_content_type("application/json")
        |> put_resp_header("retry-after", "60")
        |> send_resp(429, Jason.encode!(%{
          errors: [%{code: "RATE_LIMITED", message: "Too many login attempts. Please try again in 1 minute."}]
        }))
        |> halt()
    end
  end
end

defmodule HealthtrackWeb.Plugs.WearableAuth do
  @moduledoc """
  Authenticates wearable webhook requests using HMAC-SHA256.
  The device signs the request body with the shared WEARABLE_WEBHOOK_SECRET.
  Expected header: X-Healthtrack-Signature: sha256=<hex_digest>
  """

  import Plug.Conn
  require Logger

  def init(opts), do: opts

  def call(conn, _opts) do
    with [signature_header] <- get_req_header(conn, "x-healthtrack-signature"),
         {:ok, body, conn} <- read_body(conn),
         true <- valid_signature?(body, signature_header) do
      conn
      |> assign(:raw_body, body)
    else
      _ ->
        Logger.warning("Wearable webhook signature validation failed",
          device_id: conn.params["device_id"],
          ip: conn.remote_ip |> Tuple.to_list() |> Enum.join(".")
        )

        conn
        |> put_resp_content_type("application/json")
        |> send_resp(401, Jason.encode!(%{
          errors: [%{code: "UNAUTHORIZED", message: "Invalid or missing webhook signature"}]
        }))
        |> halt()
    end
  end

  defp valid_signature?(body, "sha256=" <> provided_digest) do
    secret = Application.get_env(:healthtrack, :wearable_webhook_secret,
               System.get_env("WEARABLE_WEBHOOK_SECRET", "dev_secret"))

    expected_digest = :crypto.mac(:hmac, :sha256, secret, body) |> Base.encode16(case: :lower)
    Plug.Crypto.secure_compare(expected_digest, provided_digest)
  end

  defp valid_signature?(_body, _header), do: false
end

defmodule HealthtrackWeb.Plugs.RequestLogger do
  @moduledoc "Adds request metadata to the Logger metadata for structured logging."

  import Plug.Conn

  def init(opts), do: opts

  def call(conn, _opts) do
    request_id = get_resp_header(conn, "x-request-id") |> List.first() || generate_request_id()

    Logger.metadata(
      request_id: request_id,
      method: conn.method,
      path: conn.request_path
    )

    put_resp_header(conn, "x-request-id", request_id)
  end

  defp generate_request_id do
    :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
  end
end
