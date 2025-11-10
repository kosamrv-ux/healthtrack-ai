.PHONY: help dev dev-tools down build test lint migrate seed setup logs clean \
        backend-test frontend-test backend-lint frontend-lint format \
        db-create db-drop db-reset shell-backend shell-db prune

# Default target
.DEFAULT_GOAL := help

# Colors for terminal output
CYAN  := \033[0;36m
GREEN := \033[0;32m
YELLOW := \033[0;33m
RESET := \033[0m

##@ General

help: ## Show this help message
	@echo ""
	@echo "  HealthTrack AI — Development Commands"
	@echo ""
	@awk 'BEGIN {FS = ":.*##"; printf ""} /^[a-zA-Z0-9_-]+:.*?##/ { printf "  $(CYAN)%-20s$(RESET) %s\n", $$1, $$2 } /^##@/ { printf "\n  $(GREEN)%s$(RESET)\n", substr($$0, 5) }' $(MAKEFILE_LIST)
	@echo ""

##@ Development

dev: ## Start all core services and tail logs
	@echo "$(GREEN)Starting HealthTrack AI dev stack...$(RESET)"
	docker compose up --build

dev-d: ## Start all core services in background (detached)
	@echo "$(GREEN)Starting HealthTrack AI dev stack (detached)...$(RESET)"
	docker compose up --build -d
	@echo "$(CYAN)Services running. Use 'make logs' to tail logs.$(RESET)"

dev-tools: ## Start all services including admin tools (Adminer, Redis Commander)
	@echo "$(GREEN)Starting with dev tools (Adminer, Redis Commander)...$(RESET)"
	docker compose --profile tools up --build -d

down: ## Stop all services
	docker compose down

down-v: ## Stop all services and remove volumes (full reset)
	@echo "$(YELLOW)WARNING: This will delete all local data including the database.$(RESET)"
	@read -p "Are you sure? [y/N] " confirm && [ "$$confirm" = "y" ] || exit 1
	docker compose down -v

build: ## Build all Docker images
	docker compose build --no-cache

logs: ## Tail logs for all services
	docker compose logs -f

logs-backend: ## Tail backend logs only
	docker compose logs -f backend

logs-frontend: ## Tail frontend logs only
	docker compose logs -f frontend

logs-ai: ## Tail AI service logs only
	docker compose logs -f ai-service

##@ Database

migrate: ## Run database migrations
	@echo "$(CYAN)Running migrations...$(RESET)"
	docker compose exec backend mix ecto.migrate

rollback: ## Roll back the last migration
	docker compose exec backend mix ecto.rollback

db-create: ## Create the database
	docker compose exec backend mix ecto.create

db-drop: ## Drop the database (DESTRUCTIVE)
	@echo "$(YELLOW)WARNING: This will drop the database.$(RESET)"
	@read -p "Are you sure? [y/N] " confirm && [ "$$confirm" = "y" ] || exit 1
	docker compose exec backend mix ecto.drop

db-reset: ## Drop, recreate, migrate, and seed the database
	@echo "$(YELLOW)Resetting database...$(RESET)"
	docker compose exec backend mix ecto.reset
	$(MAKE) seed

db-status: ## Show migration status
	docker compose exec backend mix ecto.migrations

seed: ## Seed the database with development data
	@echo "$(CYAN)Seeding database...$(RESET)"
	docker compose exec backend mix run priv/repo/seeds.exs

##@ Testing

test: backend-test frontend-test ## Run all tests (backend + frontend)

backend-test: ## Run Elixir/Phoenix tests
	@echo "$(CYAN)Running backend tests...$(RESET)"
	docker compose exec -e MIX_ENV=test backend mix test --color

backend-test-watch: ## Run backend tests in watch mode
	docker compose exec -e MIX_ENV=test backend mix test.watch

frontend-test: ## Run React/TypeScript tests
	@echo "$(CYAN)Running frontend tests...$(RESET)"
	docker compose exec frontend npm run test -- --run

frontend-test-watch: ## Run frontend tests in watch mode
	docker compose exec frontend npm run test

ai-test: ## Run Python AI service tests
	@echo "$(CYAN)Running AI service tests...$(RESET)"
	docker compose exec ai-service python -m pytest tests/ -v

##@ Code Quality

lint: backend-lint frontend-lint ## Run all linters

backend-lint: ## Run Elixir linters (Credo + format check)
	@echo "$(CYAN)Running backend linters...$(RESET)"
	docker compose exec backend mix format --check-formatted
	docker compose exec backend mix credo --strict

frontend-lint: ## Run TypeScript/React linters (ESLint + type check)
	@echo "$(CYAN)Running frontend linters...$(RESET)"
	docker compose exec frontend npm run lint
	docker compose exec frontend npm run typecheck

format: ## Auto-format all code
	@echo "$(CYAN)Formatting backend (Elixir)...$(RESET)"
	docker compose exec backend mix format
	@echo "$(CYAN)Formatting frontend (Prettier)...$(RESET)"
	docker compose exec frontend npm run format
	@echo "$(CYAN)Formatting AI service (ruff)...$(RESET)"
	docker compose exec ai-service ruff format app/ tests/

##@ Utilities

shell-backend: ## Open an iex shell in the backend container
	docker compose exec backend iex -S mix

shell-db: ## Open a psql shell in the database container
	docker compose exec db psql -U healthtrack -d healthtrack_dev

shell-redis: ## Open a redis-cli shell
	docker compose exec cache redis-cli -a healthtrack_redis_dev

shell-frontend: ## Open a shell in the frontend container
	docker compose exec frontend sh

generate-secret: ## Generate a Phoenix secret key base value
	docker compose exec backend mix phx.gen.secret

ps: ## Show running containers and their status
	docker compose ps

prune: ## Remove stopped containers and dangling images
	docker system prune -f

##@ Setup

setup: ## First-time setup: copy .env.example, build, migrate, seed
	@echo "$(GREEN)Setting up HealthTrack AI development environment...$(RESET)"
	@if [ ! -f .env ]; then \
		echo "$(CYAN)Copying .env.example to .env...$(RESET)"; \
		cp .env.example .env; \
		echo "$(YELLOW)Please review and update .env before proceeding.$(RESET)"; \
	else \
		echo "$(CYAN).env already exists, skipping copy.$(RESET)"; \
	fi
	@echo "$(CYAN)Building Docker images...$(RESET)"
	docker compose build
	@echo "$(CYAN)Starting services...$(RESET)"
	docker compose up -d db cache
	@echo "$(CYAN)Waiting for database to be ready...$(RESET)"
	sleep 5
	$(MAKE) db-create
	$(MAKE) migrate
	$(MAKE) seed
	docker compose down
	@echo ""
	@echo "$(GREEN)Setup complete! Run 'make dev' to start the full stack.$(RESET)"
	@echo "  Frontend: http://localhost:5173"
	@echo "  Backend:  http://localhost:4000"
	@echo "  API docs: http://localhost:4000/api/v1/health"
