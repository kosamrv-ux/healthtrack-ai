variable "name_prefix" { type = string }
variable "vpc_id" { type = string }
variable "redis_subnet_group_name" { type = string }
variable "redis_sg_id" { type = string }
variable "node_type" { type = string }
variable "num_shards" { type = number }
variable "replicas_per_shard" { type = number }
variable "automatic_failover" { type = bool }
variable "at_rest_encryption" { type = bool; default = true }
variable "in_transit_encryption" { type = bool; default = true }
variable "secrets_prefix" { type = string; default = "healthtrack" }
