# HealthTrack AI

![CI](https://github.com/kosamrv-ux/healthtrack-ai/workflows/CI/badge.svg)
![License](https://img.shields.io/badge/license-MIT-blue.svg)
![Elixir](https://img.shields.io/badge/Elixir-1.16-purple.svg)
![Phoenix](https://img.shields.io/badge/Phoenix-1.7-orange.svg)
![React](https://img.shields.io/badge/React-18-blue.svg)
![HIPAA](https://img.shields.io/badge/HIPAA-Compliant%20Architecture-green.svg)

**HealthTrack AI** is a real-time patient monitoring SaaS platform that gives clinical teams a unified view of patient vitals, medication adherence, and AI-driven health insights — all in a HIPAA-compliant cloud architecture.

---

## Features

- **Real-time vitals monitoring** — ingest readings from wearables and medical devices via WebSocket channels; alert clinical staff within seconds of a threshold breach
- **Medication adherence tracking** — schedule reminders, log doses, and surface missed-dose patterns for care coordinators
- **Doctor dashboards** — role-gated views with trend charts, alert queues, and patient timelines
- **Wearable integrations** — plug-in adapters for Apple Health, Fitbit, Withings, and Garmin via OAuth 2.0 + webhook ingest
- **AI health assistant** — Python FastAPI microservice backed by a fine-tuned clinical NLP model; surfaces triage suggestions without replacing clinical judgment
- **Audit logging** — immutable event log per HIPAA § 164.312(b); every PHI access is recorded with actor, timestamp, and action
- **HIPAA-compliant architecture** — encryption at rest (RDS + EBS), TLS 1.3 in transit, VPC isolation, KMS-managed keys, BAA-ready AWS deployment

---

## Architecture Overview

```
                        ┌──────────────────────────────────────────┐
                        │              CloudFront + S3              │
                        │           (React SPA static assets)       │
                        └───────────────────┬──────────────────────┘
                                            │ HTTPS
                        ┌───────────────────▼──────────────────────┐
                        │            AWS Application LB             │
                        └───────────────────┬──────────────────────┘
                                            │
              ┌─────────────────────────────▼──────────────────────────────┐
              │                   ECS Fargate Cluster                       │
              │                                                              │
              │   ┌─────────────────────────┐  ┌────────────────────────┐  │
              │   │  Phoenix API (Elixir)    │  │  AI Service (Python)   │  │
              │   │  - REST API (v1)         │  │  - FastAPI             │  │
              │   │  - Phoenix Channels      │  │  - Clinical NLP        │  │
              │   │  - Oban background jobs  │  │  - Inference endpoint  │  │
              │   └──────────┬──────────────┘  └────────────────────────┘  │
              └──────────────┼─────────────────────────────────────────────┘
                             │
              ┌──────────────┼─────────────────────┐
              │              │                      │
  ┌───────────▼──────┐  ┌───▼──────────┐  ┌───────▼────────┐
  │  RDS PostgreSQL  │  │ ElastiCache  │  │   CloudWatch   │
  │  (Primary data   │  │    Redis 7   │  │  (Logs/Alarms) │
  │   store, audit   │  │ (Pub/Sub,    │  └────────────────┘
  │   log, HIPAA)    │  │  sessions,   │
  └──────────────────┘  │  job queues) │
                        └──────────────┘

  Wearable Devices ──► Webhook Ingest ──► Phoenix Channels ──► Browser WS
```

### Data Flow

1. **Vitals ingest** — wearable device POSTs to `/api/v1/wearables/:device_id/readings` → validated → inserted into `vitals_readings` → alert rules evaluated via Oban job → if threshold breached, Redis pub/sub broadcasts to open Phoenix Channel subscriptions → doctor browser receives real-time push
2. **Medication reminder** — Oban scheduled job fires at reminder time → sends push notification / SMS → patient logs adherence via mobile app → `medication_logs` updated
3. **AI triage** — doctor requests AI summary → Phoenix calls AI service gRPC endpoint → response cached in Redis for 5 minutes → returned to browser

---

## Tech Stack

| Layer | Technology |
|---|---|
| Backend API | Elixir 1.16 + Phoenix 1.7 (API mode) |
| Real-time | Phoenix Channels + Redis pub/sub |
| Background jobs | Oban 2.17 |
| Frontend | React 18 + TypeScript + Vite 5 |
| Data fetching | TanStack Query v5 |
| Charts | Recharts 2.x |
| Primary DB | PostgreSQL 15 (RDS) |
| Cache / Pub-Sub | Redis 7 (ElastiCache) |
| Auth | Guardian JWT + bcrypt |
| AI Service | Python 3.11 + FastAPI + Transformers |
| Infrastructure | AWS ECS Fargate, CloudFront, S3, ECR |

---

## Local Development Setup

### Prerequisites

- Docker 24+ and Docker Compose v2
- `make` (GNU Make)
- (Optional, for native dev) Elixir 1.16, Node 20, Python 3.11

### Quick Start

```bash
# 1. Clone and enter the repo
git clone https://github.com/kosamrv-ux/healthtrack-ai.git
cd healthtrack-ai

# 2. Copy environment config
cp .env.example .env
# Edit .env and fill in required values (see Environment Variables section)

# 3. Start all services
make dev

# 4. Run database migrations and seed data
make migrate
make seed

# 5. Open the app
open http://localhost:5173   # Frontend (Vite dev server)
open http://localhost:4000   # Backend API (Phoenix)
```

### Docker Compose Services

```bash
# Start all services in foreground
docker compose up

# Start in background
docker compose up -d

# Tail logs for a specific service
docker compose logs -f backend

# Stop everything
docker compose down

# Full reset (drops volumes)
docker compose down -v
```

| Service | Port | Description |
|---|---|---|
| `backend` | 4000 | Phoenix API server |
| `frontend` | 5173 | Vite React dev server |
| `db` | 5432 | PostgreSQL 15 |
| `cache` | 6379 | Redis 7 |
| `ai-service` | 8000 | Python FastAPI |
| `adminer` | 8080 | DB admin UI (dev only) |

---

## Environment Variables

See [`.env.example`](.env.example) for full documentation. Key variables:

| Variable | Description |
|---|---|
| `DATABASE_URL` | PostgreSQL connection string |
| `REDIS_URL` | Redis connection string |
| `SECRET_KEY_BASE` | Phoenix secret (64+ bytes, generate with `mix phx.gen.secret`) |
| `GUARDIAN_SECRET_KEY` | JWT signing secret |
| `AI_SERVICE_URL` | Internal URL for the Python AI microservice |
| `WEARABLE_WEBHOOK_SECRET` | HMAC secret for validating wearable webhook payloads |
| `ENCRYPTION_KEY` | AES-256 key for PHI field-level encryption |

---

## API Overview

Base URL: `https://api.healthtrack.example.com/api/v1`

All endpoints require `Authorization: Bearer <jwt>` unless noted.

| Method | Path | Description |
|---|---|---|
| POST | `/auth/login` | Obtain JWT (no auth required) |
| POST | `/auth/refresh` | Refresh access token |
| GET | `/patients` | List patients (paginated, doctor-scoped) |
| POST | `/patients` | Create patient record |
| GET | `/patients/:id` | Get patient with latest vitals |
| GET | `/patients/:id/vitals` | Paginated vitals history |
| POST | `/patients/:id/vitals` | Manual vitals entry |
| GET | `/patients/:id/medications` | Medication schedules |
| POST | `/patients/:id/medications` | Add medication schedule |
| GET | `/patients/:id/alerts` | Active alerts for patient |
| POST | `/alert-rules` | Create alert rule |
| POST | `/wearables/:device_id/readings` | Wearable webhook ingest |
| GET | `/ai/triage/:patient_id` | AI triage summary |

Full API reference: [`docs/API.md`](docs/API.md)

---

## Project Structure

```
healthtrack-ai/
├── backend/               # Elixir/Phoenix API
│   ├── config/            # Runtime, dev, test, prod configs
│   ├── lib/
│   │   ├── healthtrack/   # Core business logic (contexts)
│   │   │   ├── patients/
│   │   │   ├── vitals/
│   │   │   ├── medications/
│   │   │   ├── alerts/
│   │   │   └── accounts/
│   │   └── healthtrack_web/   # Phoenix web layer
│   │       ├── controllers/
│   │       ├── channels/
│   │       └── router.ex
│   ├── priv/migrations/   # Ecto migrations
│   └── test/
├── frontend/              # React + TypeScript SPA
│   ├── src/
│   │   ├── api/           # Typed API client
│   │   ├── components/    # Reusable UI components
│   │   ├── pages/         # Route-level page components
│   │   ├── hooks/         # Custom React hooks
│   │   └── types/         # Shared TypeScript types
│   └── public/
├── ai-service/            # Python FastAPI AI microservice
│   ├── app/
│   │   ├── routers/
│   │   └── models/
│   └── tests/
├── docs/
│   ├── ARCHITECTURE.md
│   ├── adrs/              # Architecture Decision Records
│   └── rfcs/              # Request for Comments
├── scripts/               # Dev and ops scripts
├── .github/workflows/     # CI/CD pipelines
├── docker-compose.yml
├── Makefile
└── .env.example
```

---

## Contributing

1. Fork the repository and create a feature branch: `git checkout -b feat/your-feature`
2. Follow the [Conventional Commits](https://www.conventionalcommits.org/) spec for commit messages
3. Run the test suite locally: `make test`
4. Run linters: `make lint`
5. Open a pull request against `main`

### Code Style

- **Elixir**: `mix format` enforced by CI; follow `mix credo` recommendations
- **TypeScript**: ESLint + Prettier via `npm run lint`
- **Python**: `ruff` + `black` via `ruff check` and `ruff format`

### Branch Strategy

| Branch pattern | Purpose |
|---|---|
| `main` | Production-ready code, protected |
| `feat/*` | Feature branches |
| `fix/*` | Bug fixes |
| `chore/*` | Dependency updates, tooling |
| `docs/*` | Documentation only |

---

## License

MIT — see [LICENSE](LICENSE).

---

## Security & HIPAA

This platform is designed with HIPAA technical safeguards in mind. If you discover a security vulnerability, please do **not** open a public issue. Email `security@healthtrack.example.com` directly. See [SECURITY.md](SECURITY.md) for our full disclosure policy.
