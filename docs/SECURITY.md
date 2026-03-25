# Security Policy

## Supported Versions

| Version | Supported |
|---------|-----------|
| 1.x     | Yes       |

## Reporting a Vulnerability

**Do not open a public GitHub issue for security vulnerabilities.**

Email **legallyblindprosecutor@proton.me** with:

1. A clear description of the vulnerability and its potential impact.
2. Steps to reproduce (proof of concept or code snippet if possible).
3. Affected component(s): backend, frontend, ai-service, or infrastructure.
4. Any mitigations or workarounds you are aware of.

You will receive an acknowledgement within **48 hours** and a full response within **7 days**.
Responsible disclosure reporters are credited in our changelog (anonymised on request).

---

## Security Architecture Summary

### HIPAA Compliance Controls

| Control | Implementation |
|---------|----------------|
| PHI at rest encryption | `cloak_ecto` AES-256-GCM on all PHI columns |
| PHI in transit | TLS 1.2+ enforced on ALB; Phoenix endpoint redirects HTTP→HTTPS |
| Audit logging | Append-only `audit_logs` table; no UPDATE/DELETE permitted by app role |
| Access control | JWT (HS512) + RBAC enforced at Phoenix router and context layer |
| Minimum necessary | API queries scope to authenticated user's patients; patients cannot read other patients' records |
| Session management | 15-minute access token TTL; 7-day refresh token stored in Redis with rotation |
| PHI in logs | Structured logger never serialises patient schema structs; only IDs are logged |
| PHI in cache | Redis keys use only UUIDs; values hold aggregate statistics, not identifying fields |

### Authentication

- **JWT (HS512)** via Guardian 2.3; tokens carry `sub` (account UUID), `role`, and `typ` (access/refresh) claims.
- **MFA** — TOTP (RFC 6238) stored as AES-256-GCM encrypted secret in `accounts.mfa_secret`.
- **Account lockout** — 5 failed login attempts triggers a 15-minute lockout enforced at the context layer.
- **Wearable webhooks** — HMAC-SHA256 over the raw request body; verified in `WearableAuth` plug before parsing.

### Dependencies

Backend, frontend, and ai-service dependencies are pinned to exact versions in `mix.lock`, `package-lock.json`, and `requirements.txt`.
The `backend-security` CI stage runs `mix sobelow --config` and `mix deps.audit` on every push.
Frontend dependencies are scanned with `npm audit --audit-level=high` in CI.

### Infrastructure

- All services run as **non-root users** inside Docker containers.
- Secrets are injected via environment variables; no secrets in Docker images or git history.
- The `.env` file is listed in `.gitignore` and an `.env.example` with placeholder values is provided instead.
- AWS deployment uses IAM task roles with least-privilege policies; no long-lived AWS keys in environment variables.

### Rate Limiting (March 2026)

Rate limiting is enforced at the Phoenix plug layer using Hammer with a Redis
backend. All ECS tasks share the same Redis cluster, so limits are global
(not per-instance).

| Tier                   | Key        | Limit        | Window  |
|------------------------|------------|--------------|---------|
| Login (IP)             | IP         | 10 req       | 60 s    |
| Login (username)       | SHA-256(u) | 5 req        | 300 s   |
| Global API             | IP         | 300 req      | 60 s    |
| Per authenticated user | account_id | 120 req      | 60 s    |
| Wearable ingest        | device_id  | 60 req       | 60 s    |
| AI triage (user)       | account_id | 10 req       | 60 s    |
| Wearable webhook       | IP         | 200 req      | 60 s    |

In production these limits are supplemented by WAF rules at the CloudFront
and ALB layers to block volumetric attacks before they reach the application.

### Security Headers

All API responses include:

- `Strict-Transport-Security: max-age=63072000; includeSubDomains; preload`
- `Content-Security-Policy: default-src 'none'; frame-ancestors 'none'; form-action 'none'`
- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: DENY`
- `Referrer-Policy: strict-origin-when-cross-origin`
- `Cache-Control: no-store, no-cache, must-revalidate` (prevents PHI proxy caching)
- `Server` and `X-Powered-By` headers are removed.

### Input Validation

The `InputValidation` plug rejects requests with:
- Wrong `Content-Type` on mutation verbs (415)
- Request body > 1 MB / > 5 MB for wearable batch (413)
- Path traversal sequences `../` in the URL (400)
- Null bytes (`\x00`) in query parameters (400)
- SQL keyword injection patterns in query parameters (400)

UUID path parameters are validated against a strict regex in controllers
via `InputValidation.sanitize_uuid/1`. All string inputs are NFC-normalised.

### Mass Assignment Protection

The `PreventMassAssignment` plug strips 13 privileged fields from all request
bodies before controllers run: `role`, `is_active`, `failed_login_attempts`,
`locked_until`, `password_hash`, `mfa_secret`, `inserted_at`, `updated_at`,
`deleted_at`, `account_id`, `primary_doctor_id`, `confirmed_at`. Attempted
injection is logged as a warning.

### Secrets Management

See `.env.example` for the full secrets rotation schedule. In production all
secrets are stored in AWS Secrets Manager and injected into ECS tasks at
runtime. No secrets are stored in environment files, Docker images, or git
history.

### Audit Logging

All PHI access and sensitive write operations are logged to `audit_logs`
(append-only, PostgreSQL NO UPDATE/DELETE rules). Audit log entries include:
event type, actor ID + role, patient ID, resource type/ID, IP address, user
agent, outcome (success/failure/error), and arbitrary JSON metadata.

Audit records are retained for a minimum of 6 years per HIPAA
§ 164.316(b)(2)(i). In production, audit logs are additionally streamed to
CloudWatch Logs with a 2555-day (7-year) retention policy for immutability.

### Known Limitations

- **AI service authentication**: mTLS between backend and AI service is
  planned for v1.2. Currently relies on VPC private subnet isolation.
- **Audit log immutability**: PostgreSQL rules enforce no-update/delete at the
  ORM level. For stronger immutability, a production deployment should also
  stream to an S3 bucket with Object Lock (WORM mode).
