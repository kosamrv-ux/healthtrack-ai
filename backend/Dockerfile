# =============================================================================
# HealthTrack AI — Backend Dockerfile (Elixir/Phoenix)
# Multi-stage build: development → test → builder → production
# =============================================================================

# Shared base image
ARG ELIXIR_VERSION=1.16.2
ARG OTP_VERSION=26.2
ARG DEBIAN_VERSION=bullseye-20240904-slim

ARG BUILDER_IMAGE="hexpm/elixir:${ELIXIR_VERSION}-erlang-${OTP_VERSION}-debian-${DEBIAN_VERSION}"
ARG RUNNER_IMAGE="debian:${DEBIAN_VERSION}"

# ---------------------------------------------------------------------------
# Stage: development — used by docker-compose for local dev with hot reload
# ---------------------------------------------------------------------------
FROM ${BUILDER_IMAGE} AS development

WORKDIR /app

# Install OS dependencies for compilation and dev tools
RUN apt-get update -y && apt-get install -y \
    build-essential \
    git \
    curl \
    inotify-tools \
    && rm -rf /var/lib/apt/lists/*

# Install Hex and Rebar (package managers for Elixir/Erlang)
RUN mix local.hex --force && mix local.rebar --force

ENV MIX_ENV=dev

# Install dependencies (cached layer — only re-runs on mix.lock change)
COPY mix.exs mix.lock ./
RUN mix deps.get

# Copy application source
COPY . .

EXPOSE 4000

CMD ["mix", "phx.server"]

# ---------------------------------------------------------------------------
# Stage: builder — compiles production release
# ---------------------------------------------------------------------------
FROM ${BUILDER_IMAGE} AS builder

WORKDIR /app

RUN apt-get update -y && apt-get install -y build-essential git curl && \
    rm -rf /var/lib/apt/lists/*

RUN mix local.hex --force && mix local.rebar --force

ENV MIX_ENV=prod

# Fetch and compile dependencies
COPY mix.exs mix.lock ./
RUN mix deps.get --only $MIX_ENV
RUN mkdir config

# Copy config files
COPY config/config.exs config/${MIX_ENV}.exs config/
RUN mix deps.compile

# Compile and build release
COPY priv priv
COPY lib lib

RUN mix compile

# Copy runtime config
COPY config/runtime.exs config/

RUN mix release

# ---------------------------------------------------------------------------
# Stage: production runner — minimal image with only the compiled release
# ---------------------------------------------------------------------------
FROM ${RUNNER_IMAGE} AS production

WORKDIR /app

RUN apt-get update -y && apt-get install -y \
    libstdc++6 \
    openssl \
    libncurses5 \
    locales \
    curl \
    && rm -rf /var/lib/apt/lists/* \
    && sed -i '/en_US.UTF-8/s/^# //g' /etc/locale.gen \
    && locale-gen

ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# Create non-root user for running the app
RUN groupadd --gid 1001 healthtrack && \
    useradd --uid 1001 --gid healthtrack --shell /bin/bash --create-home healthtrack

COPY --from=builder --chown=healthtrack:healthtrack /app/_build/prod/rel/healthtrack ./

USER healthtrack

EXPOSE 4000

ENV HOME=/app

HEALTHCHECK --interval=30s --timeout=5s --start-period=15s --retries=3 \
    CMD curl -f http://localhost:4000/api/health || exit 1

CMD ["/app/bin/healthtrack", "start"]
