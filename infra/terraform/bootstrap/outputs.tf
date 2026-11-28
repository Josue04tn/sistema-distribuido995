output "state_bucket_name" {
  value       = aws_s3_bucket.state.id
  description = "Name of the versioned, encrypted state bucket."
}

output "state_bucket_arn" {
  value       = aws_s3_bucket.state.arn
  description = "ARN of the state bucket."
}

output "dynamodb_table_name" {
  value       = aws_dynamodb_table.state_lock.id
  description = "DynamoDB table name to use as dynamodb_table in backend.hcl."
}

output "dynamodb_table_arn" {
  value       = aws_dynamodb_table.state_lock.arn
  description = "ARN of the state locking table."
}

output "backend_hcl_example" {
  value       = <<-EOT
    bucket         = "${aws_s3_bucket.state.id}"
    key            = "dev/terraform.tfstate"
    region         = "${var.region}"
    dynamodb_table = "${aws_dynamodb_table.state_lock.id}"
    encrypt        = ${var.s3_sse_enabled}
  EOT
  description = "Starting point for envs/*/backend.hcl."
}
