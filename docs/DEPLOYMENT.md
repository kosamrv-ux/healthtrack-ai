# Deployment Runbook — HealthTrack AI

**Audience:** Platform engineers, senior backend engineers  
**Last updated:** 2026-03-13  
**Environment:** AWS ECS Fargate (API), CloudFront + S3 (frontend), RDS PostgreSQL 15, ElastiCache Redis 7

---

## Architecture Overview

```
Internet → CloudFront → S3 (React SPA)
Internet → ALB (HTTPS only) → ECS Fargate (Elixir/Phoenix API)
ECS Fargate → RDS PostgreSQL 15 (Multi-AZ, private subnet)
ECS Fargate → ElastiCache Redis 7 (cluster mode, private subnet)
ECS Fargate → ECR (image pull via VPC endpoint)
ECS Fargate → Secrets Manager (runtime secrets injection)
```

---

## Normal Deployment (CI-driven)

All production deployments go through the GitHub Actions `deploy.yml` workflow.

1. Merge to `main` — triggers automatic staging deploy.
2. Create a PR from `main` to `production` branch. The `production` GitHub Environment requires at least one approver from the `platform-team` group.
3. Merge triggers production deploy. The workflow:
   - Builds and pushes a new ECR image tagged with the commit SHA.
   - Runs Ecto migrations as a one-off ECS task before updating the service.
   - Issues a rolling `update-service` — ECS replaces tasks one at a time.
   - Waits for service stability (≤ 10 min timeout).
   - If health checks fail, the ECS circuit breaker automatically rolls back.

---

## Manual Deploy (break-glass)

Use only when CI is down or a hotfix is needed immediately.

### Prerequisites

```bash
# Install tools
brew install awscli jq
aws configure sso --profile healthtrack-prod  # uses OIDC SSO, not static keys
export AWS_PROFILE=healthtrack-prod
```

### 1. Build and push image

```bash
IMAGE_TAG="hotfix-$(git rev-parse --short HEAD)"
ECR="123456789012.dkr.ecr.us-east-1.amazonaws.com/healthtrack-production-api"

aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin "$ECR"

docker build -t "$ECR:$IMAGE_TAG" ./backend
docker push "$ECR:$IMAGE_TAG"
```

### 2. Run migrations

```bash
./scripts/run-migration.sh production
```

This script runs `Healthtrack.Release.migrate()` as a Fargate one-off task
and waits for completion. Exit code non-zero aborts the deploy.

### 3. Update ECS service

```bash
./scripts/deploy-ecs.sh production "$IMAGE_TAG"
```

### 4. Watch the deployment

```bash
aws ecs wait services-stable \
  --cluster healthtrack-production-cluster \
  --services healthtrack-production-api

# Tail logs
aws logs tail /ecs/healthtrack-production/api --follow
```

---

## Database Migrations

### Running a migration

Migrations are run automatically by CI before each deploy. To run manually:

```bash
# Staging
./scripts/run-migration.sh staging

# Production — requires explicit confirmation
./scripts/run-migration.sh production --confirm
```

### Rolling back a migration

Elixir/Ecto does not support automatic migration rollback in production.
To roll back:

1. Write a new migration that reverses the schema change.
2. Deploy the new migration via the normal flow.
3. For destructive changes (DROP COLUMN, DROP TABLE): restore from RDS
   automated backup if data was lost.

### Long-running migrations

Migrations that perform table rewrites (e.g., adding a NOT NULL column to
a large table) must use `@disable_ddl_transaction true` and the
`CONCURRENTLY` option for index creation. See
`20260302000001_add_vitals_performance_indexes.exs` as an example.

---

## Secrets Rotation

Secrets are stored in AWS Secrets Manager under the prefix `healthtrack/`.

| Secret                               | Rotation schedule | Rotation method            |
|--------------------------------------|-------------------|----------------------------|
| `healthtrack/db/credentials`         | 90 days           | Secrets Manager + Lambda   |
| `healthtrack/redis/auth_token`       | 90 days           | Manual (Redis AUTH ROTATE) |
| `healthtrack/secret_key_base`        | Annual            | Manual + redeploy          |
| `healthtrack/guardian_secret_key`    | Annual            | Manual + token invalidation|
| `healthtrack/wearable_webhook_secret`| 90 days           | Manual + device re-config  |

When rotating `guardian_secret_key`, all active JWTs are immediately
invalidated. Coordinate with the on-call schedule to minimise user impact
or implement dual-secret support before rotating.

---

## Rollback Procedure

### ECS rollback (same image tag)

```bash
# Find previous stable task definition
PREV_ARN=$(aws ecs list-task-definitions \
  --family-prefix healthtrack-production-api \
  --sort DESC \
  --query 'taskDefinitionArns[1]' \
  --output text)

aws ecs update-service \
  --cluster healthtrack-production-cluster \
  --services healthtrack-production-api \
  --task-definition "$PREV_ARN"
```

### Full DB restore from RDS backup

1. Open AWS Console → RDS → Automated Backups.
2. Select the snapshot closest to the desired point-in-time.
3. Restore to a new instance `healthtrack-production-postgres-restore`.
4. Verify data integrity on the restore instance.
5. Update `DATABASE_URL` in Secrets Manager to point to the restore instance.
6. Restart ECS tasks: `aws ecs update-service --force-new-deployment ...`.
7. Promote the restore instance (rename) if the original is corrupted.

RTO target: < 4 hours. RPO target: < 15 minutes (automated backup frequency).

---

## Health Checks and Monitoring

| Check               | URL / Command                                           |
|---------------------|---------------------------------------------------------|
| API health          | `GET https://api.healthtrack.ai/api/health`             |
| ECS service events  | AWS Console → ECS → Services → Events tab              |
| ALB target health   | `aws elbv2 describe-target-health --target-group-arn …` |
| RDS metrics         | CloudWatch namespace `AWS/RDS`                          |
| Redis metrics       | CloudWatch namespace `AWS/ElastiCache`                  |
| Application logs    | CloudWatch log group `/ecs/healthtrack-production/api`  |
| Slow DB queries     | CloudWatch Logs Insights on `/ecs/…/api`, filter `db.slow_query` |

---

## On-Call Escalation

- P1 (patient data unavailable): page `healthtrack-oncall` PagerDuty schedule immediately.
- P2 (degraded performance): create incident in PagerDuty, notify `#platform-alerts` Slack.
- P3 (non-patient-facing): create Jira ticket, handle during business hours.
