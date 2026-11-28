variable "bucket_name" {
  type        = string
  description = "Globally unique name of the S3 bucket that stores Terraform state."
}

variable "region" {
  type        = string
  default     = "us-east-1"
  description = "AWS region (or the region label used by the S3-compatible service)."
}

variable "dynamodb_table_name" {
  type        = string
  default     = "sistemas-tfstate-locks"
  description = "DynamoDB table used for Terraform state locking."
}

variable "kms_key_id" {
  type        = string
  default     = null
  description = "Optional KMS key ARN. When null, SSE-S3 (AES256) is used."
}

variable "s3_sse_enabled" {
  type        = bool
  default     = true
  description = "Apply PutBucketEncryption. Disable for S3-compatible local backends without AES256/KMS support."
}

variable "s3_public_access_block" {
  type        = bool
  default     = true
  description = "Apply PutBucketPublicAccessBlock. Disable for MinIO/Silo, which does not implement this API."
}

variable "dynamodb_sse_enabled" {
  type        = bool
  default     = true
  description = "Enable DynamoDB server-side encryption. Disable for DynamoDB Local."
}

variable "dynamodb_tags_enabled" {
  type        = bool
  default     = true
  description = "Apply tags to the lock table. Disable for DynamoDB Local, which has no TagResource API."
}

variable "endpoints" {
  type        = map(string)
  default     = {}
  description = "Override AWS service endpoints, e.g. { s3 = \"http://minio:9000\", dynamodb = \"http://dynamodb-local:8000\" }."
}

variable "s3_use_path_style" {
  type        = bool
  default     = false
  description = "Enable path-style S3 addressing. Set to true for MinIO."
}

variable "is_minio" {
  type        = bool
  default     = false
  description = "Skip AWS-specific credential/metadata/account checks when using MinIO-compatible services."
}

variable "tags" {
  type = map(string)
  default = {
    managed-by = "terraform"
    project    = "sistemasdistribuidos"
  }
  description = "Tags applied to the bucket and lock table."
}
