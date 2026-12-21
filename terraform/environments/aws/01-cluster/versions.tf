terraform {
  required_version = ">= 1.7.0"

  # Local state on purpose: the AWS Academy sandbox deletes every resource when
  # the session ends, so a remote S3 backend would itself disappear. On a
  # long-lived account this becomes an S3 backend with locking (see README).
  backend "local" {
    path = "terraform.tfstate"
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    http = {
      source  = "hashicorp/http"
      version = "~> 3.4"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    terraform = {
      source = "terraform.io/builtin/terraform"
    }
  }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "gitops-platform"
      ManagedBy = "terraform"
      Phase     = "8-aws"
    }
  }
}
