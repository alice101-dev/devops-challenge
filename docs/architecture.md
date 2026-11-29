# Platform architecture

## Overview

- One AWS account (`acme`, `111111111111`) for both dev and prod, region `ap-southeast-3`.
- Two EKS clusters: `acme-dev` and `acme-prod` (EKS managed node groups). Prod nodes
  scale with cluster-autoscaler.
- Cluster apps are deployed with helmfile from `apps/` (see [deploy](./deploy.md)).
- Application secrets are Kubernetes Secrets created with `kubectl`, not stored in git.

## Terraform

- Infrastructure in `live/` is applied with Terragrunt.
- State is in S3 (`acme-terraform-state-<account-id>`) with locking in DynamoDB
  (`acme-terraform-locks-<account-id>`).

## Monitoring

- SQS queues: alarms for message age and dead-letter messages notify the SNS topic
  `claims-alerts-<env>`.
- GuardDuty findings (severity 4+) go to `#security-alerts` through
  `modules/guardduty-2slack`. If delivery fails, `guardduty-2slack-errors` notifies
  `platform-alerts-prod`.

## Not managed in this repo

Created outside Terraform, so changes to them are not reviewed or recorded here:

- `claims-db` (PostgreSQL 15) for dev and prod, including its backups
- ECR repositories
- the GuardDuty detector
- the Terraform state bucket and lock table
- IAM roles for KEDA (`keda-operator-<env>`) and cluster-autoscaler
- human IAM users
