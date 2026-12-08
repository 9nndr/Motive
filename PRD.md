# Product Requirements Document (PRD)
## Alight Motion XML Intelligence

- Status: Draft v0.1
- Platform: Android dan iOS
- Pendekatan: local-first, offline-capable
- Fokus MVP: memahami dan menghasilkan project Alight Motion

## 1. Ringkasan
Aplikasi mobile yang membantu pengguna memahami struktur project Alight Motion, mempelajari layer, keyframe, efek, transisi, dan preset dari sampel terverifikasi, lalu menyusun perubahan melalui instruksi yang mudah dipahami.

Alight Motion tetap menjadi aplikasi target untuk membuka, mengedit, dan merender project. Aplikasi ini bukan pengganti atau renderer Alight Motion.

## 2. Masalah
- Struktur project dan parameter efek sulit dipahami manual.
- XML/preset sulit dipakai ulang dan dikombinasikan.
- Membuat variasi edit memerlukan pekerjaan berulang.
- Instruksi editing perlu diterjemahkan menjadi perubahan project yang valid.

## 3. Tujuan
1. Membaca dan memetakan struktur project dari sampel terverifikasi.
2. Menjelaskan elemen project dengan bahasa sederhana.
3. Menyimpan pengetahuan efek, parameter, keyframe, easing, dan preset.
4. Mengubah project secara terkontrol berdasarkan instruksi.
5. Mengekspor salinan project untuk diuji kembali di Alight Motion.
6. Menjalankan pemrosesan inti di perangkat tanpa layanan AI eksternal.

## 4. Bukan tujuan MVP
- Mengkloning seluruh aplikasi atau rendering engine Alight Motion.
- Membongkar APK atau mengakses kode privat sebagai prasyarat.
- Menghasilkan video final sendiri.
- Menjamin semua versi kompatibel sebelum pengujian.
- Mereplikasi video referensi secara otomatis.
- Mendukung CapCut/After Effects sejak awal.
- Menjalankan LLM besar di perangkat sejak hari pertama.

## 5. Pengguna sasaran
Pengguna Alight Motion yang ingin memahami project, memakai ulang preset, menggabungkan efek, dan mengotomasi pembuatan variasi edit.

## 6. Alur utama

### A. Import dan inspect
1. Pilih file project hasil ekspor Alight Motion.
2. Aplikasi membuat salinan kerja lokal.
3. Parser mendeteksi format dan versi jika tersedia.
4. Inspector menampilkan komposisi, layer, media reference, durasi, keyframe, dan efek yang dikenali.
5. Elemen yang belum dikenali ditandai sebagai unknown, bukan ditebak.

### B. Belajar dari eksperimen
1. Masukkan sampel sebelum dan sesudah satu perubahan.
2. Bandingkan struktur keduanya.
3. Tinjau perubahan yang terdeteksi.
4. Beri label efek/parameter dan konfirmasi hasil visual.
5. Simpan temuan beserta bukti dan status verifikasi.

### C. Membuat atau mengubah project
1. Pilih project dasar atau template terverifikasi.
2. Berikan instruksi natural language.
3. Local Intelligence menyusun EditPlan terstruktur.
4. Rule engine memeriksa dukungan dan kompatibilitas.
5. Tampilkan preview perubahan untuk persetujuan.
6. Generator membuat salinan project.
7. Validator memeriksa output sebelum ekspor.
8. Pengguna menguji hasil di Alight Motion.

## 7. Fitur MVP

### P0 — Wajib
- Import file melalui file picker Android/iOS.
- Deteksi format dan error yang jelas.
- Parser yang tidak mengubah file sumber.
- Project inspector.
- Diff dua sampel project.
- Knowledge base lokal untuk struktur, efek, parameter, dan preset.
- Generator untuk operasi yang sudah diverifikasi.
- Validator dan export sebagai file baru.
- Riwayat eksperimen dan status verifikasi.
- Penanganan unknown/unsupported tanpa asumsi diam-diam.

### P1 — Berikutnya
- Chat/instruction interface lokal.
- Preview EditPlan sebelum diterapkan.
- Preset composer.
- Pencarian knowledge base.
- Backup/restore knowledge base.
- Evaluasi model bahasa lokal kecil jika rule-based parsing tidak cukup.

### P2 — Eksplorasi
- Analisis video referensi: beat, scene, dan motion.
- Pemetaan analisis video ke EditPlan.
- Adapter untuk format editor lain.

## 8. Persyaratan fungsional
| ID | Persyaratan |
|---|---|
| FR-01 | Pengguna dapat memilih file project dari penyimpanan. |
| FR-02 | File sumber tidak pernah diubah. |
| FR-03 | Parser menghasilkan representasi internal untuk struktur yang diketahui. |
| FR-04 | Struktur unknown ditandai dan dipertahankan jika aman. |
| FR-05 | Inspector menampilkan layer, properti, keyframe, dan efek yang dikenali. |
| FR-06 | Pengguna dapat membandingkan dua sampel. |
| FR-07 | Setiap knowledge entry menyimpan bukti dan status verifikasi. |
| FR-08 | Generator hanya menerapkan operasi yang telah diverifikasi. |
| FR-09 | Validator memeriksa well-formedness, referensi, ID, dan invariant yang diketahui. |
| FR-10 | Export membuat file baru dan tidak menimpa sumber secara default. |
| FR-11 | Pemrosesan inti berjalan lokal tanpa API eksternal. |
| FR-12 | Pengguna dapat membatalkan perubahan dan kembali ke salinan sebelumnya. |

## 9. Persyaratan nonfungsional
- Privasi: tidak ada upload otomatis.
- Keandalan: transformasi transactional dan sumber immutable.
- Performa: pekerjaan berat tidak membekukan UI.
- Portabilitas: satu basis kode mobile dengan adapter file system per platform.
- Kompatibilitas: catat versi aplikasi dan konteks eksperimen.
- Keamanan: perlakukan file project sebagai input tidak tepercaya.

## 10. Prinsip AI
- Bukti eksperimen dan validator adalah sumber kebenaran, bukan tebakan model.
- Model tidak boleh mengarang tag, ID efek, parameter, atau rentang nilai.
- Permintaan yang tidak didukung knowledge base harus dijelaskan sebagai unsupported.
- Model lokal opsional hanya menerima data yang diperlukan.
- Pengguna menyetujui EditPlan sebelum project diubah.

## 11. Kriteria penerimaan MVP
1. Sampel yang didukung dapat diimpor dan diparse tanpa mengubah sumber.
2. Inspector benar pada fixture yang telah diverifikasi.
3. Diff menunjukkan perubahan dari eksperimen satu variabel.
4. Knowledge entry mencatat bukti, versi, dan status.
5. Generator menerapkan minimal satu transformasi terverifikasi.
6. Output lolos validasi internal dan berhasil diuji impor di versi target Alight Motion.
7. Output tidak menimpa input.
8. Fitur inti berjalan offline setelah data tersedia di perangkat.

## 12. Risiko
| Risiko | Mitigasi |
|---|---|
| Format berubah antarversi | Fixture dan profil kompatibilitas per versi. |
| Struktur belum diketahui | Tandai unknown dan eksperimen satu variabel. |
| Media eksternal hilang | Catat dependency, jangan hapus referensi tak dikenal. |
| XML valid tetapi gagal diimpor | Uji impor nyata di aplikasi target. |
| Model lokal terlalu berat | Rule engine dahulu; model opsional. |
| Perbedaan Android/iOS | Abstraction layer file access dan background processing. |
