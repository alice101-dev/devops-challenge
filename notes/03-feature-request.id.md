# 03 — Penyimpanan dokumen klaim

English version: [`03-feature-request.md`](./03-feature-request.md)

## Yang saya buat

- **`modules/s3-bucket` diperketat** (sebelumnya tanpa public access block, tanpa konfigurasi
  enkripsi, dan `force_destroy = true` secara default):
  public access diblok, ACL dimatikan, policy wajib HTTPS, SSE-S3 secara default atau KMS
  key khusus (`kms_encryption`), `force_destroy` mati secara default, lifecycle rule yang
  bisa menghapus versi lama dan membatalkan upload yang macet. Test ada di
  `modules/s3-bucket/tests`.
- **Stack bucket**: `claims/{dev,prod}/claims-documents-bucket`. Versioned, punya KMS key
  sendiri. Dev menghapus file setelah 30 hari. Prod menyimpan file sampai ada periode
  retensi.
- **Role backend** `claims/{dev,prod}/claims-api-iam`: IRSA, hanya upload (`PutObject` di
  `claims/*`). Backend memberi aplikasi presigned URL.
- **Akses baca claims-worker** di dev (`GetObject` + `kms:Decrypt`).
- Dokumentasi: `docs/claims-documents.md`.

## Yang saya lakukan berbeda dari permintaan

**Tidak ada IAM user dengan access key.** Bucket ini akan berisi KTP dan rekam medis, data
paling sensitif yang kita punya. Access key statis tidak pernah kedaluwarsa dan akhirnya
tersimpan di laptop, file `.env`, dan log CI. User reports uploader memakai pola persis
seperti itu, dan finding GuardDuty untuk user tersebut (S3 exfiltration, severity 8)
sepertinya tidak pernah sampai ke Slack (task 01). Sebagai gantinya:

- backend: role pod lewat IRSA, tanpa key sama sekali;
- aplikasi: presigned URL, jadi file langsung masuk ke S3 dan aplikasi tidak memegang
  kredensial AWS;
- script di laptop: hanya dev, lewat role yang di-assume dengan login milik engineer
  sendiri. Belum dibuat karena saya butuh nama orangnya (lihat pertanyaan). Tidak ada akses
  laptop ke dokumen customer di prod.

## Keputusan dan asumsi

- Backend berjalan di EKS, namespace `claims`, service account `claims-api`. Backend tidak
  ada di repo ini, jadi ini tebakan; mudah diubah di `claims-api-iam`.
- Key object berformat `claims/<claim-id>/<document-id>`. Akses dibatasi ke `claims/*`.
- KMS key khusus, bukan SSE-S3: sekitar $1/bulan per key. Dengan ini izin decrypt terpisah,
  dan setiap decrypt tercatat di CloudTrail.
- Akses baca worker prod belum ditambahkan. Kalau ditambahkan sekarang,
  `prod/claims-worker-iam` (stack yang kita butuhkan saat incident) jadi bergantung pada
  bucket yang belum ada. Akan ditambahkan saat rollout prod.
- Sengaja belum dikerjakan: S3 access logging / CloudTrail data events, replikasi lintas
  region (Jakarta satu-satunya region kita dan data mungkin wajib tetap di Indonesia; belum
  dicek), scan malware untuk upload (GuardDuty Malware Protection for S3). Sebaiknya
  dikerjakan sebelum volume prod besar.

## Rollout

1. dev: apply `claims-documents-bucket`, lalu `claims-api-iam`, lalu `claims-worker-iam`.
2. `prod/reports-bucket` ikut terkena modul yang diperketat saat apply berikutnya: public
   access block baru, ACL mati, konfigurasi enkripsi, policy wajib HTTPS. Sebelum apply itu
   saya cek CloudTrail untuk upload yang memakai ACL atau HTTP biasa, dan baca plan baris per
   baris. Ini perubahan terpisah dari fitur ini.
3. prod: setelah pertanyaan di bawah terjawab dan alurnya berhasil di dev.

## Balasan untuk Rina

> Hai Rina! Storage dev untuk dokumen klaim sudah siap (kodenya sedang di-review, bisa saya
> apply begitu kamu konfirmasi pertanyaan pertama di bawah).
>
> **Yang kamu dapat di dev**
> - bucket `acme-claims-documents-dev`: private, terenkripsi, file dihapus setelah 30 hari
>   (dev hanya untuk file test ya, tolong jangan pakai KTP asli 🙏)
> - backend kalian bisa upload pakai role pod-nya sendiri dan memberi aplikasi presigned URL,
>   jadi aplikasi upload langsung ke S3. Tidak ada key di aplikasi maupun backend.
> - claims-worker bisa membaca file untuk OCR
>
> **Satu hal yang saya lakukan berbeda:** tidak ada IAM user dengan access key. Ini KTP dan
> rekam medis, dan key yang berlaku selamanya adalah cara paling gampang untuk bocor. Saya
> juga sedang mengecek aktivitas aneh di user reports uploader, yang setup-nya sama. Untuk
> script di laptop, saya buatkan role di dev yang dipakai dengan login kamu sendiri. Tidak
> ada akses laptop ke dokumen prod.
>
> **Yang saya butuhkan dari kamu**
> 1. Backend jalan di mana? Saya asumsikan EKS, namespace `claims`, service account
>    `claims-api`. Kalau salah, kabari yang benar.
> 2. Oke dengan format key file `claims/<claim-id>/<document-id>`?
> 3. Siapa saja yang butuh akses laptop di dev, dan script-nya untuk apa?
> 4. Ukuran file maksimal dan tipe file yang boleh, supaya upload URL bisa membatasinya.
> 5. Apakah backend perlu membaca file lagi, misalnya untuk ditampilkan ke customer?
>
> **Dan dari product / legal, sebelum prod:**
> "Selama dibutuhkan untuk klaim" perlu angka pasti, misalnya "X tahun setelah klaim
> ditutup", dan siapa yang boleh menghapus dokumen customer kalau customer memintanya.
> Sampai itu jelas, prod menyimpan semuanya.
>
> Rencana: dev minggu ini. Prod setelah ada jawaban soal retensi dan kamu sudah mencoba
> alurnya di dev.
