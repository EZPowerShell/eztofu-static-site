terraform {
  required_version = ">= 1.10.0"

  required_providers {
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }

    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.69"

      # CloudFront only accepts ACM certificates issued in us-east-1
      configuration_aliases = [aws.us_east_1]
    }

    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
  }
}
