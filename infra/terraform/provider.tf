terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }

  # Remote state stored in S3 with DynamoDB locking.
  # Bucket and lock table are bootstrapped separately via infra/terraform/bootstrap/.
  backend "s3" {
    bucket         = "healthtrack-tfstate-prod"
    key            = "healthtrack/prod/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    kms_key_id     = "alias/healthtrack-terraform-state"
    dynamodb_table = "healthtrack-tfstate-lock"
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "healthtrack-ai"
      Environment = var.environment
      ManagedBy   = "terraform"
      Owner       = "platform-team"
      CostCenter  = "eng-infra"
    }
  }
}
