# HealthTrack AI API Reference

**Base URL:** `https://api.healthtrack-ai.com`
**Current Version:** v2 (v1 maintained until 2027-05-01)
**Full OpenAPI spec:** [`docs/api/openapi.yaml`](api/openapi.yaml)
**Migration guide:** [`docs/api/v1-to-v2-migration.md`](api/v1-to-v2-migration.md)

---

## Authentication

### JWT (interactive sessions)

```bash
# Login
POST /api/v1/auth/login
Content-Type: application/json

{ "email": "nurse@hospital.com", "password": "..." }

# Response
{ "data": { "access_token": "eyJ...", "refresh_token": "...", "expires_in": 900 } }

# Use token
GET /api/v2/patients
Authorization: Bearer eyJ...
```

Access tokens expire in 15 minutes. Refresh with `POST /api/v1/auth/refresh`.

### API Keys (programmatic access)

```bash
GET /api/v2/patients
X-API-Key: htk_live_aBcDeFgHiJkLmNoPqRsTuVwXyZ...
```

Create API keys in the dashboard or via `POST /api/v1/api-keys`.
Keys are scoped (e.g., `read:patients`, `write:vitals`) — request only the scopes you need.

### SSO

```bash
# 1. Get redirect URL
GET /api/v1/auth/sso/init?domain=acmecorp.com
→ { "data": { "provider": "okta", "redirect_url": "https://acmecorp.okta.com/oauth2/..." } }

# 2. Redirect user to redirect_url
# 3. Handle callback → tokens issued at /api/v1/auth/sso/callback/:provider
```

---

## Rate Limits

| Client type | Limit |
|-------------|-------|
| Unauthenticated | 10 req/min |
| JWT (any role) | 300 req/min |
| API key (starter plan) | 300 req/min |
| API key (enterprise plan) | 600 req/min |
| Wearable ingest endpoint | 1000 req/min per device |

Rate limit headers: `X-RateLimit-Limit`, `X-RateLimit-Remaining`, `X-RateLimit-Reset`
On limit: `429 Too Many Requests` with `Retry-After` header.

---

## Response Format

### v2 envelope (preferred)

**Lists:**
```json
{
  "items": [ ... ],
  "meta": { "total": 142, "page": 1, "per_page": 25, "total_pages": 6 }
}
```

**Single resource:**
```json
{ "item": { "id": "...", ... } }
```

### Error responses

```json
{ "error": "human-readable message", "code": "machine_readable_code" }
```

| HTTP Status | `code` | Meaning |
|-------------|--------|---------|
| 400 | `invalid_json` | Malformed request body |
| 400 | `validation_failed` | Field validation errors (see `details`) |
| 401 | `unauthorized` | Missing or invalid token/key |
| 402 | `plan_limit_exceeded` | Feature requires higher plan |
| 403 | `forbidden` | Authenticated but insufficient permission |
| 404 | `not_found` | Resource does not exist (or not in your org) |
| 409 | `conflict` | Unique constraint violation |
| 415 | `unsupported_media_type` | Content-Type must be application/json |
| 429 | `rate_limited` | Too many requests |
| 503 | `database_timeout` | Transient DB issue; retry after `Retry-After` seconds |

---

## Patients API (v2)

### List Patients

```
GET /api/v2/patients
```

**Parameters:**

| Param | Type | Description |
|-------|------|-------------|
| `page` | int | Page number (default: 1) |
| `per_page` | int | Results per page (max: 100, default: 25) |
| `status` | string | Filter: `active`, `discharged`, `transferred` |
| `risk_level` | string | Filter: `high` (≥70), `medium` (40–69), `low` (<40) |
| `assigned_doctor_id` | uuid | Filter by assigned doctor |
| `q` | string | Search by name or MRN (min 2 chars, diacritic-insensitive) |

**Response fields:**

| Field | Type | Notes |
|-------|------|-------|
| `id` | uuid | Patient ID |
| `full_name` | string | First + last name |
| `first_name` / `last_name` | string | Individual name components |
| `date_of_birth` | date | ISO-8601 (`YYYY-MM-DD`) |
| `mrn` | string | Medical Record Number |
| `status` | string | `active` \| `discharged` \| `transferred` |
| `risk_score` | float | 0–100 heuristic risk score |
| `risk_level` | string | `high` \| `medium` \| `low` \| `unknown` |
| `last_vital_at` | datetime | ISO-8601 UTC of most recent vital reading |

---

### Get Patient

```
GET /api/v2/patients/:id
```

Returns the same fields plus:
- `vitals_count` — total readings
- `active_meds_count` — active medications
- `open_alerts_count` — unresolved alerts

---

## Vitals API (v2)

### List Readings

```
GET /api/v2/patients/:patient_id/vitals
```

**Parameters:**

