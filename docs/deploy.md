# How we deploy

Infrastructure (`live/`, Terragrunt) and cluster apps (`apps/`, helmfile) are applied by
the platform engineer from a laptop. There is no CI apply.

1. Open a pull request. CI runs a secret scan (gitleaks, `.gitleaks.toml`), module
   tests, lint, Helm render/validation and the service account / IRSA check.
2. After review and merge, apply from an up-to-date `main`:
   - `terragrunt plan`, read it, `terragrunt apply`
   - `helmfile diff`, read it, `helmfile apply`
3. A `helmfile apply` that timed out has **not** succeeded, even if the next run says
   "nothing to change". Check `helm -n <ns> history <release>` and
   `kubectl -n <ns> rollout status deploy/<name>`.

Queues, buckets and KMS keys have `prevent_destroy`: a plan that would delete or
replace one fails. To really delete one, remove that `lifecycle` block in a reviewed PR
first.

Product engineers: don't apply to prod yourselves. Ask in #platform.

## Access

- CI has no AWS credentials.
- Don't use or recreate the `budi` admin IAM user, and don't create IAM users with
  access keys for people or services. Services use IRSA roles.
