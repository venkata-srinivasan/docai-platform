# Monitoring Module
# CloudWatch dashboards and alarms for DocAI Platform

variable "environment" {
  type = string
}

variable "project_name" {
  type = string
}

variable "api_gateway_id" {
  type = string
}

variable "api_stage_name" {
  type = string
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${local.name_prefix}-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "API Requests"
          region = data.aws_region.current.name
          metrics = [
            ["AWS/ApiGateway", "Count", "ApiId", var.api_gateway_id, "Stage", var.api_stage_name]
          ]
          stat   = "Sum"
          period = 300
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "API Latency (p95)"
          region = data.aws_region.current.name
          metrics = [
            ["AWS/ApiGateway", "Latency", "ApiId", var.api_gateway_id, "Stage", var.api_stage_name]
          ]
          stat   = "p95"
          period = 300
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "API Errors (4xx/5xx)"
          region = data.aws_region.current.name
          metrics = [
            ["AWS/ApiGateway", "4XXError", "ApiId", var.api_gateway_id, "Stage", var.api_stage_name],
            [".", "5XXError", ".", ".", ".", "."]
          ]
          stat   = "Sum"
          period = 300
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "Lambda Duration"
          region = data.aws_region.current.name
          metrics = [
            ["AWS/Lambda", "Duration", "FunctionName", "${local.name_prefix}-upload-handler"],
            [".", ".", ".", "${local.name_prefix}-document-processor"]
          ]
          stat   = "Average"
          period = 300
        }
      }
    ]
  })
}

data "aws_region" "current" {}

# High Error Rate Alarm
resource "aws_cloudwatch_metric_alarm" "high_error_rate" {
  alarm_name          = "${local.name_prefix}-high-error-rate"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "5XXError"
  namespace           = "AWS/ApiGateway"
  period              = 300
  statistic           = "Sum"
  threshold           = 10
  alarm_description   = "High 5xx error rate detected"

  dimensions = {
    ApiId = var.api_gateway_id
    Stage = var.api_stage_name
  }

  alarm_actions = []  # Add SNS topic ARN for notifications

  tags = {
    Environment = var.environment
  }
}

# High Latency Alarm
resource "aws_cloudwatch_metric_alarm" "high_latency" {
  alarm_name          = "${local.name_prefix}-high-latency"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "Latency"
  namespace           = "AWS/ApiGateway"
  period              = 300
  extended_statistic  = "p99"
  threshold           = 5000  # 5 seconds
  alarm_description   = "API latency p99 > 5s"

  dimensions = {
    ApiId = var.api_gateway_id
    Stage = var.api_stage_name
  }

  alarm_actions = []

  tags = {
    Environment = var.environment
  }
}

output "dashboard_url" {
  value = "https://${data.aws_region.current.name}.console.aws.amazon.com/cloudwatch/home#dashboards:name=${aws_cloudwatch_dashboard.main.dashboard_name}"
}
