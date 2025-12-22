# AWS Deployment Guide

HealthTrack AI runs on AWS using the following managed services:

```
Route 53
   └─► CloudFront (CDN)
         ├─► S3 (React frontend static files)
         └─► Application Load Balancer
               └─► ECS Fargate (backend, ai-service)
                     ├─► RDS PostgreSQL 15 (Multi-AZ, encrypted)
                     └─► ElastiCache Redis 7 (cluster mode off, encrypted at rest)
```

## Prerequisites

- AWS CLI v2 configured with appropriate profile
- Docker (for building and pushing images to ECR)
- `make` (Makefile targets wrap the deploy steps)

## Secrets Management

All secrets are stored in **AWS Secrets Manager** and injected at container start via the ECS `secrets` block in the task definition. No secrets are baked into Docker images or stored as plaintext environment variables.

Required secrets (path prefix: `healthtrack/prod/`):

| Secret Name            | Description                                 |
|------------------------|---------------------------------------------|
| `SECRET_KEY_BASE`      | 64-byte Phoenix secret key base             |
| `DATABASE_URL`         | PostgreSQL connection string (RDS endpoint) |
| `REDIS_URL`            | Redis connection string (ElastiCache)       |
| `ENCRYPTION_KEY`       | 32-byte base64 key for cloak_ecto vault     |
| `GUARDIAN_SECRET_KEY`  | HS512 JWT signing key                       |
| `WEARABLE_WEBHOOK_SECRET` | HMAC-SHA256 key for wearable ingest      |

Generate secure values:
```bash
# Phoenix secret key base
mix phx.gen.secret

# Encryption key (32 bytes → base64)
openssl rand -base64 32

# Guardian secret
openssl rand -hex 64
```

## Deploying

### 1. Push Docker images to ECR

```bash
# Authenticate
aws ecr get-login-password --region us-east-1 | \
  docker login --username AWS --password-stdin \
  ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com

# Build and push backend
docker build -t healthtrack-backend --target production ./backend
docker tag healthtrack-backend:latest \
  ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/healthtrack-ai/backend:latest
docker push ACCOUNT_ID.dkr.ecr.us-east-1.amazonaws.com/healthtrack-ai/backend:latest

# Repeat for ai-service
```

### 2. Register the task definition

```bash
aws ecs register-task-definition \
  --cli-input-json file://infra/aws/ecs-task-definition.json
```

### 3. Update the ECS service

```bash
aws ecs update-service \
  --cluster healthtrack-production \
  --service healthtrack-backend \
  --force-new-deployment
```

### 4. Deploy the frontend

```bash
# Build the React app
cd frontend && npm run build

# Sync to S3 (assets get a 1-year cache; index.html gets no-cache)
aws s3 sync dist/ s3://healthtrack-frontend-ACCOUNT_ID/ \
  --cache-control "max-age=31536000,immutable" \
  --exclude "index.html"

aws s3 cp dist/index.html s3://healthtrack-frontend-ACCOUNT_ID/ \
  --cache-control "no-store,no-cache,must-revalidate"

# Invalidate CloudFront cache for index.html
aws cloudfront create-invalidation \
  --distribution-id EDFDVBD6EXAMPLE \
  --paths "/index.html"
```

## Database Migrations

Migrations run as a one-off ECS task before each backend deployment:

```bash
aws ecs run-task \
  --cluster healthtrack-production \
  --task-definition healthtrack-ai-backend \
  --overrides '{"containerOverrides":[{"name":"backend","command":["bin/healthtrack","eval","Healthtrack.Release.migrate"]}]}' \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[subnet-xxx],securityGroups=[sg-xxx]}"
```

## Monitoring

- **Application logs**: CloudWatch Logs — `/ecs/healthtrack-ai/backend`
- **Metrics**: CloudWatch Container Insights enabled on the ECS cluster
- **Alerts**: CloudWatch Alarms on CPU > 70%, memory > 80%, and ALB 5xx rate > 1%
- **Audit logs**: PostgreSQL `audit_logs` table exported to CloudWatch Logs via a scheduled Lambda
