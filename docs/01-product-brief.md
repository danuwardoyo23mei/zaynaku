# Product Brief: Zaynaku — Aplikasi Perencanaan Keuangan Rumah Tangga

> **Versi:** 1.0  
> **Status:** Draft Siap Review  
> **Target Platform:** Mobile (Android & iOS) — Offline-First & Real-Time Collaboration  
> **Model Biaya:** Gratis (Zero-Cost Architecture untuk Pengguna & Biaya Infrastruktur Minimal/Free-Tier)

---

## 1. Latar Belakang & Masalah yang Diselesaikan

Mengelola keuangan rumah tangga berbeda dengan mencatat pengeluaran pribadi. Di dalam keluarga, tantangan terbesarnya meliputi:

1. **Penghasilan Tidak Selalu Tetap:** Banyak rumah tangga menggabungkan pemasukan pasti (gaji bulanan) dan pemasukan tidak pasti (freelance, sampingan, bonus, proyek). Tanpa pemisahan yang jelas, keluarga rawan *over-budgeting* karena menganggap estimasi penghasilan tambahan sebagai uang yang sudah pasti aman dipakai.
2. **Kebutuhan Tercampur Tanpa Skala Prioritas:** Pengeluaran pokok (beras, listrik, cicilan, susu anak) sering tergerus oleh pengeluaran sekunder/tersier karena tidak dikelompokkan berdasarkan tingkat prioritas.
3. **Tagihan Sering Terlewat atau Telat Dicatat:** Notifikasi pengingat biasa sering diabaikan atau ditutup karena pengguna harus membuka aplikasi dari awal, mencari menu, dan mengetik ulang detail tagihan.
4. **Kurangnya Konsistensi & Transparansi Pasangan:** Pasangan suami-istri sering tidak tahu apakah suatu tagihan sudah dibayar oleh pihak lain, dan pencatatan keuangan sering berhenti di tengah bulan karena terasa membosankan atau melelahkan mata.
5. **Ketergantungan Koneksi Internet:** Aplikasi keuangan yang lambat atau gagal menyimpan saat sinyal lemah membuat momen pencatatan langsung terlewat.

---

## 2. Visi Produk

**Zaynaku** adalah aplikasi mobile perencanaan dan pengelolaan keuangan rumah tangga yang **super cepat, nyaman di mata, gratis, offline-first, dan kolaboratif secara real-time**—membantu keluarga memetakan prioritas kebutuhan, mengelola pemasukan pasti maupun tidak pasti, menindaklanjuti tagihan langsung dari notifikasi, serta menjaga disiplin finansial melalui laporan yang tajam dan sistem pencapaian yang suportif.

---

## 3. Target Pengguna & Persona Utama

| Persona | Karakteristik | Kebutuhan Utama |
| :--- | :--- | :--- |
| **Pengelola Keuangan Keluarga (Primary Planner)** | Suami/istri yang menyusun pos anggaran bulanan & memantau laporan. | Budgeting berbasis prioritas, pemisahan gaji vs freelance, laporan over-budget & tagihan tertunda yang akurat. |
| **Pasangan / Anggota Kolaborator (Co-Manager)** | Pasangan yang ikut belanja harian atau membayar tagihan tertentu. | Input transaksi super cepat (< 3 detik), notifikasi tagihan yang sinkron agar tidak bayar ganda, akses bersama real-time. |
| **Pekerja Hybrid / Freelancer Berkeluarga** | Memiliki penghasilan tetap + pendapatan sampingan fluktuatif. | Simulasi alokasi aman dari gaji pasti dan pencatatan realisasi penghasilan tambahan secara terpisah. |

---

## 4. Proposisi Nilai & Fitur Unggulan

