# Disaster Recovery Runbook — HealthTrack AI

**Version:** 1.0  
**Last updated:** 2026-04-02  
**RTO target:** 4 hours (patient data accessible to clinicians)  
**RPO target:** 15 minutes (maximum acceptable data loss)

---

## Severity Definitions

| Severity | Description                                      | RTO    |
|----------|--------------------------------------------------|--------|
| P1       | All patients inaccessible (API down)             | 4 h    |
| P2       | Partial degradation (wearable ingest or AI down) | 8 h    |
| P3       | Single-component failure (Redis, background jobs)| 24 h   |

---

## Runbook Index

1. [API Service Failure (ECS)](#1-api-service-failure-ecs)
2. [Database Failure (RDS PostgreSQL)](#2-database-failure-rds-postgresql)
3. [Cache Failure (ElastiCache Redis)](#3-cache-failure-elasticache-redis)
4. [Data Corruption / Accidental Deletion](#4-data-corruption--accidental-deletion)
5. [Full Region Failure](#5-full-region-failure)
6. [Security Incident (Breach)](#6-security-incident-breach)

---

## 1. API Service Failure (ECS)

**Symptoms:** `/api/health` returns non-200, ALB target health check unhealthy.

### Diagnosis

```bash
# Check ECS service events
aws ecs describe-services \
  --cluster healthtrack-production-cluster \
  --services healthtrack-production-api \
  --query 'services[0].events[:5]'

# Check recent task failures
aws ecs list-tasks \
  --cluster healthtrack-production-cluster \
  --service-name healthtrack-production-api \
  --desired-status STOPPED

# Tail logs for the last failed task
aws logs tail /ecs/healthtrack-production/api --since 30m
```

### Recovery steps

1. **If new deployment caused failure:** ECS circuit breaker should have
   auto-rolled back. Verify with `describe-services` → `deployments`. If
   not rolled back, manually revert:
   ```bash
   ./scripts/deploy-ecs.sh production <previous_image_tag>
   ```

2. **If infrastructure issue:** Check if the ECS cluster nodes are healthy.
   Force a new deployment to re-place tasks on healthy infrastructure:
   ```bash
   aws ecs update-service \
     --cluster healthtrack-production-cluster \
     --service healthtrack-production-api \
     --force-new-deployment
   ```

3. **If secret rotation caused failure:** Check Secrets Manager for recent
   rotation events. Re-deploy with the previous secret version if needed.

4. **If database connectivity lost:** Jump to [Section 2](#2-database-failure-rds-postgresql).

---

## 2. Database Failure (RDS PostgreSQL)

**Symptoms:** API returns 500 errors with `Postgrex.Error` or connection
timeout in logs. CloudWatch alarm `RDSHighCPU` or `RDSConnectionCount` firing.

### Multi-AZ automatic failover

RDS Multi-AZ is enabled in production. A standby replica in a different AZ
is promoted automatically within 60–120 seconds on primary failure. The
endpoint DNS name updates automatically — no application config change needed.

**Monitor the failover:**
```bash
aws rds describe-events \
  --source-identifier healthtrack-production-postgres \
  --source-type DB-INSTANCE \
  --duration 60
```

ECS tasks reconnect automatically via Ecto's connection pool retry logic.
If tasks are stuck, force a new deployment to restart them.

### Manual point-in-time restore

Use if the primary and standby are both unhealthy, or for data corruption.

```bash
# 1. Find the restoration point (use the last known-good timestamp)
RESTORE_TIME="2026-04-02T09:45:00Z"
SOURCE_ID="healthtrack-production-postgres"
RESTORE_ID="healthtrack-production-postgres-restore"

# 2. Restore to new instance
aws rds restore-db-instance-to-point-in-time \
  --source-db-instance-identifier "$SOURCE_ID" \
  --target-db-instance-identifier "$RESTORE_ID" \
  --restore-time "$RESTORE_TIME" \
  --db-instance-class db.t4g.medium \
  --no-publicly-accessible \
  --db-subnet-group-name healthtrack-production-db-subnet-group \
  --vpc-security-group-ids sg-XXXX

# 3. Wait for restore instance to be available (10–30 min)
aws rds wait db-instance-available --db-instance-identifier "$RESTORE_ID"

# 4. Update DATABASE_URL in Secrets Manager
NEW_ENDPOINT=$(aws rds describe-db-instances \
  --db-instance-identifier "$RESTORE_ID" \
  --query 'DBInstances[0].Endpoint.Address' --output text)

aws secretsmanager update-secret \
  --secret-id "healthtrack/db/credentials" \
  --secret-string "{\"url\":\"ecto://healthtrack:PASSWORD@${NEW_ENDPOINT}:5432/healthtrack\"}"

# 5. Force ECS redeployment to pick up new database URL
aws ecs update-service \
  --cluster healthtrack-production-cluster \
  --service healthtrack-production-api \
  --force-new-deployment
```

---

## 3. Cache Failure (ElastiCache Redis)

**Symptoms:** Elevated API latency, `cache.redis_unavailable` log entries.
Application continues to function (all Redis paths have DB fallback).

### Diagnosis

```bash
# Check replication group status
aws elasticache describe-replication-groups \
  --replication-group-id healthtrack-production-redis
```

### Recovery

ElastiCache with `automatic_failover_enabled = true` automatically promotes
a read replica within 1–2 minutes. No manual intervention needed in most cases.

**If automatic failover did not occur:**
```bash
aws elasticache test-failover \
  --replication-group-id healthtrack-production-redis \
  --node-group-id 0001
```

During Redis unavailability, the API degrades gracefully:
- All cache reads fall through to PostgreSQL (increased DB load expected)
- Rate limiting falls back to per-instance ETS (limits are no longer global)
- Session validation continues via DB-backed token table

Monitor DB connection count — may need to temporarily scale down ECS tasks
if DB CPU spikes above 80% during Redis recovery.

---

## 4. Data Corruption / Accidental Deletion

**Symptoms:** Missing patient records, incorrect vital readings, cascading
alert failures.

### Identify scope

```bash
# Check recent audit log entries for the affected resource
aws logs insights query --log-group-name /ecs/healthtrack-production/api \
  --query-string 'fields @timestamp, actor_id, event_type, patient_id
    | filter patient_id = "PATIENT_UUID"
    | sort @timestamp desc
    | limit 50'
```

### Recovery options

1. **Soft-delete recovery:** If records were soft-deleted (deleted_at set),
   a direct DB update can restore them without a full restore:
   ```sql
   UPDATE patients SET deleted_at = NULL WHERE id = 'PATIENT_UUID';
   ```

2. **Point-in-time restore (partial):** For specific table recovery without
   a full instance restore, use the `pg_restore` approach:
   - Restore to a temporary RDS instance (see Section 2)
   - Export the corrupted table from the restore instance
   - Import into production using `psql COPY` or an Ecto migration script

3. **Full restore:** Follow Section 2. Coordinate with clinical staff —
   data created between the restore point and now will be lost.

---

## 5. Full Region Failure (us-east-1)

Currently the system has no automated multi-region failover. In the event
of a full us-east-1 outage:

1. Notify all clinical staff — system is unavailable.
2. Activate paper-based fallback procedures (defined by clinical operations).
3. Estimate outage duration from AWS Service Health Dashboard.
4. If > 4 hours: initiate manual failover to us-west-2 (not yet automated —
   see ADR-007 for DR region planning).
5. RTO for manual multi-region failover: 8–12 hours.

**Planned improvement (Q3 2026):** Implement read replica in us-west-2 and
automate Route 53 failover routing.

---

## 6. Security Incident (Breach)

**Immediate actions (first 30 minutes):**

1. Revoke all active JWT tokens:
   ```bash
   # Rotate GUARDIAN_SECRET_KEY to invalidate all existing tokens
   ./scripts/rotate-secret.sh guardian_secret_key
   # Force ECS redeployment to pick up new key
   aws ecs update-service --force-new-deployment ...
   ```

2. Rotate all secrets (see `.env.example` rotation table).

3. Isolate affected ECS tasks if breach is in-progress:
   ```bash
   # Scale service to 0 temporarily
   aws ecs update-service \
     --cluster healthtrack-production-cluster \
     --service healthtrack-production-api \
     --desired-count 0
   ```

4. Preserve audit logs — do not clear `audit_logs` table.

5. Notify CISO and legal within 1 hour. HIPAA Breach Notification Rule
   requires notification within 60 days (60-day clock starts at discovery).

6. Contact AWS Support (Business/Enterprise support) for assistance with
   VPC flow log analysis and GuardDuty findings.
