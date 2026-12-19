terraform {
  required_version = ">= 1.6.0"

  # Local state for the laptop phase. It will move to a remote backend
  # (S3 + locking) only in the AWS phase.
  backend "local" {
    path = "terraform.tfstate"
  }

  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}
