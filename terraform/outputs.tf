output "bucket_name" {
  description = "S3 bucket name"
  value       = aws_s3_bucket.backup.id
}

output "kms_key_arn" {
  description = "KMS key ARN used for S3 SSE"
  value       = aws_kms_key.backup.arn
}

output "iam_user" {
  description = "IAM user for backup scripts"
  value       = aws_iam_user.backup.name
}

output "ssm_parameters" {
  description = "SSM parameter paths for backup credentials and config"
  value = {
    access_key_id     = aws_ssm_parameter.access_key_id.name
    secret_access_key = aws_ssm_parameter.secret_access_key.name
    bucket_name       = aws_ssm_parameter.bucket_name.name
    kms_key_id        = aws_ssm_parameter.kms_key_id.name
  }
}
