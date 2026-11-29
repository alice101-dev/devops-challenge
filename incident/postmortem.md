# Postmortem: claim documents not processed (13–14 Oct 2026)

Blameless. Times in WIB (UTC+7).
Bahasa Indonesia: [`postmortem.id.md`](./postmortem.id.md)

## Summary

From Tuesday ~17:40 until the fix on Wednesday night, no claim documents were processed.
A small rename of the claims-worker's Kubernetes service account broke its AWS
permissions, so every worker crashed on start. An alarm went off 30 minutes later, but it
wasn't connected to anyone. We found out from customers about 8 hours later.

It was not the database. The slow queries on Tuesday afternoon came from the monthly
report and stopped at 15:29, two hours before the outage started.

## Impact

- ~8.5+ hours with no document processing (17:40 → fix on Wed night).
- 48,213 documents waiting in the queue at 02:10.
- 40+ customer support tickets: claims stuck at "documents uploaded".
- **No documents lost.** The worker never got far enough to read a message, so nothing
  went to the dead-letter queue. Messages are kept 4 days, so we had until ~Sat 17 Oct.
- Not yet known: how many customers / claims that is, and whether any claim missed an SLA.

## Timeline

| When | What |
|---|---|
| Mon 12 Oct 11:04 | Worker `maxReplicas` raised to 30 for month-end volume. |
| Tue 13 Oct 14:21–15:29 | Monthly report job causes slow dashboard queries. Ends on its own. Unrelated. |
| 17:38 | Commit `8f3c2a1` renames the service account `claims-worker` → `claims-worker-sa`. |
| ~17:40 | `helmfile apply` to prod from a laptop. New pods start and crash: `AccessDenied ... sts:AssumeRoleWithWebIdentity`. Processing stops. |
| ~17:50 | First apply times out (Helm was waiting for pods that never became ready). |
| 17:55 | Second apply says "nothing to change" and is read as success. |
| 18:12 | Alarm `claims-documents-oldest-message-age` goes to ALARM. **No actions configured, nobody notified.** |
| evening | KEDA keeps scaling up to 30 pods because the queue keeps growing. All of them crash. |
| Wed 14 Oct 01:38 | Customer support reports 40+ tickets in #claims-eng. |
| 02:10 | Rina pages platform. |
| Wed night | Service account reverted, workers start, backlog drained gradually (see `recovery.md`). |

## Root cause

The worker gets AWS access through IRSA: its IAM role (`claims-worker-prod`) only lets
pods running as the `claims:claims-worker` service account use it. The rename changed the
service account in the Helm values but not the IAM role. Pods could no longer get AWS
credentials, couldn't read SQS, and exited.

Things that made it worse:

- The rename was a prod-only change. Dev still uses the old name, so dev couldn't catch it.
- A timed-out deploy looked like a successful one.
- KEDA scales on queue depth through its own role, so it kept adding pods that crashed
  instead of making the problem visible.

## Why we found out from customers

The right alarm existed and fired at 18:12, but it had no notification target
(`AlarmActions: []`). The old docs said alarms page through PagerDuty. They didn't.
Nothing else watched the worker. So the first signal anyone saw was customers.

## Follow-ups

I own all of these. In priority order:

| # | Action | Status |
|---|---|---|
| 1 | Revert the service account name | Done, this PR |
| 2 | Queue alarms notify a real SNS topic (claims on-call + platform). A queue can't be created without alarm targets anymore. Added an alarm for messages in the DLQ. | Done, this PR. Needs apply and the email subscriptions confirmed. |
| 3 | CI check: a service account must match its IAM role's trust policy. It fails on the commit that caused this. | Done, this PR |
| 4 | Get the alerts into Slack (#claims-alerts) or PagerDuty, not only email | This week |
| 5 | Protect `main`: PR + review required for `apps/*prod*` and `live/**/prod`, and prod deploys from CI instead of laptops (task 04) | Next 2 weeks |
| 6 | Worker hardening: CPU/memory requests (prod pods are BestEffort), a readiness check, pinned image tag instead of `latest` | Next 2 weeks |
| 7 | If the team wants the `<app>-sa` naming: let the IAM role trust both names first, then rename, then remove the old one | When asked |
| 8 | Alert on crash-looping pods (needs cluster metrics we don't have yet) | Later |
