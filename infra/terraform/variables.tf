variable "aws_region" {
  description = "AWS region for all resources."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment: staging | production"
  type        = string
  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment must be 'staging' or 'production'."
  }
}

variable "app_name" {
  description = "Application name prefix used in resource names."
  type        = string
  default     = "healthtrack"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "AZs to spread resources across."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b", "us-east-1c"]
}

# ── ECS / API ────────────────────────────────────────────────────────────────

variable "api_image_tag" {
  description = "ECR image tag for the Elixir API container."
  type        = string
}

variable "api_cpu" {
  description = "ECS task CPU units (1024 = 1 vCPU)."
  type        = number
  default     = 1024
}

variable "api_memory_mb" {
  description = "ECS task memory in MiB."
  type        = number
  default     = 2048
}

variable "api_desired_count" {
  description = "Desired number of ECS tasks."
  type        = number
  default     = 2
}

variable "api_min_count" {
  description = "Minimum tasks for auto-scaling."
  type        = number
  default     = 2
}

variable "api_max_count" {
  description = "Maximum tasks for auto-scaling."
  type        = number
  default     = 20
}

# ── RDS PostgreSQL ────────────────────────────────────────────────────────────

variable "db_instance_class" {
  description = "RDS instance class."
  type        = string
  default     = "db.t4g.medium"
}

variable "db_allocated_storage_gb" {
  description = "Initial allocated storage for RDS in GiB."
  type        = number
  default     = 100
}

variable "db_max_allocated_storage_gb" {
  description = "Maximum auto-scaled storage for RDS in GiB."
  type        = number
  default     = 500
}

variable "db_name" {
  description = "Name of the PostgreSQL database."
  type        = string
  default     = "healthtrack"
}

variable "db_username" {
  description = "Master username for RDS (stored in Secrets Manager)."
  type        = string
  sensitive   = true
}

variable "db_multi_az" {
  description = "Enable Multi-AZ for RDS (always true in production)."
  type        = bool
  default     = true
}

variable "db_backup_retention_days" {
  description = "Automated backup retention. HIPAA requires >= 7 days."
  type        = number
  default     = 35
}

# ── ElastiCache Redis ─────────────────────────────────────────────────────────

variable "redis_node_type" {
  description = "ElastiCache node type."
  type        = string
  default     = "cache.t4g.medium"
}

variable "redis_num_shards" {
  description = "Number of shards in the Redis cluster."
  type        = number
  default     = 2
}

variable "redis_replicas_per_shard" {
  description = "Read replicas per shard."
  type        = number
  default     = 1
}

# ── Secrets ───────────────────────────────────────────────────────────────────

variable "secrets_manager_prefix" {
  description = "Prefix for all Secrets Manager secret names."
  type        = string
  default     = "healthtrack"
}