### A. Smart Income-to-Priority Budgeting
- **Multi-Sumber Pemasukan:** Memisahkan **Pemasukan Pasti** (gaji, tunjangan tetap) dan **Pemasukan Tidak Pasti** (freelance, sampingan, bonus) lengkap dengan status *Estimasi* vs *Terealisasi*.
- **Budgeting Berbasis Tingkatan Prioritas:**
  - **Prioritas 1 (Wajib / Primer):** Kebutuhan hidup pokok & kewajiban rutin (di-cover penuh oleh Pemasukan Pasti terlebih dahulu).
  - **Prioritas 2 (Penting / Sekunder):** Dana darurat, kesehatan, pendidikan, tabungan target.
  - **Prioritas 3 (Fleksibel / Tersier):** Hiburan, jajan, hobi, *wishlist* (aman dialokasikan dari sisa gaji atau realisasi pemasukan tidak pasti).

### B. Actionable Smart Bill Notifications
- Jadwal tagihan fleksibel: **Sekali Aktif (One-Time)**, **Berulang Mingguan (Weekly)**, dan **Berulang Bulanan (Monthly)**.
- **3 Aksi Langsung dari Notifikasi (Tanpa Ribet):**
  1. **Tap Notifikasi ("Input Sekarang"):** Deep-link instan ke layar konfirmasi/input transaksi dengan nominal, kategori, dan sumber dana yang sudah terisi otomatis (*pre-filled*).
  2. **Tombol "Input Nanti":** Menunda pengingat (*snooze*) ke jam/hari berikutnya.
  3. **Tombol "Belum Ada Pembayaran":** Langsung menandai tagihan periode tersebut sebagai *Belum Dibayar / Tertunda* sehingga otomatis masuk ke daftar *Tagihan Belum Ditunaikan* di dashboard & laporan, serta terlihat oleh pasangan.

### C. Laporan Keuangan Bulanan Terintegrasi & Presisi
- Ringkasan komprehensif real-time:
  - Total Pemasukan (Pasti vs Tidak Pasti: Estimasi vs Realisasi).
  - Total Pengeluaran (per kategori & per tingkat prioritas).
  - **Daftar Tagihan Belum Ditunaikan** (beserta tanggal jatuh tempo & total kewajiban).
  - **Daftar Pengeluaran Over-Budget** (selisih nominal, persentase pembengkakan, dan status prioritas).
  - Sisa Saldo Aman (*Safe-to-Spend*) & kesehatan rasio cashflow keluarga.

### D. Desain Proporsional & Nyaman di Mata (*Eye-Comfort Finance UI*)
- Palet warna lembut (*low-glare* warm off-white di Light Mode & soft charcoal slate di Dark Mode), kontras terkalibrasi (WCAG AA+), tidak menyilaukan saat mengecek angka malam hari.
- Tipografi angka **`tabular-nums`** agar deretan nominal rupiah sejajar sempurna dan mudah diaudit.
- Hierarki visual bersih dengan kepadatan informasi seimbang (*progressive disclosure*).

### E. Gamifikasi Disiplin & Notifikasi Emosional
- **Target Achievement Mingguan & Bulanan:** Tantangan disiplin seperti *Streak Catat Harian*, *Zero Over-Budget Prioritas 1*, dan *Lunas Tagihan Tepat Waktu*.
- **Notifikasi Cantik (Celebration):** Apresiasi hangat dengan visual/badge menarik saat target mingguan/bulanan tercapai atau disiplin mencatat terjaga.
- **Notifikasi Sedih (Gentle Empathy Reminder):** Pengingat lembut dengan ekspresi karakter sedih/memelas (tidak menghakimi) ketika pengguna lama tidak menginput atau memperbarui data, disertai 1-tap shortcut untuk langsung update.

### F. Super Cepat, Offline-First, & Kolaborasi Real-Time
- **Offline-First Engine:** Database lokal menjadi sumber utama UI (*instant read/write* < 50ms). Bisa dipakai 100% tanpa internet, termasuk notifikasi tagihan lokal.
- **Auto-Sync & Real-Time Collaboration:** Saat online, antrean perubahan tersinkron otomatis dan pembaruan antar anggota keluarga terjadi secara real-time di semua halaman (Input -> Budget -> Notifikasi -> Laporan).

