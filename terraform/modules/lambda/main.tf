# Lambda Module
# Serverless functions for DocAI Platform

variable "environment" {
  type = string
}

variable "project_name" {
  type = string
}

variable "documents_bucket" {
  type = string
}

variable "documents_table_arn" {
  type = string
}

variable "users_table_arn" {
  type = string
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

data "aws_region" "current" {}

# IAM Role for Lambda
resource "aws_iam_role" "lambda_execution" {
  name = "${local.name_prefix}-lambda-execution"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "lambda_permissions" {
  name = "${local.name_prefix}-lambda-permissions"
  role = aws_iam_role.lambda_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:*:*:*"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = "arn:aws:s3:::${var.documents_bucket}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "dynamodb:GetItem",
          "dynamodb:PutItem",
          "dynamodb:UpdateItem",
          "dynamodb:Query"
        ]
        Resource = [
          var.documents_table_arn,
          "${var.documents_table_arn}/index/*",
          var.users_table_arn
        ]
      },
      {
        Effect   = "Allow"
        Action   = ["textract:AnalyzeDocument"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["events:PutEvents"]
        Resource = "*"
      }
    ]
  })
}

# Upload Handler Lambda
resource "aws_lambda_function" "upload_handler" {
  function_name = "${local.name_prefix}-upload-handler"
  role          = aws_iam_role.lambda_execution.arn
  handler       = "upload_handler.lambda_handler"
  runtime       = "python3.11"
  timeout       = 30
  memory_size   = 256

  filename         = data.archive_file.upload_handler.output_path
  source_code_hash = data.archive_file.upload_handler.output_base64sha256

  environment {
    variables = {
      DOCUMENTS_BUCKET = var.documents_bucket
      DOCUMENTS_TABLE  = "${var.project_name}-${var.environment}-documents"
      USAGE_TABLE      = "${var.project_name}-${var.environment}-usage"
    }
  }

  tags = {
    Environment = var.environment
  }
}

data "archive_file" "upload_handler" {
  type        = "zip"
  source_file = "${path.module}/../../../../src/api/upload_handler.py"
  output_path = "${path.module}/upload_handler.zip"
}

# Get Document Lambda
resource "aws_lambda_function" "get_document" {
  function_name = "${local.name_prefix}-get-document"
  role          = aws_iam_role.lambda_execution.arn
  handler       = "get_document.lambda_handler"
  runtime       = "python3.11"
  timeout       = 10
  memory_size   = 128

  filename         = data.archive_file.get_document.output_path
  source_code_hash = data.archive_file.get_document.output_base64sha256

  environment {
    variables = {
      DOCUMENTS_TABLE = "${var.project_name}-${var.environment}-documents"
    }
  }

  tags = {
    Environment = var.environment
  }
}

data "archive_file" "get_document" {
  type        = "zip"
  source_file = "${path.module}/../../../../src/api/get_document.py"
  output_path = "${path.module}/get_document.zip"
}

# Document Processor Lambda
resource "aws_lambda_function" "document_processor" {
  function_name = "${local.name_prefix}-document-processor"
  role          = aws_iam_role.lambda_execution.arn
  handler       = "process_document.lambda_handler"
  runtime       = "python3.11"
  timeout       = 300  # 5 minutes for Textract processing
  memory_size   = 512

  filename         = data.archive_file.document_processor.output_path
  source_code_hash = data.archive_file.document_processor.output_base64sha256

  environment {
    variables = {
      DOCUMENTS_TABLE = "${var.project_name}-${var.environment}-documents"
      EVENT_BUS_NAME  = "default"
    }
  }

  tags = {
    Environment = var.environment
  }
}

data "archive_file" "document_processor" {
  type        = "zip"
  source_file = "${path.module}/../../../../src/document-processor/process_document.py"
  output_path = "${path.module}/document_processor.zip"
}

# S3 trigger for document processor
resource "aws_lambda_permission" "s3_invoke" {
  statement_id  = "AllowS3Invoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.document_processor.function_name
  principal     = "s3.amazonaws.com"
  source_arn    = "arn:aws:s3:::${var.documents_bucket}"
}

# Outputs
output "upload_handler_arn" {
  value = aws_lambda_function.upload_handler.arn
}

output "upload_handler_invoke_arn" {
  value = aws_lambda_function.upload_handler.invoke_arn
}

output "upload_handler_name" {
  value = aws_lambda_function.upload_handler.function_name
}

output "get_document_invoke_arn" {
  value = aws_lambda_function.get_document.invoke_arn
}

output "document_processor_arn" {
  value = aws_lambda_function.document_processor.arn
}
