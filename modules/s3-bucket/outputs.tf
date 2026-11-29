output "bucket_name" {
  value = aws_s3_bucket.this.id
}

output "bucket_arn" {
  value = aws_s3_bucket.this.arn
}

output "kms_key_arn" {
  description = "KMS key ARN, or null when kms_encryption is false."
  value       = var.kms_encryption ? aws_kms_key.this[0].arn : null
}
