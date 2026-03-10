output "primary_endpoint" {
  value     = aws_elasticache_replication_group.redis.configuration_endpoint_address
  sensitive = true
}

output "redis_secret_arn" {
  value = aws_secretsmanager_secret.redis_auth.arn
}
