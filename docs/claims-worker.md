# Claims worker

Consumes `claims-documents` (prod) / `claims-documents-dev`. Each message is a claim
document that needs OCR.

- Chart: `charts/service`
- Values: `apps/acme-*/values/claims-worker.yaml`
- IAM: `live/.../claims/*/claims-worker-iam`
- Queue: `live/.../claims/*/claims-documents-queue`

Service account must be `claims-worker`. The IRSA role trust policy is bound to that
name. Do not rename it without changing the IAM stack. CI enforces this
(`scripts/check_irsa_service_accounts.py`).

To rename safely: add the new name to the role's trust policy and apply, then change
the values file and deploy, then remove the old name.

KEDA scales on queue depth. `identityOwner: operator` means KEDA's operator role is
what talks to SQS for the scaler (not the worker's role).

Alarms (per queue, defined in `modules/sqs-queue`):

- `<queue>-oldest-message-age`: messages are not being consumed.
- `<queue>-dlq-not-empty`: documents failed processing.

Both notify the SNS topic from `live/.../claims/<env>/alerts-topic` (`claims-alerts-<env>`).
Email subscribers must confirm the AWS email before they get anything.

## Image tags

Dev is pinned. Prod uses `latest` so the claims team can ship without asking me to
bump a tag. They push to ECR and restart the deployment.

## Database credentials

`DATABASE_URL` is read from the Kubernetes Secret `claims-worker-db` in namespace
`claims`, never from the values files. Keep the password in 1Password, not in git.
To create or rotate it:

```bash
kubectl -n claims create secret generic claims-worker-db \
  --from-literal=DATABASE_URL='postgres://claims:<password>@claims-db.<env>.acme.internal:5432/claims' \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl -n claims rollout restart deploy/claims-worker
```

The Secret must exist before the worker is deployed: pods do not start without it.
