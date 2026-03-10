variable "name_prefix" { type = string }
variable "environment" { type = string }
variable "vpc_id" { type = string }
variable "db_subnet_group_name" { type = string }
variable "rds_sg_id" { type = string }
variable "db_instance_class" { type = string }
variable "db_allocated_storage_gb" { type = number }
variable "db_max_allocated_storage_gb" { type = number }
variable "db_name" { type = string }
variable "db_username" { type = string; sensitive = true }
variable "db_multi_az" { type = bool }
variable "db_backup_retention_days" { type = number }
variable "secrets_prefix" { type = string }
