# Remote state resources. Bootstrap with a local backend first: the bucket and
# lock table cannot live in the state they are creating.
provider "aws" {
  region = var.region

  # AWS provider v5+ expects `endpoints` as a block, not a map argument.
  # Empty by default; set both keys for MinIO + DynamoDB Local.
  endpoints {
    s3       = lookup(var.endpoints, "s3", null)
    dynamodb = lookup(var.endpoints, "dynamodb", null)
  }
  s3_use_path_style           = var.s3_use_path_style
  skip_credentials_validation = var.is_minio
  skip_metadata_api_check     = var.is_minio
  skip_requesting_account_id  = var.is_minio
  skip_region_validation      = var.is_minio
}

resource "aws_s3_bucket" "state" {
  bucket = var.bucket_name

  tags = var.tags
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  # S3-compatible local backends may return 501 for AES256 without KMS.
  count  = var.s3_sse_enabled ? 1 : 0
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      # AES256 is used when SSE is enabled and no KMS key is supplied.
      sse_algorithm     = var.kms_key_id != null ? "aws:kms" : "AES256"
      kms_master_key_id = var.kms_key_id
    }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  # MinIO does not implement the AWS public-access-block API.
  count  = var.s3_public_access_block ? 1 : 0
  bucket = aws_s3_bucket.state.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_dynamodb_table" "state_lock" {
  name         = var.dynamodb_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }

  # DynamoDB Local does not support SSE configuration.
  server_side_encryption {
    enabled = var.dynamodb_sse_enabled
  }

  # DynamoDB Local does not implement TagResource.
  tags = var.dynamodb_tags_enabled ? var.tags : null
}
