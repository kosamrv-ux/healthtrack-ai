########################################################################
# CloudWatch Alarms — HealthTrack AI Production Monitoring
########################################################################

locals {
  alarm_prefix = "${local.name_prefix}-alarm"
  sns_topic_arn = aws_sns_topic.alerts.arn
}

########################################################################
# SNS Topic for alarm notifications
########################################################################

resource "aws_sns_topic" "alerts" {
  name = "${local.name_prefix}-alerts"

  tags = {
    Component = "monitoring"
  }
}

resource "aws_sns_topic_subscription" "pagerduty" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "https"
  endpoint  = "https://events.pagerduty.com/integration/${var.pagerduty_integration_key}/enqueue"
}

########################################################################
# API / ECS Alarms
########################################################################

resource "aws_cloudwatch_metric_alarm" "api_5xx_rate" {
  alarm_name          = "${local.alarm_prefix}-api-5xx-rate"
  alarm_description   = "API 5xx error rate > 1% for 5 minutes — possible crash loop or DB failure"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  threshold           = 1.0
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.sns_topic_arn]
  ok_actions          = [local.sns_topic_arn]

  metric_query {
    id          = "error_rate"
    expression  = "5xx / requests * 100"
    label       = "5xx Error Rate (%)"
    return_data = true
  }

  metric_query {
    id = "5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      period      = 60
      stat        = "Sum"
      dimensions = {
        LoadBalancer = module.compute.alb_arn_suffix
      }
    }
  }

  metric_query {
    id = "requests"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      period      = 60
      stat        = "Sum"
      dimensions = {
        LoadBalancer = module.compute.alb_arn_suffix
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "api_latency_p99" {
  alarm_name          = "${local.alarm_prefix}-api-latency-p99"
  alarm_description   = "API p99 latency > 2 s for 5 minutes"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 5
  threshold           = 2000
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.sns_topic_arn]
  ok_actions          = [local.sns_topic_arn]

  metric_name = "TargetResponseTime"
  namespace   = "AWS/ApplicationELB"
  period      = 60
  statistic   = "p99"
  dimensions = {
    LoadBalancer = module.compute.alb_arn_suffix
  }
}

resource "aws_cloudwatch_metric_alarm" "ecs_cpu" {
  alarm_name          = "${local.alarm_prefix}-ecs-cpu"
  alarm_description   = "ECS CPU utilization > 80% for 10 min — auto-scaling may be lagging"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 10
  threshold           = 80
  alarm_actions       = [local.sns_topic_arn]

  metric_name = "CPUUtilization"
  namespace   = "AWS/ECS"
  period      = 60
  statistic   = "Average"
  dimensions = {
    ClusterName = module.compute.cluster_name
    ServiceName = module.compute.service_name
  }
}

resource "aws_cloudwatch_metric_alarm" "oban_queue_depth" {
  alarm_name          = "${local.alarm_prefix}-oban-queue-depth"
  alarm_description   = "Oban scheduled queue depth > 100 for > 10 min — risk scoring worker may be stuck"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  threshold           = 100
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.sns_topic_arn]

  # Custom metric published by PerfReporter telemetry handler
  metric_name = "oban_queue_depth"
  namespace   = "HealthTrack/Oban"
  period      = 300
  statistic   = "Maximum"
  dimensions = {
    Queue       = "scheduled"
    Environment = var.environment
  }
}

########################################################################
# RDS Alarms
########################################################################

resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${local.alarm_prefix}-rds-cpu"
  alarm_description   = "RDS CPU > 80% for 10 min — query optimisation or read replica needed"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 10
  threshold           = 80
  alarm_actions       = [local.sns_topic_arn]
  ok_actions          = [local.sns_topic_arn]

  metric_name = "CPUUtilization"
  namespace   = "AWS/RDS"
  period      = 60
  statistic   = "Average"
  dimensions = {
    DBInstanceIdentifier = module.database.db_instance_id
  }
}

resource "aws_cloudwatch_metric_alarm" "rds_connections" {
  alarm_name          = "${local.alarm_prefix}-rds-connections"
  alarm_description   = "RDS connection count > 180 (max 200) — connection pool exhaustion risk"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 5
  threshold           = 180
  alarm_actions       = [local.sns_topic_arn]

  metric_name = "DatabaseConnections"
  namespace   = "AWS/RDS"
  period      = 60
  statistic   = "Maximum"
  dimensions = {
    DBInstanceIdentifier = module.database.db_instance_id
  }
}

########################################################################
# Redis Alarms
########################################################################

resource "aws_cloudwatch_metric_alarm" "redis_evictions" {
  alarm_name          = "${local.alarm_prefix}-redis-evictions"
  alarm_description   = "Redis evictions > 1000/min — memory pressure, may be evicting session data"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  threshold           = 1000
  alarm_actions       = [local.sns_topic_arn]

  metric_name = "Evictions"
  namespace   = "AWS/ElastiCache"
  period      = 60
  statistic   = "Sum"
  dimensions = {
    ReplicationGroupId = module.cache.replication_group_id
  }
}

########################################################################
# Variables needed for monitoring
########################################################################

variable "pagerduty_integration_key" {
  description = "PagerDuty Events v2 integration key for SNS → PagerDuty routing"
  type        = string
  sensitive   = true
  default     = ""
}
