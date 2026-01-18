# Cognito Module
# User authentication for DocAI Platform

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

# User Pool
resource "aws_cognito_user_pool" "main" {
  name = "${local.name_prefix}-users"

  # Username configuration
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  # Password policy
  password_policy {
    minimum_length    = 12
    require_lowercase = true
    require_numbers   = true
    require_symbols   = true
    require_uppercase = true
  }

  # Account recovery
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  # Email configuration
  email_configuration {
    email_sending_account = "COGNITO_DEFAULT"
  }

  # Schema - custom attributes
  schema {
    name                = "tenant_id"
    attribute_data_type = "String"
    mutable             = false

    string_attribute_constraints {
      min_length = 1
      max_length = 256
    }
  }

  schema {
    name                = "tier"
    attribute_data_type = "String"
    mutable             = true

    string_attribute_constraints {
      min_length = 1
      max_length = 50
    }
  }

  # MFA configuration
  mfa_configuration = var.environment == "prod" ? "OPTIONAL" : "OFF"

  tags = {
    Environment = var.environment
  }
}

# User Pool Client - for API authentication
resource "aws_cognito_user_pool_client" "api_client" {
  name         = "${local.name_prefix}-api-client"
  user_pool_id = aws_cognito_user_pool.main.id

  # OAuth settings
  allowed_oauth_flows                  = ["client_credentials"]
  allowed_oauth_scopes                 = ["docai/read", "docai/write"]
  allowed_oauth_flows_user_pool_client = true
  generate_secret                      = true

  # Token validity
  access_token_validity  = 1   # hours
  refresh_token_validity = 30  # days

  # Prevent user existence errors
  prevent_user_existence_errors = "ENABLED"

  explicit_auth_flows = [
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
    "ALLOW_USER_SRP_AUTH"
  ]
}

# User Pool Client - for web app
resource "aws_cognito_user_pool_client" "web_client" {
  name         = "${local.name_prefix}-web-client"
  user_pool_id = aws_cognito_user_pool.main.id

  # No secret for public client
  generate_secret = false

  # Token validity
  access_token_validity  = 1   # hours
  refresh_token_validity = 30  # days

  prevent_user_existence_errors = "ENABLED"

  explicit_auth_flows = [
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
    "ALLOW_USER_SRP_AUTH"
  ]

  # Callback URLs (update for your domain)
  callback_urls = var.environment == "prod" ? [
    "https://app.docai.example.com/callback"
  ] : [
    "http://localhost:3000/callback",
    "https://dev.docai.example.com/callback"
  ]

  logout_urls = var.environment == "prod" ? [
    "https://app.docai.example.com/logout"
  ] : [
    "http://localhost:3000/logout"
  ]
}

# Resource Server - define API scopes
resource "aws_cognito_resource_server" "docai" {
  identifier   = "docai"
  name         = "DocAI API"
  user_pool_id = aws_cognito_user_pool.main.id

  scope {
    scope_name        = "read"
    scope_description = "Read access to documents"
  }

  scope {
    scope_name        = "write"
    scope_description = "Write access to upload documents"
  }
}

# User Pool Domain
resource "aws_cognito_user_pool_domain" "main" {
  domain       = "${local.name_prefix}-auth"
  user_pool_id = aws_cognito_user_pool.main.id
}

# Outputs
output "user_pool_id" {
  value = aws_cognito_user_pool.main.id
}

output "user_pool_arn" {
  value = aws_cognito_user_pool.main.arn
}

output "client_id" {
  value = aws_cognito_user_pool_client.web_client.id
}

output "api_client_id" {
  value = aws_cognito_user_pool_client.api_client.id
}

output "domain" {
  value = aws_cognito_user_pool_domain.main.domain
}
