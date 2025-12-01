defmodule HealthtrackWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :healthtrack

  # The session will be stored in the cookie and signed,
  # this means its contents can be read but not tampered with.
  # Set :encryption_salt if you would also like to encrypt it.
  @session_options [
    store: :cookie,
    key: "_healthtrack_key",
    signing_salt: "htrack_signing",
    same_site: "Lax",
    secure: true
  ]

  socket "/socket", HealthtrackWeb.UserSocket,
    websocket: [timeout: 45_000, max_frame_size: 65_536],
    longpoll: false

  # Serve at "/" the static files from "priv/static" directory.
  # You should set gzip to true if you are running phx.digest
  # when deploying your static files in production.
  plug Plug.Static,
    at: "/",
    from: :healthtrack,
    gzip: false,
    only: HealthtrackWeb.static_paths()

  # Code reloading can be explicitly enabled under the
  # :code_reloader configuration of your endpoint.
  if code_reloading? do
    plug Phoenix.CodeReloader
    plug Phoenix.Ecto.CheckRepoStatus, otp_app: :healthtrack
  end

  plug Phoenix.LiveDashboard.RequestLogger,
    param_key: "request_logger",
    cookie_key: "request_logger"

  plug Plug.RequestId
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.MethodOverride
  plug Plug.Head
  plug Plug.Session, @session_options

  plug CORSPlug,
    origin: [
      "http://localhost:5173",
      "https://app.healthtrack.example.com"
    ],
    methods: ["GET", "POST", "PATCH", "DELETE", "OPTIONS"],
    headers: ["Authorization", "Content-Type", "X-Request-Id", "X-Healthtrack-Signature"],
    expose: ["X-Request-Id", "X-RateLimit-Limit", "X-RateLimit-Remaining", "X-RateLimit-Reset"]

  plug HealthtrackWeb.Router

  def static_paths, do: ~w(assets fonts images favicon.ico robots.txt)
end
