# 01 — Mengambil alih platform

English version: [`01-takeover.md`](./01-takeover.md)

## Risiko, urut berdasarkan prioritas

Effort: S = beberapa jam, M = beberapa hari, L = beberapa minggu.

| # | Risiko | Kenapa penting di sini | Urgensi | Effort |
|---|---|---|---|---|
| 1 | **Key `claims-reports-uploader` mungkin sudah bocor.** Contoh finding menunjukkan S3 exfiltration (sev 8, 18 ribu GetObject dari IP tidak dikenal) dan panggilan IAM discovery oleh user ini. Finding itu tidak pernah sampai ke Slack (#2). | Bucket reports kemungkinan berisi data klaim. Kebocoran data pribadi yang terkonfirmasi memulai hitungan notifikasi UU PDP (3×24 jam; perlu dicek dengan legal). | **Hari ini** | S untuk mulai |
| 2 | **GuardDuty → Slack membuang semua finding non-EC2.** Lambda crash pada finding IAM/S3 (`instanceDetails` undefined), dan mengabaikan error dari Slack. Sudah dibuktikan dengan test. | Tim security merasa terlindungi padahal tidak. #1 adalah contohnya. | **Hari ini** | S, **sudah diperbaiki** |
| 3 | **Password DB prod ada di git** (`apps/.../claims-worker.yaml`), juga terlihat di `kubectl describe pod`. | Siapa pun yang bisa membaca repo punya akses tulis ke semua data klaim. | **Hari ini** | S, **sudah diperbaiki** (perlu rotasi) |
| 4 | **`apply.yml` menjalankan `terragrunt run-all apply` untuk semuanya**, dari branch WIP, tanpa plan, tanpa approval, dengan key statis. Siapa pun dengan akses write bisa menjalankannya. | Satu klik bisa mengubah prod tanpa ada yang mereview. Product engineer punya akses write. | **Hari ini** | S, **sudah dihapus** |
| 5 | **User `AdministratorAccess` milik Budi beserta key-nya masih ada** (dokumentasi bilang "rotate dan tetap dipakai"). | Key full-admin milik orang yang sudah keluar, di vault bersama. | **Hari ini** | S |
| 6 | Siapa pun bisa mengubah prod: product engineer push ke `main` dan apply dari laptop. Tanpa review, tanpa catatan. | Penyebab incident. OJK akan bertanya siapa yang mengubah prod dan siapa yang menyetujui. | Minggu ini | M (task 04) |
| 7 | IAM user dengan key jangka panjang dan `s3:*` sebagai pola akses bucket. | Sama dengan #1. Rina minta satu lagi. | Bulan ini | M |
| 8 | Worker prod punya `sqs:*` pada `*` (dev sudah dipersempit). | Worker bisa menghapus atau mengosongkan queue mana pun. | Minggu ini | S, **sudah diperbaiki** |
| 9 | Hal yang hanya ada di AWS: `claims-db` (backup tidak diketahui), detector GuardDuty, ECR, state bucket, role KEDA/autoscaler. | Tidak ada catatan atau review perubahan, dan tidak ada bukti claims-db bisa di-restore. Saat di-import: `deletion_protection = true`, final snapshot aktif. | Bulan ini | M–L |
| 10 | EKS 1.29 (sudah lewat masa support, perlu dikonfirmasi di kalender EKS), endpoint API publik terbuka untuk `0.0.0.0/0`, chart ingress-nginx 4.11.2 (masuk rentang CVE-2025-1974 dan proyeknya akan dihentikan; perlu dikonfirmasi). | Pintu masuk dari internet memakai versi yang tidak di-support. | Bulan ini | M |
| 11 | Worker prod: image `latest`, BestEffort (tanpa requests), tanpa probe. | Tidak bisa tahu apa yang sedang berjalan atau rollback; pod pertama yang di-evict saat node tertekan. | Bulan ini | S |
| 11b | Image container tidak pernah di-scan untuk CVE (`claims-worker:latest` di ECR). | Base image yang rentan dan memproses dokumen customer tidak akan ketahuan. Trivy di pipeline build image (atau ECR scanning). | Bulan ini | S |
| 12 | Hanya satu NAT gateway di prod. | Satu AZ mati, seluruh egress prod mati (SQS, S3, Slack). | Kuartal ini | S, +biaya |
| 13 | Dev dan prod di satu akun AWS. | Kesalahan di dev atau kredensial dev yang bocor bisa mencapai prod. | Kuartal ini | L |
| 14 | Dokumentasi sebagian besar salah (Karpenter, ArgoCD, SOPS, PagerDuty: tidak ada satu pun). | Orang mengambil keputusan berdasarkan dokumen itu. | Selesai | S, **sudah diperbaiki** |

Yang lebih kecil: webhook Slack ada di input biasa/state, CI tidak men-scan `live/` (input
Terragrunt dan modul registry seperti EKS/VPC; butuh scan plan JSON, task 04), penamaan root `terragrunt.hcl` (Terragrunt memperingatkan ini akan
menjadi error).

## Yang saya perbaiki sekarang, dan kenapa ini

Saya pilih item yang murah, benar-benar mengurangi risiko, dan bisa di-rollback.

| Perbaikan | Area |
|---|---|
| Lambda GuardDuty menangani semua tipe finding, gagal dengan jelas kalau Slack menolak, alarm untuk error Lambda → `platform-alerts-prod`, runtime Node 22, izin log dibatasi ke log group-nya sendiri. 9 test, termasuk contoh IAM dan S3. | `modules/guardduty-2slack` |
| Password DB keluar dari git: chart mendukung `envFromSecrets`; worker membaca `DATABASE_URL` dari Secret `claims-worker-db`. | `charts/service`, `apps/` |
| `apply.yml` dihapus. Pipeline yang benar ada di task 04. | `.github/workflows` |
| Checkov memblokir CI (`soft_fail` sebelumnya aktif, jadi 13 temuan tidak terlihat). Setiap temuan yang diterima ditulis sebagai `#checkov:skip` beserta alasannya, jadi pengecualian ikut di-review di PR. Log Lambda disimpan 1 tahun. | `ci.yml`, `modules/` |
| `prevent_destroy` di queue SQS, bucket S3, dan KMS key. Dulu rename queue akan me-replace queue dan menghilangkan pesannya; KMS key yang terhapus membuat semua dokumen klaim tidak bisa dibaca. Sekarang plan-nya yang gagal. | `modules/sqs-queue`, `modules/s3-bucket` |
| Secret scan di CI (gitleaks). Rule bawaannya tidak menangkap `DATABASE_URL` yang bocor, jadi `.gitleaks.toml` menambah rule untuk password di connection URL; sudah dicek bahwa rule ini menangkap kebocoran di commit pertama. | `.gitleaks.toml`, `ci.yml` |
| IAM worker prod dibatasi ke 4 aksi SQS di queue-nya sendiri (sama dengan dev). | `claims/prod/claims-worker-iam` |
| Dokumentasi ditulis ulang sesuai kenyataan. | `docs/` |

Ditambah dari task 02/03: alarm dengan tujuan notifikasi yang nyata, default aman untuk
modul S3.

**Kenapa Kubernetes Secret biasa untuk sekarang.** Target hari ini adalah mengeluarkan
password dari git, dan `kubectl create secret` bisa melakukannya tanpa tool baru. Ini
bukan kondisi akhir: Secret dibuat manual, tidak ber-versi, dan rotasinya manual. Targetnya
adalah **External Secrets Operator + AWS Secrets Manager**. Secrets Manager, bukan Vault:
managed, sekitar $0,40/secret/bulan, dan aksesnya lewat IRSA. Menjalankan Vault sendirian
berarti satu sistem kritis lagi yang harus dioperasikan. Chart tidak perlu diubah: ESO
membuat Secret `claims-worker-db` yang sama, `envFromSecrets` tetap berfungsi.
Direncanakan di hari 46–90.

Tidak diperbaiki di kode: #1 dan #5 adalah tindakan di AWS, bukan perubahan repo.

## Rollout yang aman

Urutannya seperti ini. Setiap langkah kecil dan dicek dulu sebelum lanjut.

1. **Hari ini, tanpa deploy:** nonaktifkan key `claims-reports-uploader`
   (`aws iam update-access-key --status Inactive`), cek CloudTrail untuk key itu dan IP
   `198.51.100.77`, baca semua finding GuardDuty 90 hari terakhir di console, sampaikan
   temuannya ke security dan legal. Nonaktifkan key `budi` dengan cara yang sama. Key yang
   inactive bisa diaktifkan lagi kalau ada yang penting rusak.
2. **Rotasi password DB sebelum deploy perubahan chart.** Password lama ada di riwayat git
   selamanya. Bersama pemilik DB: password baru → buat Secret `claims-worker-db` di dev dan
   prod → `helmfile diff` (yang diharapkan hanya `DATABASE_URL` pindah ke `envFrom`) →
   apply dev, cek, apply prod → cabut password lama. Kalau Secret belum ada, pod baru tidak
   start (`CreateContainerConfigError`) dan rollout tertahan dengan sebagian besar pod lama
   masih berjalan; rollback-nya `helm rollback` (bisa dipakai selama password lama belum
   dicabut, karena itu pencabutan jadi langkah terakhir).
3. **Lambda GuardDuty:** apply `platform/prod/alerts-topic`, konfirmasi email, lalu import
   log group yang sudah ada
   (`terragrunt import aws_cloudwatch_log_group.lambda /aws/lambda/guardduty-2slack`) dan
   apply. Test dengan `aws guardduty create-sample-findings` dan cek Slack.
4. **IAM worker prod:** cek dulu di CloudTrail apakah ada panggilan SQS oleh
   `claims-worker-prod` yang tidak ada di daftar baru. Apply di siang hari, pantau log
   worker dan kedalaman queue selama 15 menit. Rollback: apply ulang commit sebelumnya.
5. `apply.yml`: tidak ada yang perlu di-rollout. Hapus secret `AWS_ACCESS_KEY_ID` dari
   GitHub kalau ada.

## 90 hari pertama

**Hari 1–14: hentikan kebocoran**
- Semua langkah rollout di atas, ditambah follow-up incident.
- Branch protection di `main`, CODEOWNERS untuk `live/**/prod` dan `apps/acme-prod-cluster`.
- Alert masuk ke Slack/PagerDuty, kesepakatan on-call sederhana dengan tim claims.

**Hari 15–45: tahu apa yang berjalan, deploy tanpa laptop**
- Inventaris resource yang tidak ada di Terraform; import `claims-db`, detector GuardDuty,
  dan state bucket.
- Pastikan backup claims-db ada dan lakukan satu kali test restore.
- Pipeline CI: plan di PR, apply setelah approval, GitHub OIDC sebagai ganti key (task 04).
- IAM Identity Center untuk orang; hentikan pemakaian IAM user.

**Hari 46–90: buat semuanya membosankan (stabil)**
- Upgrade EKS ke versi yang di-support, upgrade atau ganti ingress-nginx.
- Hardening worker (requests, probe, image di-pin, PDB). Secret dari AWS Secrets Manager
  lewat External Secrets, bukan `kubectl`.
- Rencanakan pemisahan akun dev/prod dan NAT per AZ, lengkap dengan angka biaya.
- Runbook untuk 5 jenis kegagalan teratas.
