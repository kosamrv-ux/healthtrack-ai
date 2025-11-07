# HealthTrack AI — System Architecture

> Last updated: 2025-11-07
> Status: Living document — updated as architectural decisions are finalized

---

## Table of Contents

1. [System Overview](#system-overview)
2. [Component Diagram](#component-diagram)
3. [Data Flow](#data-flow)
4. [Service Responsibilities](#service-responsibilities)
5. [Database Design](#database-design)
6. [Security & HIPAA Boundaries](#security--hipaa-boundaries)
7. [Scaling Strategy](#scaling-strategy)
8. [Failure Modes & Resilience](#failure-modes--resilience)
9. [Observability](#observability)

---

## System Overview

HealthTrack AI follows a **modular monolith + microservice** hybrid:

- The **Phoenix API** is a modular monolith: all core domain logic lives in one deployable unit, divided into well-bounded Elixir contexts (`Patients`, `Vitals`, `Medications`, `Alerts`, `Accounts`). This avoids the distributed-systems overhead of microservices while preserving clear domain boundaries that could be extracted later.
- The **AI Service** is an isolated Python microservice because the ML inference stack (Transformers, GPU drivers) is fundamentally incompatible with the Elixir runtime. It is stateless and horizontally scalable independently of the API.

All PHI (Protected Health Information) lives exclusively in the PostgreSQL primary database. Redis stores session tokens and ephemeral pub/sub payloads — never raw PHI.

---

## Component Diagram

```
  ┌────────────────────────────────────────────────────────────────────────┐
  │                            AWS VPC (private)                           │
  │                                                                        │
  │  ┌─────────────────────────────────────────────────────────────────┐  │
  │  │                    Public Subnet                                  │  │
  │  │                                                                   │  │
  │  │   ┌─────────────────────┐     ┌─────────────────────────────┐   │  │
  │  │   │   CloudFront CDN    │     │   AWS Application LB (ALB)  │   │  │
  │  │   │   + S3 (React SPA)  │     │   TLS termination, WAF      │   │  │
  │  │   └─────────────────────┘     └──────────────┬──────────────┘   │  │
  │  └─────────────────────────────────────────────┼───────────────────┘  │
  │                                                 │                      │
  │  ┌──────────────────────────────────────────────▼───────────────────┐ │
  │  │                   Private Subnet — ECS Fargate                    │ │
  │  │                                                                   │ │
  │  │  ┌──────────────────────────────────┐  ┌──────────────────────┐  │ │
  │  │  │      Phoenix API (Elixir)         │  │  AI Service (Python) │  │ │
  │  │  │  Tasks: 2–8 (auto-scale on CPU)  │  │  Tasks: 1–4 (GPU     │  │ │
  │  │  │                                  │  │  spot instances)      │  │ │
  │  │  │  Contexts:                        │  │                      │  │ │
  │  │  │    Patients, Vitals,             │  │  /triage/:patient_id  │  │ │
  │  │  │    Medications, Alerts,          │  │  /health              │  │ │
  │  │  │    Accounts, Wearables           │  │                      │  │ │
  │  │  │                                  │  │  Model: BioBERT       │  │ │
  │  │  │  Phoenix Channels (WS)           │  │  Cache: Redis TTL 5m  │  │ │
  │  │  │  Oban workers (background jobs)  │  └──────────────────────┘  │ │
  │  │  └────────────┬─────────────────────┘                            │ │
  │  └───────────────┼──────────────────────────────────────────────────┘ │
  │                  │                                                      │
  │  ┌───────────────┼───────────────────────────────────────────────────┐ │
  │  │               │       Data Layer (Private Subnet)                  │ │
  │  │               │                                                    │ │
  │  │  ┌────────────▼────────────┐   ┌────────────────────────────┐    │ │
  │  │  │   RDS PostgreSQL 15     │   │    ElastiCache Redis 7     │    │ │
  │  │  │   Multi-AZ, encrypted   │   │    Cluster mode, TLS       │    │ │
  │  │  │                         │   │                            │    │ │
  │  │  │   Tables:               │   │   Keyspaces:               │    │ │
  │  │  │   - patients            │   │   - sessions:{token}       │    │ │
  │  │  │   - vitals_readings     │   │   - patient:{id}:channel   │    │ │
  │  │  │   - medication_schedules│   │   - alerts:broadcast       │    │ │
  │  │  │   - medication_logs     │   │   - ai:triage:{patient_id} │    │ │
  │  │  │   - alert_rules         │   │   - oban:queue:*           │    │ │
  │  │  │   - alert_events        │   └────────────────────────────┘    │ │
  │  │  │   - doctor_profiles     │                                      │ │
  │  │  │   - wearable_devices    │   ┌────────────────────────────┐    │ │
  │  │  │   - audit_logs          │   │    AWS CloudWatch          │    │ │
  │  │  │                         │   │    - Structured JSON logs  │    │ │
  │  │  └─────────────────────────┘   │    - Custom metrics        │    │ │
  │  │                                │    - Alarms → SNS → PD     │    │ │
  │  └────────────────────────────────┴────────────────────────────────┘ │
  └────────────────────────────────────────────────────────────────────────┘

  External integrations:
    Wearable Devices ──HTTPS webhook──► ALB ──► Phoenix /wearables endpoint
    SendGrid ◄────────── Oban email job ◄──── Medication reminder worker
    Twilio ◄─────────── Oban SMS job ◄─────── Alert escalation worker
```

---

## Data Flow

### 1. Real-time Vitals Ingest (Wearable → Browser)

```
Wearable Device
  │
  │ POST /api/v1/wearables/:device_id/readings
  │ (HMAC-SHA256 signature header)
  ▼
Phoenix Router
  │
  ├─► Signature validation (plug)
  ├─► Rate limiting (hammer)
  │
  ▼
WearablesController.ingest/2
  │
  ├─► Vitals.create_reading/1 (Ecto changeset + DB insert)
  │     └─► vitals_readings table
  │
  ├─► Oban.insert(AlertEvaluationWorker, %{reading_id: id})
  │     └─► Async: evaluate alert rules for patient
  │           └─► if breach: Oban.insert(AlertBroadcastWorker)
  │                             └─► Redis PUBLISH patient:{id}:vitals
  │                                   └─► Phoenix Channel subscription
  │                                         └─► WebSocket push to browser
  │
  └─► 201 Created (fast path returns immediately)
```

### 2. Doctor Dashboard Load

```
Browser
  │
  ├─► GET /api/v1/patients (TanStack Query, stale-while-revalidate)
  │     └─► Patients.list_for_doctor/2 (Ecto query, paginated)
  │
  ├─► GET /api/v1/patients/:id/vitals?hours=24
  │     └─► Vitals.list_readings/2 (time-range query, index-optimized)
  │
  └─► WS ws://api/socket/websocket
        └─► Join channel "patient:{id}"
              └─► Subscribed to real-time vitals push
```

### 3. AI Triage Request

```
Browser
  │ GET /api/v1/ai/triage/:patient_id
  ▼
Phoenix AiController
  │
  ├─► Check Redis cache: ai:triage:{patient_id} (TTL 5 min)
  │     └─► cache hit: return immediately
  │
  └─► cache miss:
        ├─► Patients.get_recent_context/1
        │     (last 48h vitals + medications + alerts)
        │
        ├─► HTTP POST ai-service:8000/triage
        │     (JSON payload with anonymized clinical context)
        │
        ├─► Parse and validate response
        ├─► Redis SET ai:triage:{patient_id} EX 300
        └─► Return triage summary
```

---

## Service Responsibilities

### Phoenix API (Elixir)

**Owns:**
- All CRUD operations on domain entities (patients, vitals, medications, alerts)
- Authentication and authorization (Guardian JWT, role-based access control)
- WebSocket channel management (Phoenix Channels)
- Background job orchestration (Oban)
- Wearable webhook ingestion and validation
- Audit log writes

**Does not own:**
- ML inference (delegated to AI Service)
- Static file serving (delegated to CloudFront/S3)

### AI Service (Python/FastAPI)

**Owns:**
- Clinical NLP inference (BioBERT-based triage model)
- Model versioning and warm-up
- Inference latency metrics

**Does not own:**
- Patient data persistence (stateless service, no DB access)
- Authentication (Phoenix validates JWT before proxying)

---

## Database Design

### Key Design Decisions

1. **UUIDs as primary keys** — avoids enumeration attacks, compatible with distributed ID generation if we ever shard
2. **`inserted_at` / `updated_at` on all tables** — Ecto defaults, used for cache invalidation and audit
3. **`deleted_at` soft deletes** — PHI cannot be hard-deleted (HIPAA retention requirements); use soft delete + purge policy after retention period
4. **Separate `audit_logs` table** — append-only, no UPDATE/DELETE grants to the app DB user; written via a separate restricted connection
5. **Encrypted columns** — `patients.ssn_encrypted`, `patients.dob_encrypted` stored via `cloak_ecto` AES-GCM-256; the column-level encryption key is in AWS Secrets Manager

### Indexing Strategy

- `vitals_readings(patient_id, recorded_at DESC)` — primary access pattern for time-series charts
- `medication_logs(schedule_id, administered_at DESC)` — adherence reporting
- `alert_events(patient_id, triggered_at DESC, acknowledged_at NULLS FIRST)` — active alert queue
- `audit_logs(actor_id, event_type, inserted_at)` — compliance reporting

---

## Security & HIPAA Boundaries

```
PHI Boundary: anything that can identify a patient + their clinical data

What crosses the boundary (encrypted in transit + at rest):
  - patients table (name, DOB, MRN, diagnoses)
  - vitals_readings (linked to patient_id)
  - medication_schedules, medication_logs
  - audit_logs

What never contains PHI:
  - Redis (session tokens, pub/sub event IDs, cache keys)
  - CloudWatch logs (structured logs use patient_id, never name/DOB)
  - AI Service (receives anonymized clinical context, not PII)
```

### Authentication & Authorization

- **Access tokens**: short-lived JWT (15 min), signed with HS512
- **Refresh tokens**: 7-day, stored in Redis, invalidated on logout
- **Roles**: `admin`, `doctor`, `nurse`, `patient` — enforced at context layer via `can?/3` policy functions
- **MFA**: TOTP required for `doctor` and `admin` roles (Commanded TOTP library)

---

## Scaling Strategy

### Horizontal Scaling (stateless Phoenix nodes)

Phoenix nodes are stateless (session state in Redis, DB is authoritative). ECS auto-scaling target: 60% CPU. At 8 Fargate tasks (4 vCPU / 8 GB each), the cluster can sustain approximately 12,000 concurrent WebSocket connections and ~2,000 req/s on the REST API.

### Database Scaling

- **Read replicas** — reporting queries (audit logs, aggregate dashboards) routed to read replica via Ecto `:read` repo
- **Connection pooling** — PgBouncer sidecar in ECS task, 20 pool connections per task
- **Partitioning** — `vitals_readings` will be range-partitioned by month once data volume exceeds ~50M rows (estimated Q3 2026)

### Redis Scaling

ElastiCache Redis Cluster mode: 3 shards × 2 replicas. Pub/sub channels are routed by cluster slot consistently per patient ID.

---

## Failure Modes & Resilience

| Failure | Impact | Mitigation |
|---|---|---|
| Phoenix task crash | Requests fail for ~30s | ECS health check restarts task; ALB drains connections |
| RDS primary failover | ~60–120s downtime | Multi-AZ automatic failover; Ecto reconnects automatically |
| Redis unavailable | No real-time push, no session cache | Auth falls back to stateless JWT validation; alerts queued in Oban DB jobs |
| AI Service down | Triage endpoint returns 503 | Phoenix returns cached response if available; graceful degradation message to UI |
| Wearable webhook flood | High ingest load | Rate limiting per device (Hammer); Oban queue depth alarm |

---

## Observability

### Metrics (Telemetry → CloudWatch)

- `healthtrack.api.request.duration` — P50/P95/P99 by route
- `healthtrack.vitals.ingest.count` — readings/min per device type
- `healthtrack.alerts.triggered.count` — alert events/min
- `healthtrack.oban.job.duration` — background job latency by queue
- `healthtrack.ai.inference.duration` — AI service call latency

### Structured Logging

All log lines are JSON with mandatory fields:
```json
{
  "level": "info",
  "timestamp": "2025-11-07T14:23:01.123Z",
  "service": "healthtrack-api",
  "request_id": "f47ac10b-58cc",
  "actor_id": "doc_01J...",
  "patient_id": "pat_01J...",
  "event": "vitals.reading.created",
  "latency_ms": 12
}
```

### Distributed Tracing

OpenTelemetry → AWS X-Ray. Traces span Phoenix → AI Service HTTP calls. Wearable ingest → Oban job correlation via `oban_meta.trace_id`.
