########################################################################
# HealthTrack AI — Root Terraform Configuration
# Environment: staging | production
# Region: us-east-1 (primary), us-west-2 (DR)
########################################################################

locals {
  name_prefix = "${var.app_name}-${var.environment}"
  is_prod     = var.environment == "production"
}

########################################################################
# Networking
########################################################################

module "networking" {
  source = "./modules/networking"

  name_prefix        = local.name_prefix
  vpc_cidr           = var.vpc_cidr
  availability_zones = var.availability_zones
}

########################################################################
# Compute — ECS Fargate API cluster
########################################################################

module "compute" {
  source = "./modules/compute"

  name_prefix       = local.name_prefix
  environment       = var.environment
  vpc_id            = module.networking.vpc_id
  private_subnet_ids = module.networking.private_subnet_ids
  public_subnet_ids  = module.networking.public_subnet_ids
  alb_sg_id         = module.networking.alb_sg_id
  ecs_sg_id         = module.networking.ecs_sg_id

  api_image_uri    = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com/${local.name_prefix}-api:${var.api_image_tag}"
  api_cpu          = var.api_cpu
  api_memory_mb    = var.api_memory_mb
  api_desired_count = var.api_desired_count
  api_min_count    = var.api_min_count
  api_max_count    = var.api_max_count

  db_secret_arn       = module.database.db_secret_arn
  redis_endpoint      = module.cache.primary_endpoint
  secrets_prefix      = var.secrets_manager_prefix
  log_group_name      = aws_cloudwatch_log_group.api.name
  execution_role_arn  = aws_iam_role.ecs_execution.arn
  task_role_arn       = aws_iam_role.ecs_task.arn
}

########################################################################
# Database — RDS PostgreSQL 15
########################################################################

module "database" {
  source = "./modules/database"

  name_prefix                 = local.name_prefix
  environment                 = var.environment
  vpc_id                      = module.networking.vpc_id
  db_subnet_group_name        = module.networking.db_subnet_group_name
  rds_sg_id                   = module.networking.rds_sg_id

  db_instance_class           = var.db_instance_class
  db_allocated_storage_gb     = var.db_allocated_storage_gb
  db_max_allocated_storage_gb = var.db_max_allocated_storage_gb
  db_name                     = var.db_name
  db_username                 = var.db_username
  db_multi_az                 = var.db_multi_az
  db_backup_retention_days    = var.db_backup_retention_days

  secrets_prefix              = var.secrets_manager_prefix
}

########################################################################
# Cache — ElastiCache Redis 7 (cluster mode enabled)
########################################################################

module "cache" {
  source = "./modules/cache"

  name_prefix              = local.name_prefix
  vpc_id                   = module.networking.vpc_id
  redis_subnet_group_name  = module.networking.redis_subnet_group_name
  redis_sg_id              = module.networking.redis_sg_id

  node_type              = var.redis_node_type
  num_shards             = var.redis_num_shards
  replicas_per_shard     = var.redis_replicas_per_shard
  automatic_failover     = local.is_prod
  at_rest_encryption     = true
  in_transit_encryption  = true
}

########################################################################
# CloudWatch Logs
########################################################################

resource "aws_cloudwatch_log_group" "api" {
  name              = "/ecs/${local.name_prefix}/api"
  retention_in_days = local.is_prod ? 365 : 30

  tags = {
    Component = "api"
  }
}

########################################################################
# IAM roles for ECS
########################################################################

data "aws_caller_identity" "current" {}

resource "aws_iam_role" "ecs_execution" {
  name               = "${local.name_prefix}-ecs-execution"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

resource "aws_iam_role" "ecs_task" {
  name               = "${local.name_prefix}-ecs-task"
  assume_role_policy = data.aws_iam_policy_document.ecs_assume.json
}

data "aws_iam_policy_document" "ecs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy_attachment" "execution_policy" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "task_secrets" {
  name = "${local.name_prefix}-task-secrets"
  role = aws_iam_role.ecs_task.id

  policy = data.aws_iam_policy_document.task_secrets.json
}

data "aws_iam_policy_document" "task_secrets" {
  statement {
    sid     = "ReadSecrets"
    actions = ["secretsmanager:GetSecretValue"]
    resources = [
      "arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.secrets_manager_prefix}/*"
    ]
  }

  statement {
    sid     = "WriteLogs"
    actions = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.api.arn}:*"]
  }
}
