# Contributing to HealthTrack AI

Thank you for your interest in contributing. This guide covers the development
workflow, coding standards, and review process.

---

## Table of Contents

1. [Development Setup](#development-setup)
2. [Project Structure](#project-structure)
3. [Branching Strategy](#branching-strategy)
4. [Commit Convention](#commit-convention)
5. [Testing Requirements](#testing-requirements)
6. [HIPAA Compliance Checklist](#hipaa-compliance-checklist)
7. [Code Review Process](#code-review-process)
8. [Architecture Decision Records](#architecture-decision-records)

---

## Development Setup

### Prerequisites

| Tool | Version | Notes |
|------|---------|-------|
| Elixir | 1.16+ | `asdf install elixir 1.16.3` |
| Erlang/OTP | 26+ | via asdf |
| Node.js | 20 LTS | frontend |
| Python | 3.11+ | AI service |
| Docker | 24+ | local dependencies |
| PostgreSQL | 15 | via Docker Compose |
| Redis | 7 | via Docker Compose |

### Quick Start

```bash
# 1. Clone and start dependencies
git clone https://github.com/kosamrv-ux/healthtrack-ai.git
cd healthtrack-ai
docker compose up -d postgres redis

# 2. Backend
cd backend
cp config/dev.exs.example config/dev.exs  # fill in secrets
mix setup  # deps.get + ecto.setup + seeds

# 3. Frontend
cd ../frontend
npm install

# 4. AI service
cd ../ai-service
python -m venv venv && source venv/bin/activate
pip install -r requirements.txt
cp .env.example .env  # fill in ANTHROPIC_API_KEY

# 5. Run everything
cd ..
make dev  # starts all three services via Makefile
```

The backend API will be at `http://localhost:4000`, frontend at `http://localhost:5173`.

### Environment Variables

Never commit `.env` files or secrets. Use the provided `.example` files.
All production secrets are managed via AWS Secrets Manager (see `infra/secrets.tf`).

---

## Project Structure

```
healthtrack-ai/
├── backend/          Elixir/Phoenix API
│   ├── lib/
│   │   ├── healthtrack/          Domain contexts (Patients, Vitals, Alerts, …)
│   │   └── healthtrack_web/      Controllers, plugs, channels, router
│   ├── priv/repo/migrations/     Ecto migrations (chronological)
│   └── test/                     ExUnit tests
├── frontend/         React 18 + TypeScript + Vite
│   └── src/
│       ├── api/      HTTP client and API hooks
│       ├── components/ Shared UI components
│       ├── hooks/    Custom React hooks
│       └── pages/    Route-level page components
├── ai-service/       Python FastAPI
│   ├── main.py       FastAPI app and routes
│   ├── models.py     Pydantic request/response models
│   ├── claude.py     Anthropic API integration
│   └── cache.py      Redis response cache
├── infra/            Terraform (AWS)
├── docs/             Architecture docs, ADRs, API spec
└── tests/            Cross-service integration tests (k6 load, Cypress E2E)
```

---

## Branching Strategy

```
main          Production-ready. Protected. Merge via PR only.
  └── feat/   New features: feat/patient-discharge-workflow
  └── fix/    Bug fixes:    fix/adherence-timezone-pacific
  └── chore/  Maintenance:  chore/bump-oban-2.19
  └── docs/   Documentation only
```

- Branch from `main`. PR back to `main`.
- Feature branches older than 14 days without activity are auto-closed.
- Hotfixes follow the same PR process but can be fast-tracked to review.

---

## Commit Convention

We use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <short description>

[optional body]
[optional footer]
```

**Types:** `feat`, `fix`, `perf`, `refactor`, `test`, `docs`, `chore`, `security`

**Scopes:** `api`, `frontend`, `ai-service`, `infra`, `db`, `integrations`, `enterprise`

**Examples:**
```
feat(api): add medication reminder snooze endpoint
fix(frontend): VitalsChart timezone mismatch for Pacific patients
perf(db): add composite index for alert queue query
security(ai-service): sanitize prompt before forwarding to Claude
docs(adr): ADR-008 — final enterprise architecture decisions
```

---

## Testing Requirements

All PRs must pass CI before merge. CI runs:

### Backend (Elixir)
```bash
cd backend
mix test                    # Full test suite
mix credo --strict          # Linting
mix sobelow --config .sobelow  # Security scan
mix dialyzer                # Type checking (run locally, not in CI — slow)
```

**Coverage target:** 80% line coverage (`mix coveralls`).
New controllers must have at least one integration test.

### Frontend (TypeScript/React)
```bash
cd frontend
npm test                    # Vitest unit tests
npm run typecheck           # tsc --noEmit
npm run lint                # ESLint
```

### AI Service (Python)
```bash
cd ai-service
pytest tests/ -v
mypy . --strict
```

### Integration Tests
```bash
cd tests
k6 run load/api-vitals-ingest.js   # Load tests (CI: smoke preset, 10 VUs)
```

---

## HIPAA Compliance Checklist

Before submitting a PR that touches PHI or data access:

- [ ] No PHI is logged (check all `Logger.*` calls — patient names, MRNs,
      diagnoses must not appear in log output)
- [ ] Audit log entry added for any new data access or mutation action
- [ ] New API endpoint is behind `TenantScope` plug (multi-tenant isolation)
- [ ] New endpoint requires authentication (no accidental public routes)
- [ ] Rate limiting applied if the endpoint is publicly reachable
- [ ] PHI fields are encrypted at rest if stored in new columns
      (use `Cloak.Ecto` types — see `Patient.ex` for examples)
- [ ] Input validation applied (no raw user data passed to Ecto queries)
- [ ] Security headers maintained (don't override `SecurityHeaders` plug)

When in doubt, tag a review from the security team (`@security` in GitHub).

---

## Code Review Process

1. Open a PR with a clear description: **what** changed and **why**
2. Self-review your diff before requesting review
3. At least **1 approval** required for non-HIPAA paths
4. At least **2 approvals** required for: auth, encryption, patient data access,
   audit logging, FHIR/HL7 integration, security headers
5. CI must be green
6. Squash merge to `main` (enforced by GitHub branch protection)

Review SLA: 48 hours for normal PRs, 4 hours for security fixes.

---

## Architecture Decision Records

Before making a significant technical decision, write an ADR:

1. Copy `docs/adrs/ADR-001.md` as a template
2. Number sequentially (`ADR-NNN.md`)
3. Status: `Proposed` → get team feedback → `Accepted` or `Rejected`
4. Reference the ADR in your PR description

Active ADRs are listed in `docs/ARCHITECTURE.md`.
