import Config

config :healthtrack, Healthtrack.Repo,
  url: System.get_env("DATABASE_URL", "ecto://healthtrack_test:healthtrack_test@localhost:5432/healthtrack_test"),
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

config :healthtrack, HealthtrackWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "ci_test_secret_key_base_minimum_64_chars_long_not_used_in_production_at_all!",
  server: false

config :healthtrack, Healthtrack.Guardian,
  secret_key: "ci_guardian_secret_key_for_testing_only"

config :healthtrack, Healthtrack.Vault,
  ciphers: [
    default: {Cloak.Ciphers.AES.GCM, tag: "AES.GCM.V1", key: Base.decode64!("Y3lNdGVzdGVuY3J5cHRpb25rZXkzMg==")}
  ]

# Use ETS for rate limiting in tests (no Redis required)
config :hammer,
  backend: {Hammer.Backend.ETS, [expiry_ms: 60_000 * 60, cleanup_rate_ms: 60_000]}

config :healthtrack, :redis_url, System.get_env("REDIS_URL", "redis://localhost:6379")

config :logger, level: :warning

# Speed up bcrypt in tests
config :bcrypt_elixir, :log_rounds, 1

# Use mock for AI service in tests
config :healthtrack, :ai_client, Healthtrack.AI.ClientMock

config :healthtrack, Oban, testing: :inline
