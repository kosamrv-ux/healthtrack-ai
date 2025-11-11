import Config

config :healthtrack,
  ecto_repos: [Healthtrack.Repo],
  generators: [timestamp_type: :utc_datetime_usec, binary_id: true]

# Configure the Phoenix endpoint
config :healthtrack, HealthtrackWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [json: HealthtrackWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Healthtrack.PubSub,
  live_view: [signing_salt: "htrack_lv_salt"]

# Configure Oban background jobs
config :healthtrack, Oban,
  repo: Healthtrack.Repo,
  plugins: [
    Oban.Plugins.Pruner,
    {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(30)},
    {Oban.Plugins.Stager, interval: 1_000}
  ],
  queues: [
    alerts: 20,         # alert evaluation and broadcasting
    notifications: 10,  # email, SMS, push notifications
    wearable_sync: 5,   # wearable device polling
    maintenance: 2      # housekeeping, report generation
  ]

# Guardian JWT configuration
config :healthtrack, Healthtrack.Guardian,
  issuer: "healthtrack",
  ttl: {15, :minutes},
  secret_key: {:system, "GUARDIAN_SECRET_KEY"}

# Cloak encryption
config :healthtrack, Healthtrack.Vault,
  ciphers: [
    default: {Cloak.Ciphers.AES.GCM, tag: "AES.GCM.V1", key: {:system, "ENCRYPTION_KEY"}}
  ]

# Telemetry
config :healthtrack, HealthtrackWeb.Telemetry,
  metrics_period: :timer.seconds(30)

# Logger
config :logger, :console,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id, :patient_id, :actor_id, :trace_id]

config :phoenix, :json_library, Jason

import_config "#{config_env()}.exs"
