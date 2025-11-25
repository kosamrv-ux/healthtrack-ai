#!/usr/bin/env bash
# =============================================================================
# HealthTrack AI — Development Environment Setup Script
# Run this once after cloning the repository.
# =============================================================================

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

log_info()    { echo -e "${CYAN}[INFO]${NC} $*"; }
log_success() { echo -e "${GREEN}[OK]${NC}   $*"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $*"; }

echo ""
echo "=============================================="
echo "  HealthTrack AI — Development Setup"
echo "=============================================="
echo ""

# ---------------------------------------------------------------------------
# Check prerequisites
# ---------------------------------------------------------------------------

log_info "Checking prerequisites..."

check_command() {
  if command -v "$1" &>/dev/null; then
    log_success "$1 found: $(command -v "$1")"
    return 0
  else
    log_error "$1 not found. Please install it and re-run this script."
    return 1
  fi
}

MISSING_DEPS=0

check_command docker    || MISSING_DEPS=1
check_command "docker compose" || check_command docker-compose || MISSING_DEPS=1
check_command git      || MISSING_DEPS=1
check_command make     || MISSING_DEPS=1

if [[ $MISSING_DEPS -ne 0 ]]; then
  log_error "One or more required tools are missing. Please install them and retry."
  exit 1
fi

# Check Docker is running
if ! docker info &>/dev/null; then
  log_error "Docker daemon is not running. Please start Docker and retry."
  exit 1
fi

log_success "All prerequisites satisfied."
echo ""

# ---------------------------------------------------------------------------
# Environment file
# ---------------------------------------------------------------------------

if [[ -f .env ]]; then
  log_warn ".env file already exists. Skipping copy."
else
  log_info "Creating .env from .env.example..."
  cp .env.example .env
  log_success ".env created. Review and update it before proceeding."
fi

echo ""

# ---------------------------------------------------------------------------
# Build Docker images
# ---------------------------------------------------------------------------

log_info "Building Docker images (this may take several minutes on first run)..."
docker compose build --no-cache 2>&1 | tail -20
log_success "Docker images built."
echo ""

# ---------------------------------------------------------------------------
# Start database and cache first
# ---------------------------------------------------------------------------

log_info "Starting database and cache services..."
docker compose up -d db cache
log_info "Waiting for services to be healthy..."
sleep 8

# Verify db is up
MAX_RETRIES=20
RETRY=0
until docker compose exec db pg_isready -U healthtrack -d healthtrack_dev &>/dev/null; do
  RETRY=$((RETRY + 1))
  if [[ $RETRY -ge $MAX_RETRIES ]]; then
    log_error "Database did not become healthy in time. Check 'docker compose logs db'."
    exit 1
  fi
  log_info "Waiting for PostgreSQL... (attempt $RETRY/$MAX_RETRIES)"
  sleep 3
done

log_success "PostgreSQL is ready."

# Verify Redis is up
until docker compose exec cache redis-cli -a healthtrack_redis_dev ping &>/dev/null; do
  log_info "Waiting for Redis..."
  sleep 2
done
log_success "Redis is ready."
echo ""

# ---------------------------------------------------------------------------
# Database setup
# ---------------------------------------------------------------------------

log_info "Creating database..."
docker compose run --rm backend mix ecto.create || log_warn "Database may already exist."

log_info "Running migrations..."
docker compose run --rm backend mix ecto.migrate
log_success "Migrations complete."

log_info "Seeding development data..."
docker compose run --rm backend mix run priv/repo/seeds.exs
log_success "Database seeded."
echo ""

# ---------------------------------------------------------------------------
# Stop services (user will start them with make dev)
# ---------------------------------------------------------------------------

docker compose down
log_success "Setup complete. Services stopped."

echo ""
echo "=============================================="
echo -e "  ${GREEN}HealthTrack AI setup successful!${NC}"
echo "=============================================="
echo ""
echo "  Start the full stack:   make dev"
echo "  Frontend only:          http://localhost:5173"
echo "  Backend API:            http://localhost:4000"
echo "  API health:             http://localhost:4000/api/health"
echo ""
echo "  Dev credentials:"
echo "    Doctor:  dr.chen@healthtrack.dev / Doctor!Secure2025"
echo "    Admin:   admin@healthtrack.dev / Admin!Secure2025"
echo ""
