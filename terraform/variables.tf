variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Project name used for resource naming and tagging"
  type        = string
  default     = "db-backup-utility"
}

variable "backup_retention_days" {
  description = "Days before backup objects expire"
  type        = number
  default     = 30
}
