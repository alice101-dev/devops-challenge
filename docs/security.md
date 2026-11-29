# Security

GuardDuty is on. Findings go to `#security-alerts` through the Lambda in
`modules/guardduty-2slack`.

I tested it with an EC2 SSH brute-force finding and a message showed up. Severity
filter is 4 (MEDIUM and above).

The Slack webhook is in the terragrunt inputs. I know that is not ideal. Moving it
to SSM was on my list.

S3: every bucket uses `modules/s3-bucket`: public access blocked, ACLs off, HTTPS only,
encrypted (SSE-S3, or a dedicated KMS key for personal data). Services get bucket access
through IRSA roles and apps through presigned URLs. Don't create IAM users with access
keys for this. The one exception is `claims-reports-uploader` on the reports bucket.
