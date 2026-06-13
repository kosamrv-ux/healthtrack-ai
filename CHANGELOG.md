# Changelog

All notable changes to HealthTrack AI are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).

---

## [1.0.1] — 2026-06-13 (Post-GA Bug Fix Release)

### Fixed
- **Security**: X-Forwarded-For spoofing allowed rate limit bypass on login endpoint;
  TrustedIp plug now only honors XFF from known proxy CIDR ranges
- **API**: Webhook delivery was silently failing — org_id not propagated to
  DeliveryWorker; EventDispatcher module added as canonical dispatch point
- **API**: Alert resolution notes silently discarded — changeset updated to persist
  notes; resolve is now idempotent
- **API**: ApiKeyAuth plug was running bcrypt scan on every JWT request (40 hashes
  × 100ms each); now only runs when X-API-Key header is present
- **Frontend**: Patient detail page crashed with TypeError for new patients with
  no vitals; null-safe access and "No data" state added
- **Frontend**: Session timeout warning was never firing (read stale localStorage
  after JWT storage migration); now reads from in-memory auth store
- **Frontend**: Dashboard layout sidebar overlap on mobile devices; sidebar is
  now a proper overlay drawer on < lg screens

### Performance
- AI service ECS cold start: 31s → 4.2s (lazy Anthropic/Redis init, msgpack LOINC table)
- Alert threshold evaluation: N+1 query fixed; P95 4200ms → 18ms for 1440-reading batch
- FHIR ingest controller added for Epic/Cerner/Athena webhook reception

---

## [1.0.0] — 2026-05-21 (Enterprise GA Release)

### Added — Enterprise Features
- **Multi-tenancy**: `organizations` table, `TenantScope` plug, all resources
  scoped to `org_id` with PostgreSQL RLS backstop (ADR-007)
- **SSO**: Okta, Google Workspace, Azure AD OIDC stub — production-ready
  with audit logging and state token security
- **Webhook delivery**: HMAC-SHA256 signed, Oban-backed with 3-attempt retry,
  10 event types, per-org secrets
- **API key management**: bcrypt-hashed, scoped (11 permission scopes),
  create/rotate/revoke with full audit trail
- **Audit log viewer**: paginated query, CSV export (enterprise), org-scoped
- **Organization settings**: plan management, SSO config, usage meters

### Added — API v2
- `/api/v2/patients` with normalized `items`/`meta` envelope, rich filtering,
  risk_score/risk_level included in list response
- `/api/v2/patients/:id/vitals` with ISO-8601 timestamps, unit field
- `/api/v2/patients/:id/vitals/stats` with p50/p95 per vital type
- OpenAPI 3.0 specification in `docs/api/openapi.yaml`
- v1 → v2 migration guide with compatibility header

### Added — Integrations
- **Twilio SMS**: medication reminders and critical alert notifications;
  HIPAA-compliant (no PHI in message body, consent-gated)
- **FHIR R4 webhook handler**: ingests Observation, Patient, MedicationRequest
  from Epic, Cerner, Athenahealth with LOINC → vital_type mapping

### Fixed
- Vitals query: inverted date ranges now return empty set (not all records)
- Vitals query: timezone-aware `from`/`to` filters; `per_page` hard-capped
- Patient name search: diacritic-insensitive via `unaccent()`, SQL wildcard
  escape, minimum 2-character guard
- Medication adherence: Pacific-timezone patients no longer generate phantom
  missed-dose alerts overnight (day boundary uses patient's local timezone)
- Alert queue: eliminated 180ms flicker — Map-based merge, optimistic
  acknowledge, useTransition for sort
- VitalsChart: timestamps displayed in patient's timezone (not browser TZ),
  stale `useMemo` dependency array fixed for vitalType changes
- Patient list pagination: stale-page reset, race condition on rapid clicks,
  search now resets to page 1

### Performance
- Composite indexes from pg_stat_statements analysis: P95 query time
  890ms → <50ms for patient list, vitals, alerts, medications
- AI service Redis response cache: 35% of generic queries served from cache,
  ~800ms latency saved, no PHI stored in cache layer
- Error handler centralized: DB timeouts → 503 + Retry-After header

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