| Param | Type | Description |
|-------|------|-------------|
| `vital_type` | string | Filter by type (see below) |
| `from` | datetime | ISO-8601, supports timezone |
| `to` | datetime | ISO-8601 |
| `tz` | string | Patient's IANA timezone (e.g., `America/Chicago`) |
| `source` | string | `manual` \| `wearable` \| `ehr_import` |

**Vital types:** `heart_rate`, `systolic_bp`, `diastolic_bp`, `oxygen_saturation`, `temperature`, `respiratory_rate`, `blood_glucose`

Each reading includes a `unit` field: `bpm`, `mmHg`, `%`, `°C`, `breaths/min`, `mg/dL`.

### Vitals Statistics

```
GET /api/v2/patients/:patient_id/vitals/stats?hours=24
```

Returns per-vital-type statistics:

```json
{
  "data": {
    "patient_id": "...",
    "window_hours": 24,
    "reading_count": 1440,
    "vitals": {
      "heart_rate": {
        "count": 480, "min": 58, "max": 102,
        "mean": 74.3, "stddev": 8.1,
        "p50": 73, "p95": 91,
        "unit": "bpm"
      }
    }
  }
}
```

---

## Organization API

### Get Organization

```
GET /api/v1/organization
```

Returns name, slug, plan, SSO configuration, active status.

### Get Usage

```
GET /api/v1/organization/usage
```

```json
{
  "data": {
    "plan": "enterprise",
    "patients": { "used": 842, "limit": 5000 },
    "users": { "used": 34, "limit": 200 },
    "trial_ends_at": null,
    "trial_expired": false
  }
}
```

---

## API Keys

### List Keys

```
GET /api/v1/api-keys
```

Key hash is never returned. `key_prefix` shows first 16 chars + `...` for identification.

### Create Key

```
POST /api/v1/api-keys
Content-Type: application/json

{
  "name": "Production Integration",
  "scopes": ["read:patients", "read:vitals"],
  "expires_at": "2027-06-01T00:00:00Z"  // optional
}
```

Response includes `raw_key` — shown once, store securely.

**Available scopes:**
`read:patients`, `write:patients`, `read:vitals`, `write:vitals`,
`read:medications`, `write:medications`, `read:alerts`, `write:alerts`,
`read:reports`, `webhooks:manage`, `org:admin`

### Rotate Key

```
POST /api/v1/api-keys/:id/rotate
```

Immediately invalidates the previous key. New `raw_key` returned once.

### Revoke Key

```
DELETE /api/v1/api-keys/:id
```

---

## Webhooks

### Supported Events

| Event | Fired when |
|-------|-----------|
| `patient.created` | New patient registered |
| `patient.updated` | Patient record updated |
| `vital.recorded` | New vitals reading ingested |
| `vital.alert_triggered` | Vital value crosses alert threshold |
| `medication.adherence_missed` | Scheduled dose not logged within window |
| `medication.adherence_taken` | Dose logged |
| `alert.created` | New clinical alert generated |
| `alert.resolved` | Alert resolved by clinician |
| `user.invited` | New user invited to org |
| `user.deactivated` | User deactivated |

### Payload Format

```json
{
  "event": "vital.alert_triggered",
  "delivered_at": "2026-06-01T12:34:56Z",
  "data": { ... }
}
```

### Signature Verification

All webhook deliveries include `X-HealthTrack-Signature-256: sha256=<hex>`.
Verify with your org's webhook secret (available in org settings):

```python
import hmac, hashlib

def verify(body: bytes, header: str, secret: str) -> bool:
    sig = hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
    return hmac.compare_digest(f"sha256={sig}", header)
```

---

## Audit Logs (Enterprise)

```
GET /api/v1/audit-logs?action=patient.accessed&from=2026-06-01T00:00:00Z
GET /api/v1/audit-logs/export?from=2026-06-01T00:00:00Z&to=2026-06-30T23:59:59Z
```

Audit logs are immutable. All API access, data mutations, login events, and
SSO sessions are recorded. Logs are retained for 7 years per HIPAA requirements.

---

## FHIR Integration

HealthTrack AI can receive FHIR R4 subscription notifications from EHR systems:

```
POST /api/v1/integrations/fhir/webhook/epic
X-Hub-Signature-256: sha256=<hmac>
Content-Type: application/json

{ "resourceType": "Bundle", "entry": [...] }
```

Supported resource types: `Observation` (vitals), `Patient` (demographics),
`MedicationRequest` (medication sync).

Contact your implementation team to configure FHIR subscriptions and exchange
the shared secret.

---

## SDKs and Client Libraries

Official SDKs are planned for Phase 4. In the meantime, use the OpenAPI spec
to generate a client in your language of choice:

```bash
npx @openapitools/openapi-generator-cli generate \
  -i docs/api/openapi.yaml \
  -g typescript-axios \
  -o ./generated-client
```

Questions? Email api-support@healthtrack-ai.com or open a support ticket.