---

## 5. Alur Proses Pembuatan Aplikasi yang Runtut (System Success Roadmap)

Untuk memaksimalkan tingkat keberhasilan sistem, pengembangan dilakukan dalam 6 fase berurutan:

1. **Fase 1 — Discovery & Architecture Lock:** Finalisasi PRD, skema database lokal-cloud, aturan sinkronisasi offline, dan kontrak state real-time.
2. **Fase 2 — Design System & Interactive Prototype:** Pembuatan *Eye-Comfort Design System*, komponen UI, alur *Quick Input*, dan *Notification UX* sebelum menulis fitur kompleks.
3. **Fase 3 — Core Offline-First Foundation:** Setup project mobile, local database + sync queue engine, autentikasi & *Household Workspace* kolaborasi.
4. **Fase 4 — Core Financial Modules:** Pemasukan (Pasti/Tidak Pasti), Budgeting Prioritas, Transaksi Super Cepat, dan Laporan Bulanan Terintegrasi.
5. **Fase 5 — Smart Notifications & Achievement Engine:** Penjadwalan tagihan (1x, mingguan, bulanan), action buttons notifikasi (`Input Nanti`, `Belum Ada Pembayaran`, `Input Sekarang`), serta sistem target mingguan/bulanan & notif cantik/sedih.
6. **Fase 6 — Hardening, Offline-Conflict Testing, & Release:** Uji skenario offline-online, uji kolaborasi dua perangkat, audit performa (< 1.5s cold start), dan rilis bertahap.

---

## 6. Rekomendasi Stack Teknis (Gratis, Cepat, & Real-Time)

| Komponen | Rekomendasi Utama | Alasan Pemilihan |
| :--- | :--- | :--- |
| **Framework Mobile** | **Flutter** (Dart) | Performa *compiled* native 60-120fps, render UI sangat konsisten & halus untuk grafik/animasi, ukuran ringan, dukungan *background notification actions* sangat matang. |
| **Local Database (Offline-First)** | **Drift (SQLite)** | Query relasional cepat untuk laporan bulanan & agregasi over-budget, mendukung reactive streams (`Stream`) ke UI secara instan. |
| **Backend & Real-Time Sync** | **Supabase (Free Tier)** atau **Firebase Firestore + Auth (Spark Plan)** | **Opsi A (Firebase Spark):** Native offline persistence & real-time listener lintas anggota keluarga sangat mudah untuk mobile.<br>**Opsi B (Supabase + PowerSync/Custom Sync Queue):** Kontrol SQL penuh & gratis hingga skala ribuan keluarga. *(Detail perbandingan & pilihan final ditetapkan di PRD).* |
| **Local & Actionable Notifications** | **`flutter_local_notifications` + `timezone` + `workmanager`** | Mendukung action button langsung di tray notifikasi Android/iOS (`Input Nanti`, `Belum Ada Pembayaran`), deep-link tap (`Input Sekarang`), dan penjadwalan lokal tanpa internet. |

---

## 7. Metrik Keberhasilan (Success Metrics)

- **Kecepatan Input:** Rata-rata waktu dari membuka aplikasi (atau tap notifikasi) hingga transaksi tersimpan **≤ 5 detik**.
- **Keandalan Offline Sync:** **100%** transaksi yang dicatat saat offline berhasil tersinkron tanpa duplikasi atau kehilangan data saat online kembali.
- **Keterlibatan Tagihan:** **≥ 80%** notifikasi tagihan ditindaklanjuti lewat salah satu dari 3 aksi (Input Sekarang / Input Nanti / Belum Ada Pembayaran).
- **Retensi Mingguan:** Pengguna aktif mencatat minimal 4 hari/minggu terbantu oleh sistem achievement & pengingat empatik.
