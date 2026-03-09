variable "name_prefix" { type = string }
variable "environment" { type = string }
variable "vpc_id" { type = string }
variable "private_subnet_ids" { type = list(string) }
variable "public_subnet_ids" { type = list(string) }
variable "alb_sg_id" { type = string }
variable "ecs_sg_id" { type = string }
variable "api_image_uri" { type = string }
variable "api_cpu" { type = number }
variable "api_memory_mb" { type = number }
variable "api_desired_count" { type = number }
variable "api_min_count" { type = number }
variable "api_max_count" { type = number }
variable "db_secret_arn" { type = string }
variable "redis_endpoint" { type = string }
variable "secrets_prefix" { type = string }
variable "log_group_name" { type = string }
variable "execution_role_arn" { type = string }
variable "task_role_arn" { type = string }
variable "api_hostname" { type = string; default = "api.healthtrack.ai" }
variable "acm_certificate_arn" { type = string; default = "" }
