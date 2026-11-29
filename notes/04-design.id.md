# 04 — Melepas platform dari satu laptop

English version: [`04-design.md`](./04-design.md)

**Tujuan:** setiap perubahan prod lewat PR → review → pipeline, sehingga (1) tidak butuh
laptop dan (2) untuk setiap perubahan kita bisa menunjukkan ke OJK siapa yang membuat,
siapa yang menyetujui, dan kapan.
**Batasan:** satu platform engineer, product engineer terus mengirim perubahan, budget kecil.
Jadi: GitHub Actions + yang disediakan AWS secara gratis. Tidak ada platform baru yang
harus dijalankan.

## 1. Dari pull request ke production

Bentuknya sama untuk `live/` (Terragrunt) dan `apps/` (helmfile):

```
PR dibuka ──► CI checks ──► plan / diff ──► review ──► merge ──► dev apply ──► prod: approve ──► prod apply
              (CI saat ini)  di-post ke PR   CODEOWNERS            otomatis      GitHub Environment
```

- **Di PR:** check yang sudah ada sekarang (test, lint, checkov hard-fail, gitleaks, check
  SA↔IRSA), ditambah:
  - `live/`: `terragrunt plan` untuk stack yang berubah, di-post sebagai komentar PR. Plan
    JSON di-scan oleh checkov, yang juga mencakup `live/` dan modul registry seperti EKS.
    Satu scanner, bukan checkov ditambah Trivy.
    Plan prod juga **gagal kalau ada delete atau replace pada resource stateful** (EKS,
    VPC, SQS, S3, KMS, RDS), kecuali PR diberi label `allow-destroy`. Ini menutup modul
    registry, yang tidak bisa diberi `prevent_destroy`.
  - `apps/`: `helmfile diff` terhadap cluster, di-post sebagai komentar PR.
- **Review:** branch protection di `main` (wajib PR, 1 approval, check hijau, tanpa force
  push, approval lama gugur kalau ada commit baru). CODEOWNERS menjadikan platform reviewer
  wajib untuk `live/`, `modules/`, `apps/`, `charts/`, `.github/`.
- **Setelah merge:** dev apply otomatis. Prod menunggu di GitHub Environment `prod` dengan
  required reviewer, lalu plan ulang dan apply **commit yang sudah di-merge**. Satu
  concurrency group per stack, jadi dua apply tidak pernah bertabrakan. Locking Terraform
  tetap seperti sekarang.
- **Apply yang gagal atau timeout membuat job gagal.** Pelajaran dari incident: tidak ada
  lagi yang menganggap "nothing to change" sebagai tanda berhasil.
- **Drift:** `terragrunt plan` dan `helmfile diff` setiap malam di `main`. Kalau hasilnya
  tidak kosong, dikirim ke `platform-alerts`. Ini menangkap apply dari laptop dan perubahan
  lewat console.

## 2. Akses AWS

**Otomasi: GitHub OIDC, tanpa key yang disimpan.**

| Role | Siapa yang bisa assume (OIDC `sub`) | Bisa apa |
|---|---|---|
| `gha-plan` | pull request di repo ini | read-only + baca state bucket + lock table |
| `gha-apply-dev` | `environment:dev` | apply ke dev |
| `gha-apply-prod` | `environment:prod` (setelah approval) | apply ke prod |

Nama session memuat ID run GitHub, jadi setiap event CloudTrail bisa ditelusuri ke run,
commit, dan PR. OIDC provider dan role-role ini adalah satu stack yang saya bootstrap dari
laptop, sekali saja, lewat PR yang sudah di-review.

**Manusia: IAM Identity Center (gratis), tanpa IAM user.**
- Semua orang: read-only. Product engineer: bisa menulis di dev.
- Menulis ke prod: hanya platform, lewat role **break-glass**. MFA, session 1 jam, dipakai
  untuk incident, setiap pemakaian di-post di #platform dan diikuti PR untuk menyamakan
  repo. Orang kedua (CTO) memegang akses break-glass yang disegel, supaya satu engineer
  yang cuti tidak membuat perusahaan terkunci.
