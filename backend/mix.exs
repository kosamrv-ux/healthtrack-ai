defmodule Healthtrack.MixProject do
  use Mix.Project

  def project do
    [
      app: :healthtrack,
      version: "1.0.1",
      elixir: "~> 1.16",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps(),
      test_coverage: [tool: ExCoveralls],
      preferred_cli_env: [
        coveralls: :test,
        "coveralls.detail": :test,
        "coveralls.post": :test,
        "coveralls.html": :test,
        "test.watch": :test
      ],
      dialyzer: [
        plt_file: {:no_warn, "priv/plts/dialyzer.plt"},
        flags: [:error_handling, :missing_return, :underspecs]
      ]
    ]
  end

  def application do
    [
      mod: {Healthtrack.Application, []},
      extra_applications: [:logger, :runtime_tools, :os_mon]
    ]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      # Phoenix — 1.7.18: security fix for LiveView XSS (not applicable to
      # our JSON API, bumped to stay current with patch stream)
      {:phoenix, "~> 1.7.18"},
      {:phoenix_ecto, "~> 4.6"},
      # ecto_sql 3.12.1: fix for CONCURRENT index migration rollback in down/0
      {:ecto_sql, "~> 3.12.1"},
      {:postgrex, "~> 0.19"},
      {:phoenix_live_dashboard, "~> 0.8"},
      {:telemetry_metrics, "~> 1.0"},
      {:telemetry_poller, "~> 1.1"},
      {:jason, "~> 1.4"},
      {:dns_cluster, "~> 0.1"},
      {:bandit, "~> 1.5"},

      # Authentication
      # guardian 2.3.2: fix token verify edge case with exp claim rounding
      {:guardian, "~> 2.3.2"},
      {:bcrypt_elixir, "~> 3.1"},
      {:comeonin, "~> 5.4"},

      # Background jobs
      # oban 2.18.3: adds insert_all/2, fixes Lifeline crash on node network split
      {:oban, "~> 2.18.3"},

      # Redis
      # redix 1.5.2: TLS reconnect stability under ElastiCache AUTH ROTATE
      {:redix, "~> 1.5.2"},
      {:phoenix_pubsub_redis, "~> 3.0"},

      # HTTP client (for AI service calls)
      # req 0.5.6: retry options, better error messages, connect_options
      {:req, "~> 0.5.6"},

      # Rate limiting
      # hammer 7.0.1: fix Redis backend race condition on counter initialisation
      {:hammer, "~> 7.0.1"},
      {:hammer_backend_redis, "~> 7.0"},

      # PHI field-level encryption
      {:cloak_ecto, "~> 1.3"},
      {:cloak, "~> 1.1"},

      # Validation helpers
      {:vex, "~> 0.9"},

      # CORS
      {:cors_plug, "~> 3.0"},

      # Telemetry / observability
      # opentelemetry 1.5.0: improved batch export, configurable sampling
      {:opentelemetry, "~> 1.5.0"},
      {:opentelemetry_api, "~> 1.5.0"},
      {:opentelemetry_phoenix, "~> 2.0"},
      {:opentelemetry_ecto, "~> 1.2"},

      # Dev / test only
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      # sobelow 0.13.1: new checks for header injection and unsafe atom conversion
      {:sobelow, "~> 0.13.1", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:excoveralls, "~> 0.18", only: :test, runtime: false},
      {:mix_test_watch, "~> 1.2", only: [:dev, :test], runtime: false},
      {:ex_machina, "~> 2.8", only: :test},
      {:faker, "~> 0.18", only: :test},
      {:mox, "~> 1.1", only: :test},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "ecto.setup"],
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      test: ["ecto.create --quiet", "ecto.migrate --quiet", "test"]
    ]
  end
end
