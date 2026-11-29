# 01 — Taking over the platform

Bahasa Indonesia: [`01-takeover.id.md`](./01-takeover.id.md)

## Risks, in priority order

Effort: S = hours, M = days, L = weeks.

| # | Risk | Why it matters here | Urgency | Effort |
|---|---|---|---|---|
| 1 | **`claims-reports-uploader` key may be compromised.** The sample findings show S3 exfiltration (sev 8, 18k GetObject from an unknown IP) and IAM discovery calls for this user. They never reached Slack (#2). | The reports bucket likely holds claim data. A confirmed leak of personal data starts the UU PDP notification clock (3×24h; to check with legal). | **Today** | S to start |
| 2 | **GuardDuty → Slack drops every non-EC2 finding.** The Lambda crashed on IAM/S3 findings (`instanceDetails` undefined), and ignored Slack errors. Proven with a test. | Security thinks they're covered and aren't. #1 is what that looks like. | **Today** | S, **fixed** |
| 3 | **Prod DB password in git** (`apps/.../claims-worker.yaml`), also visible in `kubectl describe pod`. | Anyone with repo read access has write access to all claims data. | **Today** | S, **fixed** (needs rotation) |
| 4 | **`apply.yml` runs `terragrunt run-all apply` on everything**, from a WIP branch, no plan, no approval, static keys. Anyone with write access can start it. | One click can change prod with nobody reviewing. Product engineers have write access. | **Today** | S, **removed** |
| 5 | **Budi's `AdministratorAccess` user and key still exist** (docs say "rotate and keep using"). | Full-admin key for someone who left, in a shared vault. | **Today** | S |
| 6 | Anyone can change prod: product engineers push to `main` and apply from laptops. No review, no record. | Caused the incident. OJK will ask who changed prod and who approved it. | This week | M (task 04) |
| 7 | IAM users with long-lived keys and `s3:*` as the pattern for bucket access. | Same as #1. Rina asked for one more. | This month | M |
| 8 | Prod worker had `sqs:*` on `*` (dev was already scoped down). | The worker could delete or purge any queue. | This week | S, **fixed** |
| 9 | Things that exist only in AWS: `claims-db` (backups unknown), GuardDuty detector, ECR, state bucket, KEDA/autoscaler roles. | No record or review of changes, and no proof we can restore claims-db. When it's imported: `deletion_protection = true`, final snapshot on. | This month | M–L |
| 10 | EKS 1.29 (past end of support, to confirm on the EKS calendar), public API endpoint open to `0.0.0.0/0`, ingress-nginx chart 4.11.2 (CVE-2025-1974 range and the project is being retired; to confirm). | Internet-facing entry points on unsupported versions. | This month | M |
| 11 | Prod worker: image `latest`, BestEffort (no requests), no probes. | Can't tell what's running or roll back; first pods evicted under pressure. | This month | S |
| 11b | Container images are never scanned for CVEs (`claims-worker:latest` in ECR). | A vulnerable base image processing customer documents would go unnoticed. Trivy in the image build pipeline (or ECR scanning). | This month | S |
| 12 | Single NAT gateway in prod. | One AZ outage takes out all prod egress (SQS, S3, Slack). | Quarter | S, +cost |
| 13 | Dev and prod in one AWS account. | A dev mistake or leaked dev credentials can reach prod. | Quarter | L |
| 14 | Docs were mostly wrong (Karpenter, ArgoCD, SOPS, PagerDuty: none exist). | People made decisions on them. | Done | S, **fixed** |

Smaller: Slack webhook in plain inputs/state, CI doesn't scan `live/` (Terragrunt inputs
and registry modules like EKS/VPC; needs a plan-JSON scan, task 04), root `terragrunt.hcl` naming (Terragrunt warns it will become an error).

## What I fixed now, and why these

I picked the items that are cheap, cut real exposure, and that I can roll back.

