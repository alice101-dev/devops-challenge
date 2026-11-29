# Memulihkan claims-worker (14 Okt 2026, malam kejadian)

Yang akan saya jalankan, berurutan. Laptop + VPN adalah satu-satunya jalur deploy saat
ini, jadi ini `helmfile apply` dari mesin saya. Waktu dalam WIB.
English version: [`recovery.md`](./recovery.md)

## 0. Sebelum menyentuh apa pun (2 menit)

- Balas Rina: bukan database, penyebabnya sudah ketemu, fix ~30 menit, tidak ada dokumen
  yang hilang.
- Minta di #claims-eng agar tidak ada yang menjalankan `helmfile apply` ke prod sampai saya
  bilang aman.

## 1. Pastikan penyebabnya (5 menit)

```bash
kubectl config use-context arn:aws:eks:ap-southeast-3:111111111111:cluster/acme-prod

# Pod berjalan sebagai claims-worker-sa
kubectl -n claims get deploy claims-worker -o jsonpath='{.spec.template.spec.serviceAccountName}'

# Role hanya percaya system:serviceaccount:claims:claims-worker.
# Sekalian memastikan AWS sama dengan repo (dulu ada yang diubah manual).
aws iam get-role --role-name claims-worker-prod \
  --query 'Role.AssumeRolePolicyDocument.Statement[].Condition'

# Riwayat release, supaya tahu sedang di revision berapa
helm -n claims history claims-worker
```

Kalau trust policy di AWS berbeda dengan yang ada di repo, berhenti dan lanjut ke "Plan B"
di bawah.

## 2. Batasi dampak sebelum fix (2 menit)

KEDA sudah scale ke 30 replica karena ada 48 ribu pesan menunggu. Kalau 30 pod langsung
bekerja bersamaan, itu ~240 koneksi DB (pool 8 per pod) dan 120 job OCR paralel. Saya
belum tahu `max_connections` DB-nya, jadi mulai dari kecil:

```bash
kubectl -n claims annotate scaledobject claims-worker \
  autoscaling.keda.sh/paused-replicas="5" --overwrite
```

## 3. Terapkan fix (5–10 menit)

Fix-nya adalah revert satu baris di `apps/acme-prod-cluster/values/claims-worker.yaml`
(service account kembali ke `claims-worker`). Tidak perlu mengubah IAM.

```bash
git checkout main && git pull        # fix sudah di-merge; deploy sesuai isi git
cd apps/acme-prod-cluster
helmfile --selector name=claims-worker diff
# yang diharapkan: ServiceAccount claims-worker-sa dihapus, claims-worker ditambah,
#                  serviceAccountName di Deployment berubah. Tidak ada yang lain.
helmfile --selector name=claims-worker apply
```

Kalau `apply` timeout, **jangan** dianggap selesai (begitulah awal kejadian ini). Cek
`helm -n claims history claims-worker` dan `kubectl -n claims rollout status deploy/claims-worker`.

## 4. Cek apakah berhasil (15 menit)

```bash
kubectl -n claims rollout status deploy/claims-worker
kubectl -n claims get pods                                   # Running, restart tidak terus naik
kubectl -n claims logs deploy/claims-worker --since=5m | grep -iE 'WebIdentityErr|AccessDenied'   # kosong

Q=https://sqs.ap-southeast-3.amazonaws.com/111111111111
aws sqs get-queue-attributes --queue-url $Q/claims-documents \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
# NotVisible > 0 (sedang diproses), Messages turun di setiap pengecekan

aws sqs get-queue-attributes --queue-url $Q/claims-documents-dlq \
  --attribute-names ApproximateNumberOfMessages
# harus tetap 0. Kalau naik, dokumen gagal karena alasan lain -> pause (lihat Rollback)
```

Selain itu: pantau koneksi DB dan slow query, dan minta Rina/support mengecek bahwa salah
satu klaim yang tertahan sudah lewat dari status "documents uploaded".

## 5. Naikkan kapasitas bertahap (sampai backlog habis)

Kalau DB dan DLQ aman setelah ~15 menit, naikkan batasnya bertahap, lalu kembalikan kontrol
ke KEDA:

```bash
kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas="10" --overwrite
kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas="20" --overwrite
kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas-
```

Selesai kalau `ApproximateNumberOfMessages` mendekati 0 dan alarm
`claims-documents-oldest-message-age` kembali OK.

## Rollback

Rollback ke revision Helm sebelumnya hanya mengembalikan service account yang rusak, jadi
tidak berguna. Yang akan saya lakukan:

- **Worker jalan tapi membebani DB atau DLQ terisi:** hentikan pemrosesan.
  `kubectl -n claims annotate scaledobject claims-worker autoscaling.keda.sh/paused-replicas="0" --overwrite`
  Pesan tetap aman di SQS (retensi 4 hari, pesan tertua kedaluwarsa ~Sabtu 17 Okt 17:38 WIB).
- **Plan B, masih AccessDenied setelah revert:** AWS tidak sama dengan repo. Tambahkan
  `claims-worker` kembali ke trust policy secara manual dengan `aws iam update-assume-role-policy`,
  catat persis apa yang diubah, dan samakan repo keesokan paginya.
