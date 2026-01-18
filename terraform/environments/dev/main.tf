# DocAI Platform - Development Environment
# Terraform configuration for dev deployment

terraform {
  required_version = ">= 1.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Backend configuration for state management
  # Uncomment for production use
  # backend "s3" {
  #   bucket         = "docai-terraform-state"
  #   key            = "dev/terraform.tfstate"
  #   region         = "us-east-1"
  #   encrypt        = true
  #   dynamodb_table = "terraform-locks"
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "docai-platform"
      Environment = "dev"
      ManagedBy   = "Terraform"
    }
  }
}

# Variables
variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "dev"
}

# Data sources
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# S3 Module - Document Storage
module "s3" {
  source = "../../modules/s3"

  environment  = var.environment
  project_name = "docai"
}

# DynamoDB Module - Data Storage
module "dynamodb" {
  source = "../../modules/dynamodb"

  environment  = var.environment
  project_name = "docai"
}

# Cognito Module - Authentication
module "cognito" {
  source = "../../modules/cognito"

  environment  = var.environment
  project_name = "docai"
}

# Lambda Module - Processing Functions
module "lambda" {
  source = "../../modules/lambda"

  environment         = var.environment
  project_name        = "docai"
  documents_bucket    = module.s3.documents_bucket
  documents_table_arn = module.dynamodb.documents_table_arn
  users_table_arn     = module.dynamodb.users_table_arn
}

# API Gateway Module - REST API
module "api_gateway" {
  source = "../../modules/api-gateway"

  environment              = var.environment
  project_name             = "docai"
  cognito_user_pool_arn    = module.cognito.user_pool_arn
  upload_lambda_invoke_arn = module.lambda.upload_handler_invoke_arn
  upload_lambda_name       = module.lambda.upload_handler_name
}

# Monitoring Module - CloudWatch
module "monitoring" {
  source = "../../modules/monitoring"

  environment    = var.environment
  project_name   = "docai"
  api_gateway_id = module.api_gateway.api_id
  api_stage_name = module.api_gateway.stage_name
}

# Outputs
output "api_endpoint" {
  description = "API Gateway endpoint URL"
  value       = module.api_gateway.api_endpoint
}

output "cognito_user_pool_id" {
  description = "Cognito User Pool ID"
  value       = module.cognito.user_pool_id
}

output "cognito_client_id" {
  description = "Cognito App Client ID"
  value       = module.cognito.client_id
}

output "documents_bucket" {
  description = "S3 bucket for documents"
  value       = module.s3.documents_bucket
}
