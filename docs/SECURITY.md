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

### Known Limitations (MVP)

- **AI service authentication**: The Python AI microservice trusts internal Docker network routing only; in production it must be placed inside a private subnet with no public ingress. mTLS between backend and AI service is planned for v1.1.
- **Rate limiting**: Currently enforced per-IP via `hammer`. In production this should be supplemented with WAF rules at the CloudFront/ALB layer.
- **Audit log retention**: Currently stored in the same PostgreSQL instance. A production deployment should ship audit logs to an immutable log sink (e.g., CloudWatch Logs with a retention policy).
