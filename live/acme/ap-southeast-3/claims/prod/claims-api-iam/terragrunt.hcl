include "root" {
  path = find_in_parent_folders()
}

terraform {
  source = "${get_repo_root()}/modules//irsa-role"
}

dependency "eks" {
  config_path = "../../../platform/prod/eks"

  mock_outputs = {
    oidc_provider_arn = "arn:aws:iam::111111111111:oidc-provider/oidc.eks.ap-southeast-3.amazonaws.com/id/MOCK"
  }
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
}

dependency "documents_bucket" {
  config_path = "../claims-documents-bucket"

  mock_outputs = {
    bucket_arn  = "arn:aws:s3:::acme-claims-documents-prod"
    kms_key_arn = "arn:aws:kms:ap-southeast-3:111111111111:key/00000000-0000-0000-0000-000000000000"
  }
  mock_outputs_allowed_terraform_commands = ["validate", "plan"]
}

# Claims backend: creates short-lived presigned upload URLs so the app uploads straight
# to S3. Upload only; no read, list or delete.
inputs = {
  name              = "claims-api-prod"
  oidc_provider_arn = dependency.eks.outputs.oidc_provider_arn
  namespace         = "claims"
  service_account   = "claims-api"

  policy_statements = [
    {
      sid       = "UploadClaimDocuments"
      effect    = "Allow"
      actions   = ["s3:PutObject"]
      resources = ["${dependency.documents_bucket.outputs.bucket_arn}/claims/*"]
    },
    {
      sid       = "EncryptClaimDocuments"
      effect    = "Allow"
      actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
      resources = [dependency.documents_bucket.outputs.kms_key_arn]
    },
  ]
}
