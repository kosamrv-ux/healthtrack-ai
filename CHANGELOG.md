# Changelog

All notable changes to HealthTrack AI are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

---

## [Unreleased]

### Added
- `patients.risk_score` column and heuristic RiskScorer service (ADR-006)
- Cursor-based pagination for vitals timeline endpoint
- Dead-letter drain worker with PagerDuty alerting
- k6 load test suite for wearable ingest and clinical dashboard workflows

---

## [0.2.0] — 2026-04-03 (Scale & Security Phase)

### Security
- **Rate limiting** expanded from 1 tier (login/IP) to 8 tiers with Redis
  backend (credential stuffing, per-user, wearable ingest, AI triage)
- **Security headers** plug: HSTS (2yr + preload), CSP (default-src 'none'),
  X-Frame-Options DENY, Cache-Control no-store (PHI proxy prevention)
- **CORS** plug with environment-specific origin allowlist
- **Input validation** plug: Content-Type enforcement, 1 MB body limit,
  path traversal detection, null-byte and SQLi heuristics
- **Mass-assignment protection** plug strips 13 privileged fields
- **AI service internal auth**: HMAC-SHA256 time-bounded tokens
- **PHI guard middleware** on AI service: SSN/DOB pattern detection
- **Audit logging**: append-only `audit_logs` table, Oban async writer

### Performance
- Redis `QueryCache` layer: latest vitals 30s TTL, patient context 60s TTL
- N+1 query fix in patient list: 201 queries → 2 (p50 1820ms → 35ms)
- Missing database indexes: vitals timeline p50 340ms → 4ms
- Cursor-based pagination replacing OFFSET for vitals timeline
- Oban queue tuning: alerts:20, ingest:30, notifications:10 concurrent

### Infrastructure
- Terraform modules: networking (3-tier VPC), compute (ECS Fargate + ALB),
  database (RDS PostgreSQL 15 HIPAA-configured), cache (ElastiCache Redis 7)
- GitHub Actions deploy workflow: OIDC auth, migration-before-deploy,
  ECS rolling update, circuit breaker, Slack notifications
- DEPLOYMENT.md and DISASTER_RECOVERY.md runbooks

### Changed
- `Healthtrack.Repo.paginate/2` updated to enforce 100-row max per page
- `WorkerConfig` centralises all Oban queue and cron configuration

### Dependency updates

| Package               | From    | To      | Notes                              |
|-----------------------|---------|---------|------------------------------------|
| phoenix               | 1.7.14  | 1.7.18  | Security: XSS in LiveView (n/a)    |
| ecto_sql              | 3.12.0  | 3.12.1  | Fix: CONCURRENT index migration    |
| oban                  | 2.17.6  | 2.18.3  | Feat: insert_all/2, Lifeline fix   |
| redix                 | 1.5.0   | 1.5.2   | Fix: TLS reconnect stability       |
| hammer                | 7.0.0   | 7.0.1   | Fix: Redis backend race condition  |
| guardian              | 2.3.1   | 2.3.2   | Fix: token verify edge case        |
| req                   | 0.5.0   | 0.5.6   | Feat: retry options, better errors |
| sobelow               | 0.13.0  | 0.13.1  | New checks: header injection       |
| opentelemetry         | 1.4.0   | 1.5.0   | Feat: improved batch export        |

### Database migrations
- `20260302000001_add_vitals_performance_indexes` — 5 concurrent indexes
- `20260319000001_create_audit_logs` — append-only with NO UPDATE/DELETE rules
- `20260326000001_add_patient_risk_score_and_constraints` — risk score column,
  CHECK constraints on status/severity, partial unique index on accounts.email

---

## [0.1.0] — 2026-02-28 (MVP)

Initial production release. See git log for full history.
