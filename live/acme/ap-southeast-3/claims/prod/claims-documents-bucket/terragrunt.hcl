include "root" {
  path = find_in_parent_folders()
}

terraform {
  source = "${get_repo_root()}/modules//s3-bucket"
}

# Customer KTP and medical documents (personal and health data).
# Current objects never expire here: the retention period comes from legal/compliance
# (docs/claims-documents.md). Old versions of overwritten/deleted files go after 30 days.
inputs = {
  name           = "acme-claims-documents-prod"
  versioning     = true
  kms_encryption = true

  lifecycle_rules = [
    {
      id                                 = "old-versions"
      prefix                             = ""
      noncurrent_version_expiration_days = 30
    },
  ]
}
