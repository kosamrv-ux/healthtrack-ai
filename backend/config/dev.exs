import Config

config :healthtrack, Healthtrack.Repo,
  url: System.get_env("DATABASE_URL", "ecto://healthtrack:healthtrack_dev_password@localhost:5432/healthtrack_dev"),
  pool_size: String.to_integer(System.get_env("POOL_SIZE", "10")),
  show_sensitive_data_on_connection_error: true

config :healthtrack, HealthtrackWeb.Endpoint,
  http: [ip: {0, 0, 0, 0}, port: String.to_integer(System.get_env("PHX_PORT", "4000"))],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: System.get_env("SECRET_KEY_BASE", "dev_secret_key_base_minimum_64_chars_long_!!_not_for_production"),
  watchers: []

config :healthtrack, :redis_url,
  System.get_env("REDIS_URL", "redis://:healthtrack_redis_dev@localhost:6379")

config :logger, level: :debug

config :phoenix, :stacktrace_depth, 20
config :phoenix, :plug_init_mode, :runtime

# Disable Hammer rate limiting in dev for easier testing
config :hammer,
  backend: {Hammer.Backend.ETS, [expiry_ms: 60_000 * 60 * 2, cleanup_rate_ms: 60_000 * 10]}
