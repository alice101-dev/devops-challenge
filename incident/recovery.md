# Restoring claims-worker (14 Oct 2026, night of the incident)

What I'd run, in order. Laptop + VPN is the only deploy path today, so this is a helmfile
apply from my machine. Times are WIB.
Bahasa Indonesia: [`recovery.id.md`](./recovery.id.md)

## 0. Before touching anything (2 min)

- Reply to Rina: it's not the database, I know the cause, fix in ~30 min, no documents lost.
- Ask in #claims-eng that nobody runs `helmfile apply` on prod until I say so.

## 1. Confirm the cause (5 min)

```bash
kubectl config use-context arn:aws:eks:ap-southeast-3:111111111111:cluster/acme-prod

# Pods run as claims-worker-sa
kubectl -n claims get deploy claims-worker -o jsonpath='{.spec.template.spec.serviceAccountName}'

# The role only trusts system:serviceaccount:claims:claims-worker.
# Also confirms AWS matches the repo (things here were sometimes changed by hand).
aws iam get-role --role-name claims-worker-prod \
  --query 'Role.AssumeRolePolicyDocument.Statement[].Condition'

# Release history, so I know which revision I'm on
helm -n claims history claims-worker
```

If the trust policy in AWS is not what the repo says, stop and go to "Plan B" below.

## 2. Limit the blast radius before the fix (2 min)

KEDA has scaled to 30 replicas because 48k messages are waiting. If all 30 start working
at once that's ~240 DB connections (pool size 8 each) and 120 parallel OCR jobs. I don't
know the DB's `max_connections`, so start small:

```bash
kubectl -n claims annotate scaledobject claims-worker \
  autoscaling.keda.sh/paused-replicas="5" --overwrite
```

## 3. Apply the fix (5–10 min)

The fix is the one-line revert in `apps/acme-prod-cluster/values/claims-worker.yaml`
(service account back to `claims-worker`). No IAM change needed.

```bash
git checkout main && git pull        # fix merged; deploy what's in git
cd apps/acme-prod-cluster
helmfile --selector name=claims-worker diff
# expect: ServiceAccount claims-worker-sa removed, claims-worker added,
#         Deployment serviceAccountName changed. Nothing else.
helmfile --selector name=claims-worker apply
```

If `apply` times out, **don't** treat it as done (that's how this started). Check
`helm -n claims history claims-worker` and `kubectl -n claims rollout status deploy/claims-worker`.

## 4. Check it worked (15 min)

```bash
kubectl -n claims rollout status deploy/claims-worker
kubectl -n claims get pods                                   # Running, restarts not climbing
kubectl -n claims logs deploy/claims-worker --since=5m | grep -iE 'WebIdentityErr|AccessDenied'   # nothing

Q=https://sqs.ap-southeast-3.amazonaws.com/111111111111
aws sqs get-queue-attributes --queue-url $Q/claims-documents \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
# NotVisible > 0 (being worked on), Messages going down between runs

aws sqs get-queue-attributes --queue-url $Q/claims-documents-dlq \
  --attribute-names ApproximateNumberOfMessages
# should stay 0. If it climbs, documents are failing for another reason -> pause (Rollback)
```

Also: watch DB connections and slow queries, and ask Rina/support to check that one of
the stuck claims moved past "documents uploaded".

## 5. Ramp up (until the backlog is gone)

If DB and DLQ look fine after ~15 min, raise the cap step by step, then hand control
back to KEDA:

```bash
kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas="10" --overwrite
kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas="20" --overwrite
kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas-
```

Done when `ApproximateNumberOfMessages` is near 0 and the
`claims-documents-oldest-message-age` alarm is back to OK.

## Rollback

Rolling back to the previous Helm revision just brings the broken service account back,
so it's not a useful rollback. What I'd do instead:

- **Worker runs but hurts the DB or fills the DLQ:** pause processing.
  `kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas="0" --overwrite`
  Messages wait safely in SQS (4-day retention, oldest ones expire ~Sat 17 Oct 17:38 WIB).
- **Plan B, still AccessDenied after the revert:** AWS doesn't match the repo. Put
  `claims-worker` back into the trust policy by hand with `aws iam update-assume-role-policy`,
  write down exactly what I changed, and bring the repo in line the next morning.