| Fix | Commit area |
|---|---|
| GuardDuty Lambda handles every finding type, fails loudly when Slack rejects a post, alarm on Lambda errors → `platform-alerts-prod`, Node 22 runtime, logs permission scoped to its own log group. 9 tests incl. the IAM and S3 samples. | `modules/guardduty-2slack` |
| DB password out of git: chart supports `envFromSecrets`; the worker reads `DATABASE_URL` from Secret `claims-worker-db`. | `charts/service`, `apps/` |
| `apply.yml` deleted. A real pipeline is task 04. | `.github/workflows` |
| Checkov blocks CI (`soft_fail` was on, so 13 findings went unseen). Each accepted finding is an inline `#checkov:skip` with its reason, so exceptions are reviewed in PRs. Lambda logs kept 1 year. | `ci.yml`, `modules/` |
| `prevent_destroy` on SQS queues, S3 buckets and KMS keys. A queue rename used to replace the queue and lose its messages; a deleted KMS key makes every claim document unreadable. Now the plan fails instead. | `modules/sqs-queue`, `modules/s3-bucket` |
| Secret scan in CI (gitleaks). Its built-in rules missed the leaked `DATABASE_URL`, so `.gitleaks.toml` adds a rule for passwords in connection URLs; checked that it catches the leak in the first commit. | `.gitleaks.toml`, `ci.yml` |
| Prod worker IAM scoped to the 4 SQS actions on its own queue (same as dev). | `claims/prod/claims-worker-iam` |
| Docs rewritten to what is actually true. | `docs/` |

Also from tasks 02/03: alarms with real targets, S3 module secure defaults.

**Why a plain Kubernetes Secret for now.** The goal today is to get the password out of
git, and `kubectl create secret` does that without new tooling. It's not the end state:
the Secret is created by hand, isn't versioned, and rotation is manual. The target is
**External Secrets Operator + AWS Secrets Manager**. Secrets Manager rather than Vault:
it's managed, costs ~$0.40/secret/month, and access goes through IRSA. Running Vault
alone is another critical system to operate. The chart won't need to change: ESO
creates the same `claims-worker-db` Secret, `envFromSecrets` keeps working. Planned in
days 46–90.

Not fixed in code: #1 and #5 are actions in AWS, not repo changes.

## Rolling it out safely

In this order. Each step is small and checked before the next.

1. **Today, no deploy needed:** deactivate the `claims-reports-uploader` key
   (`aws iam update-access-key --status Inactive`), check CloudTrail for that key and IP
   `198.51.100.77`, read all GuardDuty findings from the last 90 days in the console,
   tell security and legal what I find. Disable `budi`'s key the same way. Inactive
   keys can be re-enabled if something important breaks.
2. **Rotate the DB password before deploying the chart change.** The old one is in git
   history forever. With the DB owner: new password → create Secret `claims-worker-db`
   in dev and prod → `helmfile diff` (expect only `DATABASE_URL` moving to `envFrom`) →
   apply dev, check, apply prod → revoke the old password. If the Secret is missing,
   new pods don't start (`CreateContainerConfigError`) and the rollout stalls with most
   old pods still running; rollback is `helm rollback` (works until the old password is
   revoked, which is why that's the last step).
3. **GuardDuty Lambda:** apply `platform/prod/alerts-topic`, confirm the emails, then
   import the existing log group
   (`terragrunt import aws_cloudwatch_log_group.lambda /aws/lambda/guardduty-2slack`) and
   apply. Test with `aws guardduty create-sample-findings` and check Slack.
4. **Prod worker IAM:** first check CloudTrail for SQS calls by `claims-worker-prod` that
   are not in the new list. Apply during the day, watch the worker logs and queue depth
   for 15 minutes. Rollback: re-apply the previous commit.
5. `apply.yml`: nothing to roll out. Remove the `AWS_ACCESS_KEY_ID` secrets from GitHub if
   they exist.

## First 90 days

**Days 1–14: stop the bleeding**
- Everything in the rollout above, plus the incident follow-ups.
- Branch protection on `main`, CODEOWNERS for `live/**/prod`, `apps/acme-prod-cluster`.
- Alerts into Slack/PagerDuty, a simple on-call agreement with the claims team.

**Days 15–45: know what we run, deploy without a laptop**
- Inventory resources that aren't in Terraform; import `claims-db`, the GuardDuty
  detector and the state bucket.
- Confirm claims-db backups and do one test restore.
- CI pipeline: plan on PR, apply after approval, GitHub OIDC instead of keys (task 04).
- IAM Identity Center for people; retire IAM users.

**Days 46–90: make it boring**
- EKS upgrades to a supported version, ingress-nginx upgrade or replacement.
- Worker hardening (requests, probes, pinned images, PDB). Secrets from AWS Secrets
  Manager via External Secrets instead of `kubectl`.
- Plan the dev/prod account split and NAT per AZ, with cost numbers.
- Runbooks for the top 5 failure modes.
