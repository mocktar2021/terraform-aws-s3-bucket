terraform {
  required_version = ">= 1.5.7"

  required_providers {
    aws = {
      source = "hashicorp/aws"
      # Modified by Mocktar - Sync with upstream v5.11.0+ (#382)
      # bucket_namespace argument requires aws provider >= 6.37
      version = ">= 6.37, < 7.0"
    }
  }
}
