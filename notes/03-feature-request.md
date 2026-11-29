# 03 — Claim documents storage

Bahasa Indonesia: [`03-feature-request.id.md`](./03-feature-request.id.md)

## What I built

- **`modules/s3-bucket` hardened** (it had no public access block, no encryption config,
  and `force_destroy = true` by default):
  public access blocked, ACLs off, HTTPS-only policy, SSE-S3 by default or a dedicated
  KMS key (`kms_encryption`), `force_destroy` off by default, lifecycle rules that can
  expire old versions and abort stuck uploads. Tests in `modules/s3-bucket/tests`.
- **Bucket stacks**: `claims/{dev,prod}/claims-documents-bucket`. Versioned, own KMS key.
  Dev deletes files after 30 days. Prod keeps them until we have a retention period.
- **Backend role** `claims/{dev,prod}/claims-api-iam`: IRSA, upload only (`PutObject` on
  `claims/*`). The backend hands the app presigned URLs.
- **claims-worker read access** in dev (`GetObject` + `kms:Decrypt`).
- Docs: `docs/claims-documents.md`.

## What I did differently from the request

**No IAM user with access keys.** This bucket will hold KTP and medical records, the most
sensitive data we have. Static keys don't expire and end up on laptops, in `.env` files and
CI logs. The reports uploader user is exactly that pattern, and GuardDuty findings for it
(S3 exfiltration, severity 8) look like they never reached Slack (task 01). Instead:

- backend: pod role through IRSA, no keys at all;
- app: presigned URLs, so files go straight to S3 and the app holds no AWS credentials;
- laptop scripts: dev only, through a role assumed with the engineer's own login. Not
  built yet, I need names (see questions). No laptop access to prod customer documents.

## Decisions and assumptions

- Backend runs on EKS in namespace `claims` as service account `claims-api`. Not in this
  repo, so this is a guess; easy to change in `claims-api-iam`.
- Object keys look like `claims/<claim-id>/<document-id>`. Access is scoped to `claims/*`.
- Dedicated KMS key instead of SSE-S3: about $1/month per key. It gives a separate
  permission for decrypting and a CloudTrail record for every decrypt.
- Prod worker read access is not added yet. Adding it now would make
  `prod/claims-worker-iam` (the stack we needed during the incident) depend on a bucket
  that doesn't exist yet. It goes in with the prod rollout.
- Not done (on purpose, for now): S3 access logging / CloudTrail data events,
  cross-region replication (Jakarta is our only region and the data may have to stay in
  Indonesia; not checked), malware scanning of uploads (GuardDuty Malware Protection for
  S3). Worth doing before prod has real volume.

## Rollout

1. dev: apply `claims-documents-bucket`, then `claims-api-iam`, then `claims-worker-iam`.
2. `prod/reports-bucket` picks up the hardened module on its next apply: new public access
   block, ACLs off, encryption config, HTTPS-only policy. Before that apply I'd check
   CloudTrail for uploads using ACLs or plain HTTP, and read the plan line by line.
   It's a separate change from this feature.
3. prod: after the questions below are answered and the flow worked in dev.

## Reply to Rina

> Hi Rina! Dev storage for claim documents is ready to go (code is in review, I can apply
> it as soon as you confirm the first question below).
>
> **What you get in dev**
> - bucket `acme-claims-documents-dev`: private, encrypted, files deleted after 30 days
>   (dev should only ever have test files, please no real KTPs 🙏)
> - your backend can upload with its own pod role and give the app a presigned URL, so the
>   app uploads straight to S3. No keys in the app or the backend.
> - claims-worker can read the files for OCR
>
> **One thing I'm doing differently:** no IAM user with access keys. These are KTPs and
> medical records, and long-lived keys are the easiest way to leak them. I'm also looking
> into some odd activity on the reports uploader user right now, which is the same setup.
> For laptop scripts I'll give you a role in dev that you use with your own login. No
> laptop access to prod documents.
>
> **What I need from you**
> 1. Where does the backend run? I assumed EKS, namespace `claims`, service account
>    `claims-api`. If that's wrong, tell me what it is.
> 2. Are you ok with file keys like `claims/<claim-id>/<document-id>`?
> 3. Who needs laptop access in dev, and what do the scripts do?
> 4. Max file size and allowed file types, so the upload URLs can enforce them.
> 5. Does the backend need to read the files back, e.g. to show them to the customer?
>
> **And from product / legal, before prod:**
> "As long as needed for the claim" needs a number, e.g. "X years after the claim is
> closed", and who can delete a customer's documents when they ask. Until we have that,
> prod keeps everything.
>
> Plan: dev this week. Prod once we have the retention answer and you've tested the
> flow in dev.
