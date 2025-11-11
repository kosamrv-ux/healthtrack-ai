import Config

# Runtime config is evaluated at application startup, not at compile time.
# This is where environment variables are read in production.

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise "DATABASE_URL environment variable is not set"

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :healthtrack, Healthtrack.Repo,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    socket_options: maybe_ipv6,
    ssl: true,
    ssl_opts: [verify: :verify_none]

  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise "SECRET_KEY_BASE environment variable is not set"

  host = System.get_env("PHX_HOST") || raise "PHX_HOST environment variable is not set"
  port = String.to_integer(System.get_env("PHX_PORT") || "4000")

  config :healthtrack, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  config :healthtrack, HealthtrackWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}, port: port],
    secret_key_base: secret_key_base

  encryption_key =
    System.get_env("ENCRYPTION_KEY") ||
      raise "ENCRYPTION_KEY environment variable is not set"

  config :healthtrack, Healthtrack.Vault,
    ciphers: [
      default: {Cloak.Ciphers.AES.GCM, tag: "AES.GCM.V1", key: Base.decode64!(encryption_key)}
    ]

  guardian_secret =
    System.get_env("GUARDIAN_SECRET_KEY") ||
      raise "GUARDIAN_SECRET_KEY environment variable is not set"

  config :healthtrack, Healthtrack.Guardian,
    secret_key: guardian_secret

  redis_url =
    System.get_env("REDIS_URL") ||
      raise "REDIS_URL environment variable is not set"

  config :healthtrack, :redis_url, redis_url

  config :logger, level: :info
end
