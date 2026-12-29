# FastScan v4 — Error yang manusiawi & deteksi tepi lebih pintar (SPEC)

Hasil sesi grill 2026-12-29. **Menimpa** `2026-12-28-fast-scanner-design.md` bila bertentangan.
Pemicu: (1) force close saat menjahit struk (SIGSEGV), (2) deteksi tepi gagal di latar marmer/kain.

## Fakta yang sudah diketahui
- Crash 29 Des 14.03 & 14.04: `SIGSEGV SEGV_MAPERR` di thread `DartWorker`, pc sama di kedua crash; tidak ada
  jejak low-memory-killer / OOM → penyebab = membaca `Mat.data` (view memori native) setelah Mat dibebaskan.
  Diperbaiki di 1a4ab15 (`matBytes`), **belum diverifikasi di HP**.
- Crash native tidak bisa ditangkap try/catch Dart; Android menutup seluruh proses.
- Batas titik cocok sudah diturunkan 100 → 60 (data: pasangan benar ≥ 93, pasangan acak ≤ ±24).
- Detektor berlapis (tepi → terang → netral/warna) sudah ada di 1a4ab15; 6 foto pemilik lolos.

## Keputusan terkunci
| # | Keputusan |
|---|---|
| Q1 | Crash native: **pemulihan saat app dibuka lagi** sekarang; proses Android terpisah hanya bila crash masih terjadi setelah perbaikan memori. |
| Q2 | Setiap kegagalan = **apa terjadi + kenapa (bahasa awam) + tombol tindakan**; detail teknis di balik "Detail". Tabel pesan di bawah. |
| Q3 | Pola yang sama untuk **semua** error yang kini menampilkan teks teknis mentah (kamera, simpan foto, baca dokumen, simpan/ekspor). |
| Q4 | Deteksi: **perkuat klasik dulu** (stabilisasi antar-frame, skor kandidat, line-fitting sudut), ukur; model AI hanya bila target Q8 tak tercapai. |
| Q5 | Data uji: 6 foto pemilik (privat, `test/fixtures/private/`) + dataset publik SmartDoc 2015 Ch.1 (CC BY 4.0, sitasi Burie et al., ICDAR 2015). Dataset tidak di repo; diunduh skrip. |
| Q6 | Mode Otomatis: tajam + diam tetapi tanpa tepi ±3 dtk → petunjuk "Tepi tidak terlihat — coba latar lebih gelap/polos, atau tekan shutter lalu atur tepi sendiri"; shutter → Atur tepi. |
| Q7 | Hanya **sampel resmi SmartDoc (21 MB)** sebagai tes otomatis; set lengkap 1,5 GB tidak dipakai. |
| Q8 | Target: SmartDoc sampel IoU ≥ 0,90 pada ≥ 90% frame; 6 foto pemilik semua terdeteksi IoU ≥ 0,85; salah deteksi ≤ 2% pada frame tanpa dokumen. Skor dasar detektor sekarang diukur dulu. |
| Q9 | "Jahit lebih ringan" (kanvas sisi panjang 4500 px) — **hanya** di layar pemulihan & pesan memori habis. |
| Q10 | Catatan error **lokal di HP** (waktu, langkah, versi app, pesan teknis; tanpa foto) + tombol "Bagikan laporan". Tanpa kirim otomatis. |
| Q11 | **Prototype HTML dulu** untuk: lembar error, layar pemulihan, petunjuk tepi, Bagikan laporan → disetujui → bangun (TDD). |

## Tabel pesan menjahit (Q2)
| Penyebab | Pesan | Tombol |
|---|---|---|
| Titik cocok < 60 | "Potongan a dan b kurang tumpang tindih, jadi tidak bisa disambung." | Ulangi potongan b · Batalkan |
| Bentuk/skala tak wajar | "Potongan b terlihat miring atau terlalu jauh dibanding potongan sebelumnya." | Ulangi potongan b · Batalkan |
| Memori habis | "HP kehabisan memori untuk menjahit sebanyak ini." | Jahit lebih ringan · Batalkan |
| Foto tak terbaca | "Salah satu foto potongan tidak bisa dibaca." | Ulangi potongan itu · Batalkan |
| Lainnya | "Terjadi kesalahan tak terduga saat menjahit." + kode singkat | Coba lagi · Bagikan laporan · Batalkan |

## Ulangi potongan yang tepat (masukan pemilik 29 Des)
Masalah: pesan hanya angka ("46 titik < 60"), tidak jelas potongan mana; "Ulangi potongan terakhir" membuang potongan
terakhir lalu jepretan baru *ditambah* di akhir — salah bila sambungan yang gagal ada di tengah.
- Layar gagal menampilkan **deretan potongan bernomor**; pasangan gagal merah dengan ✕, sambungan lain ✓.
- Pesan: "Potongan b tidak nyambung dengan potongan a — bagian yang sama kurang banyak terlihat di keduanya."
  Angka titik cocok hanya di "Detail".
- Pilihan bawaan = potongan b; pengguna bisa mengetuk potongan lain. Tombol utama "Ulangi potongan N".
- Jepretan ulang **mengganti potongan N di tempatnya** (bukan menambah); spanduk "Mengganti potongan N dari M ·
  sejajarkan dengan jejak potongan N−1"; jejak ungu = potongan N−1; setelah jepret → **jahit ulang otomatis**.
- Log `FASTSCAN_STITCH` mencatat pasangan & alasan kegagalan.
- Tata letak landscape: panel kontrol kamera tidak boleh terpotong (temuan screenshot HP 15.23).

## Pemulihan crash (Q1/Q9)
- Sebelum menjahit: tulis penanda `stitch_pending.json` (daftar path potongan, waktu) di folder sesi; potongan
  **tidak** dibersihkan `cleanTempOnStart` selama penanda ada. Hapus penanda saat selesai/gagal-tertangani.
- App dibuka & penanda ada → layar: "Penjahitan tadi gagal dan aplikasi tertutup. Potongan Anda masih tersimpan."
  [Coba lagi] [Jahit lebih ringan] [Buang potongan] [Bagikan laporan]. Catatan error ditulis otomatis.

## Di luar cakupan
Proses Android terpisah, model AI, set lengkap SmartDoc, telemetri online.
