########################################################################
# Cache Module — ElastiCache Redis 7 (cluster mode enabled)
########################################################################

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id = "${var.name_prefix}-redis"
  description          = "HealthTrack session + query cache (Redis 7, cluster mode)"

  engine               = "redis"
  engine_version       = "7.1"
  node_type            = var.node_type
  num_node_groups      = var.num_shards
  replicas_per_node_group = var.replicas_per_shard

  parameter_group_name = aws_elasticache_parameter_group.redis7.name
  subnet_group_name    = var.redis_subnet_group_name
  security_group_ids   = [var.redis_sg_id]

  automatic_failover_enabled = var.automatic_failover
  multi_az_enabled           = var.automatic_failover
  at_rest_encryption_enabled = var.at_rest_encryption
  transit_encryption_enabled = var.in_transit_encryption
  auth_token                 = random_password.redis_auth.result
  auth_token_update_strategy = "ROTATE"

  # Snapshot for HIPAA-compliant point-in-time recovery
  snapshot_retention_limit = 7
  snapshot_window          = "05:00-06:00"
  maintenance_window       = "sun:06:00-sun:07:00"

  apply_immediately          = false
  auto_minor_version_upgrade = true

  log_delivery_configuration {
    destination      = aws_cloudwatch_log_group.redis_slow.name
    destination_type = "cloudwatch-logs"
    log_format       = "json"
    log_type         = "slow-log"
  }

  log_delivery_configuration {
    destination      = aws_cloudwatch_log_group.redis_engine.name
    destination_type = "cloudwatch-logs"
    log_format       = "json"
    log_type         = "engine-log"
  }
}

resource "random_password" "redis_auth" {
  length           = 32
  special          = false  # Redis auth token: alphanumeric only
  override_special = ""
}

resource "aws_secretsmanager_secret" "redis_auth" {
  name                    = "${var.secrets_prefix}/redis/auth_token"
  description             = "ElastiCache Redis AUTH token"
  recovery_window_in_days = 7
}

resource "aws_secretsmanager_secret_version" "redis_auth" {
  secret_id     = aws_secretsmanager_secret.redis_auth.id
  secret_string = random_password.redis_auth.result
}

resource "aws_elasticache_parameter_group" "redis7" {
  name   = "${var.name_prefix}-redis7"
  family = "redis7"

  parameter {
    name  = "maxmemory-policy"
    value = "volatile-lru"  # Evict keys with TTL first (session + cache TTLs are always set)
  }

  parameter {
    name  = "slowlog-log-slower-than"
    value = "10000"  # Log commands taking > 10 ms
  }

  parameter {
    name  = "notify-keyspace-events"
    value = "Ex"  # Expired key events (for session invalidation listeners)
  }
}

resource "aws_cloudwatch_log_group" "redis_slow" {
  name              = "/elasticache/${var.name_prefix}/slow-log"
  retention_in_days = 30
}

resource "aws_cloudwatch_log_group" "redis_engine" {
  name              = "/elasticache/${var.name_prefix}/engine-log"
  retention_in_days = 30
}
