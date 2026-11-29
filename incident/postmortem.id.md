# Postmortem: dokumen klaim tidak diproses (13–14 Okt 2026)

Blameless (tanpa menyalahkan individu). Waktu dalam WIB (UTC+7).
English version: [`postmortem.md`](./postmortem.md)

## Ringkasan

Sejak Selasa ~17:40 sampai fix diterapkan Rabu malam, tidak ada dokumen klaim yang
diproses. Perubahan kecil, yaitu rename service account Kubernetes milik claims-worker,
merusak akses AWS-nya, sehingga semua worker crash saat start. Alarm sebenarnya menyala
30 menit kemudian, tapi tidak terhubung ke siapa pun. Kita baru tahu dari customer sekitar
8 jam kemudian.

Penyebabnya bukan database. Slow query Selasa siang berasal dari job laporan bulanan dan
sudah berhenti pukul 15:29, dua jam sebelum gangguan dimulai.

## Dampak

- ~8,5+ jam tanpa pemrosesan dokumen (17:40 → fix Rabu malam).
- 48.213 dokumen menunggu di antrean pada pukul 02:10.
- 40+ tiket customer support: klaim tertahan di status "documents uploaded".
- **Tidak ada dokumen yang hilang.** Worker tidak pernah sampai membaca pesan, jadi tidak
  ada yang masuk ke dead-letter queue. Pesan disimpan 4 hari, jadi batas aman kita sampai
  ~Sabtu 17 Okt.
- Belum diketahui: berapa customer / klaim yang terdampak, dan apakah ada klaim yang
  melewati SLA.

## Timeline

| Waktu | Kejadian |
|---|---|
| Sen 12 Okt 11:04 | `maxReplicas` worker dinaikkan ke 30 untuk volume akhir bulan. |
| Sel 13 Okt 14:21–15:29 | Job laporan bulanan membuat query dashboard lambat. Selesai sendiri. Tidak berhubungan. |
| 17:38 | Commit `8f3c2a1` me-rename service account `claims-worker` → `claims-worker-sa`. |
| ~17:40 | `helmfile apply` ke prod dari laptop. Pod baru start lalu crash: `AccessDenied ... sts:AssumeRoleWithWebIdentity`. Pemrosesan berhenti. |
| ~17:50 | Apply pertama timeout (Helm menunggu pod yang tidak pernah ready). |
| 17:55 | Apply kedua bilang "nothing to change" dan dianggap berhasil. |
| 18:12 | Alarm `claims-documents-oldest-message-age` masuk status ALARM. **Tidak ada action, tidak ada yang diberi tahu.** |
| malam | KEDA terus scale up sampai 30 pod karena antrean terus bertambah. Semuanya crash. |
| Rab 14 Okt 01:38 | Customer support melaporkan 40+ tiket di #claims-eng. |
| 02:10 | Rina menghubungi platform. |
| Rabu malam | Nama service account dikembalikan, worker berjalan lagi, backlog dihabiskan bertahap (lihat `recovery.id.md`). |

## Akar masalah

Worker mendapat akses AWS lewat IRSA: IAM role-nya (`claims-worker-prod`) hanya mengizinkan
pod yang berjalan sebagai service account `claims:claims-worker`. Rename mengubah service
account di Helm values, tapi IAM role tidak ikut diubah. Akibatnya pod tidak bisa mendapat
kredensial AWS, tidak bisa membaca SQS, lalu berhenti.

Hal yang memperparah:

- Rename hanya dilakukan di prod. Dev masih memakai nama lama, jadi dev tidak bisa
  menangkap masalah ini.
- Deploy yang timeout terlihat seperti deploy yang berhasil.
- KEDA scale berdasarkan jumlah pesan di antrean memakai role-nya sendiri, jadi KEDA terus
  menambah pod yang crash alih-alih membuat masalahnya terlihat.

## Kenapa kita tahu dari customer

Alarm yang tepat sudah ada dan menyala pukul 18:12, tapi tidak punya tujuan notifikasi
(`AlarmActions: []`). Dokumentasi lama bilang alarm dikirim lewat PagerDuty. Kenyataannya
tidak. Tidak ada hal lain yang memantau worker. Jadi sinyal pertama yang dilihat orang
adalah komplain customer.

## Tindak lanjut

Semua saya yang pegang. Urut berdasarkan prioritas:

| # | Tindakan | Status |
|---|---|---|
| 1 | Kembalikan nama service account | Selesai, PR ini |
| 2 | Alarm antrean mengirim notifikasi ke SNS topic (on-call claims + platform). Queue tidak bisa lagi dibuat tanpa tujuan alarm. Ditambah alarm untuk pesan di DLQ. | Selesai, PR ini. Perlu di-apply dan subscription email dikonfirmasi. |
| 3 | CI check: service account harus cocok dengan trust policy IAM role-nya. Check ini gagal pada commit penyebab gangguan. | Selesai, PR ini |
| 4 | Alert masuk ke Slack (#claims-alerts) atau PagerDuty, tidak hanya email | Minggu ini |
| 5 | Proteksi `main`: wajib PR + review untuk `apps/*prod*` dan `live/**/prod`, dan deploy prod dari CI, bukan dari laptop (task 04) | 2 minggu ke depan |
| 6 | Hardening worker: request CPU/memory (pod prod saat ini BestEffort), readiness check, image tag di-pin, bukan `latest` | 2 minggu ke depan |
| 7 | Kalau tim ingin penamaan `<app>-sa`: buat IAM role percaya kedua nama dulu, lalu rename, lalu hapus nama lama | Saat diminta |
| 8 | Alert untuk pod yang crash-loop (butuh metrik cluster yang belum kita punya) | Nanti |
