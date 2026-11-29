variable "name" {
  description = "Bucket name."
  type        = string
}

variable "versioning" {
  description = "Enable object versioning."
  type        = bool
  default     = false
}

variable "force_destroy" {
  description = "Allow Terraform to delete the bucket even if it contains objects. Keep false for anything that holds real data."
  type        = bool
  default     = false
}

variable "kms_encryption" {
  description = "Encrypt with a dedicated customer-managed KMS key (created here) instead of SSE-S3. Use for personal or sensitive data."
  type        = bool
  default     = false
}

variable "lifecycle_rules" {
  description = "Lifecycle rules by prefix (\"\" = whole bucket). Leave expiration_days null to keep current objects forever."
  type = list(object({
    id                                     = string
    prefix                                 = string
    expiration_days                        = optional(number)
    noncurrent_version_expiration_days     = optional(number)
    abort_incomplete_multipart_upload_days = optional(number, 7)
  }))
  default = []
}

variable "tags" {
  description = "Extra tags."
  type        = map(string)
  default     = {}
}
