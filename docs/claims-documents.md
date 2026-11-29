# Claim documents bucket

Customer uploads for claims: KTP photos, hospital receipts, medical documents. This is
personal and health data, so access is narrow and nobody gets long-lived keys.

| | dev | prod |
|---|---|---|
| Bucket | `acme-claims-documents-dev` | `acme-claims-documents-prod` |
| Stack | `live/.../claims/dev/claims-documents-bucket` | `live/.../claims/prod/claims-documents-bucket` |
| Current files | deleted after 30 days | kept (retention set by legal/compliance) |
| Old versions | deleted after 7 days | deleted after 30 days |

Both: private (public access blocked, ACLs off), HTTPS only, versioned, encrypted with
the bucket's own KMS key (`alias/s3/<bucket>`).

## Who can do what

| Who | How | Access |
|---|---|---|
| Claims backend | IRSA role `claims-api-<env>` (SA `claims:claims-api`) | `PutObject` on `claims/*` only |
| Mobile app | presigned URL from the backend | upload one file, for a few minutes |
| claims-worker (OCR) | IRSA role `claims-worker-<env>` | `GetObject` on `claims/*` |

No IAM users or access keys for this bucket.

Object keys: `claims/<claim-id>/<document-id>`.

## Upload flow

1. App asks the backend for an upload URL.
2. Backend creates a presigned URL (5–15 min, fixed key, content type and max size).
3. App uploads the file straight to S3.
4. claims-worker picks the document up from the `claims-documents` queue and runs OCR.

## Rollout order

dev: `claims-documents-bucket` → `claims-api-iam` → `claims-worker-iam`.
prod: the same, plus adding the read statement to `prod/claims-worker-iam`.