- `budi` dan IAM user lain dihapus. Cluster EKS dibuat dengan
  `enable_cluster_creator_admin_permissions`, jadi akses admin cluster dipindah ke EKS
  access entry yang eksplisit untuk role-role ini.

**Menjawab OJK:** siapa yang mengubah = author PR dan commit. Siapa yang menyetujui =
review PR ditambah approval Environment prod. Kapan = catatan deployment dan CloudTrail
(trail akun ke S3, retensi sesuai arahan compliance). GitHub menyimpan audit log untuk
waktu terbatas; kalau lebih pendek dari kebutuhan OJK (perlu dicek), diekspor ke S3.

## 3. Yang sengaja belum dikerjakan

- **ArgoCD / Flux.** Satu sistem kritis lagi yang harus dijalankan dan di-upgrade sendirian.
  helmfile di CI memberi review dan jejak audit yang sama. Layak kalau servisnya banyak atau
  drift sering terjadi.
- **Atlantis, Spacelift, Terraform Cloud.** Butuh biaya atau server tambahan. Actions cukup.
- **Auto-apply ke prod saat merge.** Prod butuh klik dari manusia, dan klik itu adalah bukti.
- **Multi-account (AWS Organizations).** Arahnya benar, tapi pekerjaan berminggu-minggu.
  Lebih mudah dan aman setelah semua perubahan lewat pipeline. Kuartal depan.
- **Policy-as-code (OPA), Vault, scanner IaC kedua.** Tidak sebelum dasarnya berjalan.

## 4. Rollout tanpa menghambat bisnis

Setiap langkah berdiri sendiri dan bisa berhenti di situ.

| Minggu | Langkah | Risiko |
|---|---|---|
| 1 | Branch protection, CODEOWNERS, Dependabot untuk Actions. Sampaikan ke product engineer: PR tetap jalan, saya review dalam satu hari kerja, PR untuk incident prod di-review langsung. | Merge menunggu review |
| 2 | OIDC + `gha-plan`. Plan dan diff muncul di PR. Belum ada apply dari CI. | Tidak ada (read-only) |
| 3 | Dev apply dari CI saat merge. Laptop masih boleh untuk prod. | Hanya dev |
| 4 | Prod `live/` lewat Environment `prod`. Akses prod saya jadi break-glass. | Apply prod pertama, hanya perubahan kecil |
| 5–6 | Sama untuk `apps/`. Drift check setiap malam. | Sama seperti di atas |
| 7+ | Identity Center untuk semua orang, IAM user dihapus, retensi CloudTrail dikonfirmasi. | Perubahan akses, dilakukan per tim |

**Kalau CI mati saat incident:** break-glass dari laptop, dicatat, lalu diikuti PR. Proses
ini tidak pernah menghalangi perbaikan, hanya mencatatnya.

## Langkah pertama di PR ini

- **Branch protection di `main`, sebagai kode:** `.github/branch-protection/main.json`,
  diterapkan dengan `gh api -X PUT repos/<owner>/devops-challenge/branches/main/protection
  --input .github/branch-protection/main.json`. Wajib PR, 1 approval dari code owner,
  approval ulang setelah ada push baru, keempat job CI hijau dan up to date, semua diskusi
  diselesaikan, tanpa force push atau penghapusan, berlaku juga untuk admin. Sudah
  diterapkan di fork ini; mengubahnya berarti PR ke file itu, lalu jalankan ulang perintahnya.
- `.github/CODEOWNERS`: platform memegang infra, konfigurasi deploy, dan CI. Di organisasi
  sebenarnya ini sebuah tim (`acme-insure/platform`), di sini akun saya.
- `.github/dependabot.yml`: PR mingguan untuk versi GitHub Actions, supaya deprecation
  runtime (seperti Node 20 yang baru saja kita alami) muncul sebagai PR, bukan peringatan.
- Sudah ada: `apply.yml` dihapus, checkov dan gitleaks memblokir CI.
