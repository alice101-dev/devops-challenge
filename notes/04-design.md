# 04 — Getting the platform off one laptop

Bahasa Indonesia: [`04-design.id.md`](./04-design.id.md)

**Goal:** every prod change goes PR → review → pipeline, so (1) no laptop is needed and
(2) for any change we can show OJK who made it, who approved it, and when.
**Constraints:** one platform engineer, product engineers keep shipping, small budget.
So: GitHub Actions + what AWS gives us for free. No new platform to run.

## 1. From pull request to production

Same shape for `live/` (Terragrunt) and `apps/` (helmfile):

```
PR opened ──► CI checks ──► plan / diff ──► review ──► merge ──► dev applies ──► prod: approve ──► prod applies
             (today's CI)   posted on PR    CODEOWNERS            automatically    GitHub Environment
```

- **On the PR:** the checks we have now (tests, lint, checkov hard-fail, gitleaks,
  SA↔IRSA check), plus:
  - `live/`: `terragrunt plan` for the changed stacks, posted as a PR comment. The plan
    JSON is scanned by checkov, which also covers `live/` and registry modules like EKS.
    One scanner, not checkov plus Trivy.
    The prod plan also **fails on any delete or replace of a stateful resource** (EKS,
    VPC, SQS, S3, KMS, RDS) unless the PR carries an `allow-destroy` label. That covers
    registry modules, where we can't add `prevent_destroy`.
  - `apps/`: `helmfile diff` against the cluster, posted as a PR comment.
- **Review:** branch protection on `main` (PR required, 1 approval, checks green, no
  force push, stale approvals dismissed). CODEOWNERS makes platform the required
  reviewer for `live/`, `modules/`, `apps/`, `charts/`, `.github/`.
- **After merge:** dev applies automatically. Prod waits in a GitHub Environment `prod`
  with required reviewers, then re-plans and applies **the merged commit**. One
  concurrency group per stack, so two applies never race. Terraform locking stays as is.
- **A failed or timed-out apply fails the job.** That lesson comes from the incident:
  nobody reads "nothing to change" as success anymore.
- **Drift:** a nightly `terragrunt plan` and `helmfile diff` on `main`. Anything not
  empty posts to `platform-alerts`. This catches laptop applies and console changes.

## 2. AWS access

**Automation: GitHub OIDC, no stored keys.**

| Role | Who can assume it (OIDC `sub`) | Can do |
|---|---|---|
| `gha-plan` | pull requests in this repo | read-only + state bucket read + lock table |
| `gha-apply-dev` | `environment:dev` | apply to dev |
| `gha-apply-prod` | `environment:prod` (after approval) | apply to prod |

Session names carry the GitHub run ID, so every CloudTrail event points back to a run,
a commit and a PR. The OIDC provider and these roles are the one stack I bootstrap from
my laptop, once, through a reviewed PR.

**Humans: IAM Identity Center (free), no IAM users.**
- Everyone: read-only. Product engineers: write in dev.
- Prod write: platform only, as a **break-glass** role. MFA, 1-hour sessions, used for
  incidents, every use posted in #platform and followed by a PR that brings the repo in
  line. A second person (CTO) holds sealed break-glass access, so one engineer on
  holiday doesn't lock the company out.
- `budi` and the other IAM users get removed. The EKS clusters were created with
  `enable_cluster_creator_admin_permissions`, so cluster admin access moves to explicit
  EKS access entries for these roles.

**Answering OJK:** who changed it = PR author and commit. Who approved = PR review plus
the prod Environment approval. When = deployment record and CloudTrail (account trail
to S3, retention set to what compliance tells us). GitHub keeps its audit log for a
limited time; if that's shorter than what OJK needs (to check), export it to S3.

## 3. What I'm deliberately not doing yet

- **ArgoCD / Flux.** Another critical system to run and upgrade alone. helmfile in CI
  gives the same review and audit trail. Worth it with many services or regular drift.
- **Atlantis, Spacelift, Terraform Cloud.** Money or another server. Actions is enough.
- **Auto-apply to prod on merge.** Prod needs a human click, and that click is evidence.
- **Multi-account (AWS Organizations).** Right direction, weeks of work. Easier and
  safer once every change goes through the pipeline. Next quarter.
- **Policy-as-code (OPA), Vault, a second IaC scanner.** Not before the basics run.

## 4. Rollout without blocking the business

Each step works on its own and can stop there.

| Week | Step | Risk |
|---|---|---|
| 1 | Branch protection, CODEOWNERS, Dependabot for Actions. Tell product engineers: PRs keep flowing, I review within one working day, prod incidents get reviewed right away. | Merges wait for a review |
| 2 | OIDC + `gha-plan`. Plans and diffs show up on PRs. Nothing applies from CI yet. | None (read-only) |
| 3 | Dev applies from CI on merge. Laptops still allowed for prod. | Dev only |
| 4 | Prod `live/` through the `prod` Environment. My prod access becomes break-glass. | First prod applies, small changes only |
| 5–6 | Same for `apps/`. Nightly drift check. | As above |
| 7+ | Identity Center for everyone, IAM users removed, CloudTrail retention confirmed. | Access changes, done per team |

**If CI is down during an incident:** break-glass from a laptop, logged, followed by a
PR. The process never blocks a fix, it just records it.

## First step in this PR

- **Branch protection on `main`, as code:** `.github/branch-protection/main.json`, applied
  with `gh api -X PUT repos/<owner>/devops-challenge/branches/main/protection --input
  .github/branch-protection/main.json`. PR required, 1 approval from a code owner, approval
  again after any new push, all four CI jobs green and up to date, conversations
  resolved, no force push or deletion, admins included. Applied on this fork; changing it
  means a PR to that file, then re-running the command.
- `.github/CODEOWNERS`: platform owns infra, deploy config and CI. In the real org this
  is a team (`acme-insure/platform`), here it's my account.
- `.github/dependabot.yml`: weekly PRs for GitHub Actions versions, so a runtime
  deprecation (like the Node 20 one we just hit) shows up as a PR, not a warning.
- Already in place: `apply.yml` removed, checkov and gitleaks block CI.
