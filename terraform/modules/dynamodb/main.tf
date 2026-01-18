# DynamoDB Module
# Multi-tenant data storage for DocAI Platform

variable "environment" {
  description = "Environment name"
  type        = string
}

variable "project_name" {
  description = "Project name"
  type        = string
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# Documents Table - Stores document metadata and extraction results
resource "aws_dynamodb_table" "documents" {
  name         = "${local.name_prefix}-documents"
  billing_mode = "PAY_PER_REQUEST"  # Serverless, scales automatically
  hash_key     = "tenant_id"
  range_key    = "document_id"

  attribute {
    name = "tenant_id"
    type = "S"
  }

  attribute {
    name = "document_id"
    type = "S"
  }

  attribute {
    name = "status"
    type = "S"
  }

  attribute {
    name = "created_at"
    type = "S"
  }

  # GSI for querying by status (e.g., find all processing documents)
  global_secondary_index {
    name            = "status-index"
    hash_key        = "tenant_id"
    range_key       = "status"
    projection_type = "ALL"
  }

  # GSI for time-based queries
  global_secondary_index {
    name            = "created-at-index"
    hash_key        = "tenant_id"
    range_key       = "created_at"
    projection_type = "ALL"
  }

  # Enable TTL for automatic cleanup of old documents
  ttl {
    attribute_name = "expires_at"
    enabled        = true
  }

  # Point-in-time recovery for data protection
  point_in_time_recovery {
    enabled = var.environment == "prod" ? true : false
  }

  tags = {
    Environment = var.environment
    Purpose     = "Document metadata and results"
  }
}

# Users/Tenants Table - Customer information and settings
resource "aws_dynamodb_table" "users" {
  name         = "${local.name_prefix}-users"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "tenant_id"

  attribute {
    name = "tenant_id"
    type = "S"
  }

  attribute {
    name = "email"
    type = "S"
  }

  # GSI for email lookups
  global_secondary_index {
    name            = "email-index"
    hash_key        = "email"
    projection_type = "ALL"
  }

  point_in_time_recovery {
    enabled = var.environment == "prod" ? true : false
  }

  tags = {
    Environment = var.environment
    Purpose     = "User and tenant data"
  }
}

# Usage Table - Track API usage for billing
resource "aws_dynamodb_table" "usage" {
  name         = "${local.name_prefix}-usage"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "tenant_id"
  range_key    = "period"  # e.g., "2024-01" for monthly

  attribute {
    name = "tenant_id"
    type = "S"
  }

  attribute {
    name = "period"
    type = "S"
  }

  tags = {
    Environment = var.environment
    Purpose     = "Usage tracking for billing"
  }
}

# Outputs
output "documents_table_name" {
  value = aws_dynamodb_table.documents.name
}

output "documents_table_arn" {
  value = aws_dynamodb_table.documents.arn
}

output "users_table_name" {
  value = aws_dynamodb_table.users.name
}

output "users_table_arn" {
  value = aws_dynamodb_table.users.arn
}

output "usage_table_name" {
  value = aws_dynamodb_table.usage.name
}

output "usage_table_arn" {
  value = aws_dynamodb_table.usage.arn
}
