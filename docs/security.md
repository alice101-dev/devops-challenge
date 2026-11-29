# Security

GuardDuty is on (the detector is not managed in this repo). Findings with severity 4+
(MEDIUM and above) go to `#security-alerts` through the Lambda in
`modules/guardduty-2slack`. It handles any finding type (EC2, IAM, S3, EKS, ...); the
tests run it against the sample findings in `modules/guardduty-2slack/events/`.

If a finding can't be delivered (Lambda error, Slack rejecting the post), the alarm
`guardduty-2slack-errors` notifies `platform-alerts-prod`. Slack is a copy: the
GuardDuty console is the source of truth.

The Slack webhook URL is a plain Terragrunt input, so it is in the repo and in Terraform
state.

S3: every bucket uses `modules/s3-bucket`: public access blocked, ACLs off, HTTPS only,
encrypted (SSE-S3, or a dedicated KMS key for personal data). Services get bucket access
through IRSA roles and apps through presigned URLs. Don't create IAM users with access
keys for this. The one exception is `claims-reports-uploader` on the reports bucket.
