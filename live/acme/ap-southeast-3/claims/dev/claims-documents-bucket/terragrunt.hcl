include "root" {
  path = find_in_parent_folders()
}

terraform {
  source = "${get_repo_root()}/modules//s3-bucket"
}

# Customer KTP and medical documents. Dev holds test files only, never real customer data.
inputs = {
  name           = "acme-claims-documents-dev"
  versioning     = true
  kms_encryption = true

  lifecycle_rules = [
    {
      id                                     = "dev-cleanup"
      prefix                                 = ""
      expiration_days                        = 30
      noncurrent_version_expiration_days     = 7
      abort_incomplete_multipart_upload_days = 1
    },
  ]
}
