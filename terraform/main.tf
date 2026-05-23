data "aws_caller_identity" "current" {}

locals {
  bucket_name = "${var.project}-${data.aws_caller_identity.current.account_id}"
  tags = {
    Project   = var.project
    ManagedBy = "terraform"
  }
}

# KMS key for S3 SSE
resource "aws_kms_key" "backup" {
  description             = "KMS key for ${var.project} S3 encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  tags                    = local.tags
}

resource "aws_kms_alias" "backup" {
  name          = "alias/${var.project}"
  target_key_id = aws_kms_key.backup.key_id
}

# S3 bucket
resource "aws_s3_bucket" "backup" {
  bucket        = local.bucket_name
  force_destroy = true
  tags          = local.tags
}

resource "aws_s3_bucket_versioning" "backup" {
  bucket = aws_s3_bucket.backup.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.backup.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    id     = "expire-backups"
    status = "Enabled"
    filter {} 
    expiration {
      days = var.backup_retention_days
    }
    noncurrent_version_expiration {
      noncurrent_days = 7
    }
  }
}

resource "aws_s3_bucket_public_access_block" "backup" {
  bucket                  = aws_s3_bucket.backup.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# IAM user with least-privilege access to bucket and KMS key
resource "aws_iam_user" "backup" {
  name = var.project
  tags = local.tags
}

resource "aws_iam_policy" "backup" {
  name        = "${var.project}-policy"
  description = "Least-privilege policy for ${var.project} scripts"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "S3Objects"
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:GetObject", "s3:DeleteObject"]
        Resource = "${aws_s3_bucket.backup.arn}/*"
      },
      {
        Sid      = "S3Bucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = aws_s3_bucket.backup.arn
      },
      {
        Sid      = "KMSUsage"
        Effect   = "Allow"
        Action   = ["kms:GenerateDataKey", "kms:Decrypt"]
        Resource = aws_kms_key.backup.arn
      }
    ]
  })
}

resource "aws_iam_user_policy_attachment" "backup" {
  user       = aws_iam_user.backup.name
  policy_arn = aws_iam_policy.backup.arn
}

resource "aws_iam_access_key" "backup" {
  user = aws_iam_user.backup.name
}

# Store credentials in SSM Parameter Store
resource "aws_ssm_parameter" "access_key_id" {
  name  = "/${var.project}/aws_access_key_id"
  type  = "SecureString"
  value = aws_iam_access_key.backup.id
  tags  = local.tags
}

resource "aws_ssm_parameter" "secret_access_key" {
  name  = "/${var.project}/aws_secret_access_key"
  type  = "SecureString"
  value = aws_iam_access_key.backup.secret
  tags  = local.tags
}

resource "aws_ssm_parameter" "bucket_name" {
  name  = "/${var.project}/s3_bucket_name"
  type  = "String"
  value = aws_s3_bucket.backup.id
  tags  = local.tags
}

resource "aws_ssm_parameter" "kms_key_id" {
  name  = "/${var.project}/kms_key_id"
  type  = "String"
  value = aws_kms_key.backup.key_id
  tags  = local.tags
}
