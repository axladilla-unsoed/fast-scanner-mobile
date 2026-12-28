# FastScan v2 Implementation Plan

> Lanjutan plan v1. Spec: `docs/superpowers/specs/2026-12-28-fast-scanner-design.md` bagian "Tambahan v2".
> Eksekusi: native (executing-plans), TDD per tugas, branch `fast-scanner`.

## Global Constraints (tambahan)
- Default ketajaman: floor 600, relatif 0.85 × puncak 3 dtk. motionThreshold tetap 0.35.
- DPI: 150/200/300; default 200. Sisi panjang simpanan sesi: 3900 px. JPEG quality 72 (export 80 untuk 300 DPI).
- Pengaturan diingat di `<appDocs>/settings.json` (tanpa dependensi baru).

## Review Focus
1. Halaman bertulisan sedikit tetap bisa dijepret (skor rendah tapi stabil) → tes relatif di T1.
2. Mode Manual tidak pernah jepret sendiri, meski semua syarat terpenuhi → tes T1 & T3.
3. DPI Tinggi pada foto kurang detail tidak memperbesar → tes T4.
4. Jepret beruntun memilih foto tertajam & menghapus sisanya → tes T2.
5. Settings rusak/tidak ada → pakai default, tidak crash → tes T5.

### T1: CaptureGate — tajam relatif + requireEdge
- `CaptureGate({sharpFloor=600, relative=0.85, peakWindow=3s, ...})`; `setMode(CaptureMode.auto|manual)`.
- Manual: edge tidak disyaratkan, tidak auto-fire, hanya requestManual.
- Tes: halaman sedikit tulisan (skor 700 stabil) fire; skor 900 setelah puncak 1600 tidak fire; manual tanpa quad + requestManual fire; manual tanpa request tidak fire.
### T2: pickSharpest(paths) → path terbaik, sisanya dihapus (image_processor) + kLongEdge 3900.
### T3: Kamera — segmen Otomatis|Manual, burst 3, manual → CropScreen(fresh) → kembali.
### T4: Ekspor DPI — `pageJpegBytes(page, maxLongEdge)`; `jpegSize(bytes)`; `nativeDpi`; SaveSheet Kualitas + peringatan.
### T5: SettingsStore (mode, dpi) JSON + provider.
### T6: Build release, pasang, verifikasi di HP bersama pemilik.
