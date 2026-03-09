output "alb_dns_name" {
  description = "DNS name of the Application Load Balancer."
  value       = module.compute.alb_dns_name
}

output "api_ecr_repository_url" {
  description = "ECR repository URL for the API image."
  value       = module.compute.ecr_repository_url
}

output "rds_endpoint" {
  description = "RDS cluster writer endpoint."
  value       = module.database.endpoint
  sensitive   = true
}

output "redis_primary_endpoint" {
  description = "ElastiCache Redis primary endpoint."
  value       = module.cache.primary_endpoint
  sensitive   = true
}

output "vpc_id" {
  description = "VPC ID."
  value       = module.networking.vpc_id
}

output "ecs_cluster_arn" {
  description = "ECS Fargate cluster ARN."
  value       = module.compute.cluster_arn
}

output "cloudwatch_log_group" {
  description = "CloudWatch log group name for the API."
  value       = aws_cloudwatch_log_group.api.name
}
