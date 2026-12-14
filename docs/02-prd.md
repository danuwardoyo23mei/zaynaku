# Product Requirements Document (PRD): Zaynaku

> **Nama Produk:** Zaynaku (Perencanaan Keuangan Rumah Tangga)  
> **Versi Dokumen:** 1.0  
> **Platform Target:** Mobile (Android min SDK 24 / Android 7.0+ & iOS 14+)  
> **Arsitektur Inti:** Offline-First Local SQLite + Real-Time Household Sync (Gratis / Free-Tier Friendly)

---

## 1. Ringkasan Eksekutif & Batasan Ruang Lingkup (Scope)

### 1.1 Tujuan Sistem
Membangun aplikasi mobile keuangan rumah tangga yang menggabungkan:
1. **Perencanaan Anggaran Berbasis Prioritas** yang terhubung langsung dengan **Sumber Pemasukan Pasti & Tidak Pasti**.
2. **Notifikasi Tagihan Interaktif** (sekali, mingguan, bulanan) dengan tombol aksi langsung (`Input Nanti`, `Belum Ada Pembayaran`, dan `Input Sekarang`).
3. **Laporan Keuangan Bulanan Terintegrasi** yang langsung merefleksikan setiap input, tagihan tertunda, dan pos yang melebihi budget.
4. **Kolaborasi Real-Time Antar Anggota Keluarga** dengan **Mode Offline Penuh** yang otomatis tersinkronisasi saat online.
5. **Sistem Pencapaian (Achievement) & Pengingat Emosional** untuk menjaga konsistensi pencatatan.

### 1.2 Batasan MVP (Fase 1 - Rilis Awal) vs Fase Lanjutan
| Masuk MVP (Harus Ada di Rilis 1) | Fase Lanjutan (V2 / Post-MVP) |
| :--- | :--- |
| Multi-sumber pemasukan (Pasti vs Tidak Pasti: Estimasi & Realisasi) | OCR / Scan struk belanja otomatis dengan kamera |
| Budgeting 3 tingkat prioritas + alert batas aman & over-budget | Integrasi mutasi bank / e-wallet otomatis |
| Smart Bill Notification (1x, Mingguan, Bulanan) dengan 3 aksi langsung | Perencanaan investasi jangka panjang / KPR simulator |
| Input transaksi super cepat (< 5 detik) + Quick Add dari notifikasi | Multi-mata uang dengan kurs real-time |
| Laporan bulanan lengkap + export ringkasan PDF/teks | Widget home-screen interaktif |
| Kolaborasi real-time 1 Household Workspace (invite kode/link) | |
| Offline-first SQLite + Auto-Sync Queue saat online | |
| Achievement mingguan/bulanan + Notif Cantik & Notif Sedih | |

---

## 2. Arsitektur Pengguna & Kolaborasi Rumah Tangga

### 2.1 Autentikasi & Onboarding Cepat
- **Mode Mulai Instan:** Pengguna baru dapat masuk menggunakan Google Sign-In / Email Magic Link, **atau** mencoba *Local Guest Mode* terlebih dahulu lalu menghubungkannya ke akun cloud tanpa kehilangan data lokal.
- **Setup Rumah Tangga (Household Workspace):**
  - Pengguna membuat ruang keluarga (mis. *"Keluarga Danu"*) atau bergabung melalui **Kode Undangan 6 Digit / Deep-Link** dari pasangan.
  - Satu rumah tangga mendukung hingga beberapa anggota (fokus utama: 2–5 anggota keluarga).

### 2.2 Peran Anggota (Household Roles)
- **Owner / Pengelola Utama:** Mengatur batas budget, menambah/menghapus anggota, mengatur periode tutup buku bulanan, dan mengelola tagihan bersama.
- **Partner / Kolaborator:** Mencatat pemasukan/pengeluaran, menindaklanjuti notifikasi tagihan, melihat laporan bulanan real-time, serta menyesuaikan alokasi jika diizinkan.

### 2.3 Integrasi Real-Time Lintas Halaman & Perangkat
- Setiap perubahan pada salah satu modul langsung memicu pembaruan reaktif ke seluruh halaman melalui **Reactive Local Stream** dan disebarkan via **Realtime Sync**:
  - **Input Transaksi Pengeluaran** → langsung mengurangi sisa budget kategori terkait → memperbarui status tagihan (jika berasal dari tagihan) → memperbarui progres Achievement → memperbarui angka di Laporan Bulanan → muncul instan di layar pasangan.
  - **Klik "Belum Ada Pembayaran" di Notifikasi** → mengubah status tagihan periode berjalan → langsung muncul di bagian *"Tagihan Belum Ditunaikan"* pada Dashboard & Laporan → pasangan menerima sinkronisasi agar mengetahui tagihan belum dibayar.

---

## 3. Spesifikasi Fitur Fungsional (Functional Requirements)

### FR-1: Manajemen Multi-Sumber Pemasukan (Pasti vs Tidak Pasti)
1. **Klasifikasi Pemasukan:**
   - **`FIXED` (Pemasukan Pasti):** Gaji bulanan, tunjangan tetap, uang sewa pasif rutin. Memiliki jadwal penerimaan rutin (mis. setiap tanggal 25 atau tanggal 1).
   - **`VARIABLE` (Pemasukan Tidak Pasti):** Freelance, proyek sampingan, komisi, lembur, bonus, penjualan.
2. **Status Pemasukan:**
   - **`ESTIMATED` (Estimasi / Rencana):** Baru proyeksi atau target masuk (belum masuk rekening).
   - **`RECEIVED` (Terealisasi):** Uang sudah benar-benar diterima dan menambah saldo riil keluarga.
3. **Aturan Keamanan Anggaran (Safe Allocation Rule):**
   - Total anggaran **Prioritas 1** hanya boleh disandarkan pada **Pemasukan Pasti** (sistem memberi peringatan lembut jika total Budget Prioritas 1 > Total Pemasukan Pasti).
   - **Pemasukan Tidak Pasti** yang masih berstatus `ESTIMATED` **tidak otomatis dihitung sebagai saldo aman belanja**, sampai pengguna menekan *"Tandai Sudah Diterima"* (atau mencatat realisasi masuknya).
4. **Aksi Cepat:** Pengguna dapat mengonversi item `ESTIMATED` menjadi `RECEIVED` dalam 1 tap (beserta penyesuaian nominal riil jika berbeda dari estimasi).

### FR-2: Budgeting Berbasis Tingkatan Prioritas
1. **3 Tingkatan Prioritas Baku (dengan label yang dapat disesuaikan):**
   - **Prioritas 1 — Wajib / Primer (`P1`):** Kebutuhan hidup dasar & kewajiban rutin (Makan/Belanja Dapur, Listrik/Air/Internet, Cicilan/Kontrakan, Susu/Sekolah Anak, Transport Kerja).
   - **Prioritas 2 — Penting / Sekunder (`P2`):** Perlindungan & masa depan (Dana Darurat, Kesehatan/BPJS/Obat, Tabungan Pendidikan, Perawatan Rumah/Kendaraan).
   - **Prioritas 3 — Fleksibel / Tersier (`P3`):** Gaya hidup & keinginan (Jajan/Kopi, Hiburan/Liburan, Hobi, Belanja Non-Pokok).
2. **Waterfall Allocation Indicator:**
   - Saat menyusun budget bulanan, sistem menghitung otomatis:
     - `Total Pemasukan Pasti` → dikurangi `Total Budget P1` → sisa dialokasikan ke `Budget P2` → sisa + realisasi `Pemasukan Tambahan` dialokasikan ke `Budget P3`.
   - Menampilkan badge visual status kecukupan: **Aman**, **Ketat (>90% terserap)**, atau **Defisit Rencana**.
3. **Monitoring & Threshold Budget:**
   - **0% – 79%:** Indikator Hijau Lembut (Aman).
   - **80% – 100%:** Indikator Kuning/Amber Lembut (Peringatan Mendekati Batas).
   - **> 100%:** Indikator Terracotta/Rose Lembut (**Over-Budget** — otomatis tercatat di daftar *Pengeluaran Over-Budget* pada Laporan Bulanan).

### FR-3: Input Transaksi Super Cepat (< 5 Detik)
1. **Akses 1-Tap:** Tombol `+` utama (*Floating Action Button* di tengah bottom bar) selalu dapat dijangkau ibu jari dari halaman mana pun.
2. **Alur Input Minimalis:**
   - Pilih tipe (`Pengeluaran` default, `Pemasukan`, `Pindah Dana`).
   - Masukkan nominal dengan **Custom Numeric Keypad** besar + tombol cepat (`+50rb`, `+100rb`, `000`).
   - Pilih Kategori Budget (diurutkan otomatis berdasarkan frekuensi & tingkat prioritas P1 → P2 → P3).
   - Catatan singkat opsional + tanggal (default: *Hari Ini & Sekarang*).
   - Tombol **Simpan** → langsung tersimpan ke SQLite lokal (< 50ms) dengan haptic feedback halus.
3. **Pre-Filled Quick Input:** Jika dibuka dari tap notifikasi tagihan, nominal estimasi, kategori, dan nama tagihan sudah terisi otomatis; pengguna cukup verifikasi nominal riil dan tap **Konfirmasi Bayar**.

### FR-4: Smart Bill Notifications & Actionable Triggers (Fitur Unggulan)
1. **Konfigurasi Jadwal Tagihan:**
   - **Nama Tagihan & Nominal Estimasi** (bisa tetap atau perkiraan, mis. Listrik Rp350.000).
   - **Kaitkan ke Kategori Prioritas** (umumnya Prioritas 1 atau 2).
   - **Frekuensi Jadwal:**
     - `ONCE` (Sekali Aktif): Pada tanggal & jam spesifik.
     - `WEEKLY` (Berulang Mingguan): Pilih hari (Senin–Minggu) & jam pengingat.
     - `MONTHLY` (Berulang Bulanan): Pilih tanggal (1–31) & jam pengingat. *Edge case:* Jika memilih tanggal 31 pada bulan dengan 28/29/30 hari, otomatis jatuh pada hari terakhir bulan tersebut.
   - **Pengingat Awal (Pre-Reminder Opsional):** H-1 atau pada hari H jam yang dipilih.
2. **Anatomi Notifikasi Interaktif:**
   - **Judul & Isi:** Informatif & ringkas, misal: *"Tagihan Jatuh Tempo: Listrik Rumah • Estimasi Rp350.000 (Prioritas 1)"*.
   - **Tap Area Utama Notifikasi (`Input Sekarang`):** Membuka aplikasi langsung ke halaman/sheet **Quick Input Tagihan** (`pre-filled`). Setelah disimpan:
     - Membuat record `Transaction`.
     - Mengubah `BillInstance.status = 'PAID'`.
     - Membatalkan jadwal snooze tersisa untuk periode tersebut.
     - Memperbarui UI pasangan via sync agar tidak muncul lagi sebagai tagihan tertunda.
   - **Tombol Aksi 1 — `Input Nanti`:**
     - Berjalan di *background isolate / broadcast receiver* tanpa harus membuka UI aplikasi penuh.
     - Menjadwalkan notifikasi ulang otomatis (default **+2 jam**, bisa diatur user: 1 jam / 3 jam / besok pagi jam 08:00).
     - Status `BillInstance` tetap `REMINDED` / `SNOOZED`.
   - **Tombol Aksi 2 — `Belum Ada Pembayaran`:**
     - Berjalan di *background isolate / broadcast receiver* tanpa harus membuka UI aplikasi penuh.
     - Mengubah status `BillInstance.status = 'UNPAID_PENDING'`.
     - Memasukkan tagihan ini secara otomatis ke daftar **"Tagihan Belum Ditunaikan"** di Dashboard & Laporan Keuangan Bulanan.
     - Masuk ke `SyncQueue` untuk langsung disinkronkan ke pasangan saat online.
     - Tetap menyediakan opsi pengingat ulang esok hari (maksimal 1x/hari atau sesuai setting) hingga pengguna melunasinya lewat aplikasi.

### FR-5: Laporan Keuangan Bulanan Terintegrasi
Halaman Laporan Bulanan menyajikan data real-time untuk periode bulan berjalan maupun histori bulan-bulan sebelumnya:
1. **Ringkasan Eksekutif Cashflow:**
   - **Total Pemasukan Terealisasi** (breakdown: *Pemasukan Pasti* vs *Pemasukan Tambahan/Tidak Pasti*) + Info *Estimasi Pemasukan Tambahan yang Belum Masuk*.
   - **Total Pengeluaran Terealisasi** vs **Total Anggaran yang Direncanakan**.
   - **Sisa Dana Bersih (*Net Cashflow*)** & **Sisa Dana Aman (*Safe-to-Spend*)**.
2. **Bagian Khusus: Tagihan Belum Ditunaikan:**
   - Menampilkan jumlah item & total nominal seluruh `BillInstance` berstatus `UNPAID_PENDING` atau melewati jatuh tempo (`OVERDUE`).
   - Setiap item memiliki tombol cepat **"Bayar & Input Sekarang"** langsung dari laporan.
3. **Bagian Khusus: Pengeluaran Over-Budget:**
   - Menampilkan seluruh kategori yang realisasinya melebihi anggaran (`actual > budgeted`), diurutkan dari selisih pembengkakan terbesar.
   - Menampilkan: Nama Kategori, Tingkat Prioritas (P1/P2/P3), Batas Budget, Realisasi, Selisih (`+Rp...`), dan Persentase (`+18%`).
4. **Analisis Per Tingkatan Prioritas:**
   - Diagram batang proporsional / progress card membandingkan Budget vs Realisasi untuk **Prioritas 1**, **Prioritas 2**, dan **Prioritas 3**.
5. **Ringkasan Siap Bagikan:**
   - Export ke **PDF Rapi** atau **Ringkasan Teks WhatsApp** untuk evaluasi keuangan bulanan bersama pasangan.

### FR-6: Target Achievement Mingguan & Bulanan + Notifikasi Emosional
1. **Sistem Target Achievement:**
   - **Target Mingguan:**
     - *Disiplin Catat Mingguan:* Mencatat transaksi atau konfirmasi "Nihil Pengeluaran Hari Ini" minimal 5 dari 7 hari dalam seminggu.
     - *Minggu Zero Tunggakan:* Seluruh tagihan jatuh tempo minggu ini ditindaklanjuti tepat waktu.
   - **Target Bulanan:**
     - *Penjaga Prioritas 1:* Pengeluaran Prioritas 1 tidak melebihi batas anggaran di akhir bulan.
     - *Keluarga Sehat Finansial:* Total pengeluaran ≤ total pemasukan terealisasi (surplus positif) & target tabungan Prioritas 2 tercapai.
2. **Notifikasi Cantik (Celebration Notification & In-App Reward):**
   - Terpicu saat user mencapai *streak* mingguan (mis. 7 hari beruntun), menyelesaikan target mingguan, atau menutup bulan tanpa over-budget pada Prioritas 1.
   - **Tampilan:** Copywriting hangat dan apresiatif (mis. *"Hebat! 7 hari disiplin mencatat keuangan keluarga ✨ Anggaran Prioritas 1 masih sangat aman!"*), ikon/ilustrasi badge cantik di notifikasi, dan animasi perayaan lembut saat dibuka.
3. **Notifikasi Sedih (Gentle Sad Reminder):**
   - Terpicu oleh local background scheduler apabila tidak ada aktivitas pencatatan transaksi/update status selama ambang waktu tertentu (default: **2 hari tidak aktif** → pengingat lembut; **4 hari tidak aktif** → notifikasi sedih).
   - **Aturan Anti-Spam:** Maksimal 1x per 48 jam, menghormati *Quiet Hours* (tidak berbunyi jam 21:30–07:30), dan memiliki tombol langsung *"Catat Sekarang"* atau *"Hari Ini Tidak Ada Pengeluaran"* (agar streak tetap aman tanpa belanja!).
   - **Tampilan:** Karakter maskot sedih yang ramah dan empatik (mis. *"Zaynaku kangen nih... Sudah 3 hari belum ada catatan. Yuk update sebentar biar laporan bulan ini tetap akurat 🥺"*).

### FR-7: Offline-First & Real-Time Sync Engine
1. **Local Database sebagai Single Source of Truth:**
   - Seluruh halaman membaca dan menulis ke **SQLite lokal (Drift)** terlebih dahulu.
   - Tidak ada spinner loading jaringan saat membuka aplikasi, berpindah tab, melihat laporan, atau menyimpan transaksi.
2. **Mekanisme Sync Queue (Outbox Pattern):**
   - Setiap operasi tulis (`CREATE`, `UPDATE`, `DELETE`) mencatat log mutasi di tabel `sync_outbox` dengan `mutation_id` (UUID v4), `entity_type`, `entity_id`, `payload_json`, dan `updated_at_client`.
   - Saat koneksi internet tersedia, worker mengirim batch mutasi secara berurutan (FIFO) dengan idempotensi di server sehingga retry tidak menimbulkan data ganda.
3. **Resolusi Konflik Multi-Perangkat (Kolaborasi Pasangan):**
   - **Transaksi (`transactions`):** Bersifat *append-only* dengan UUID unik dari klien — dua pasangan yang mencatat belanja bersamaan saat sama-sama offline tidak akan saling menimpa.
   - **Tagihan (`bill_instances`):** Jika pasangan A membayar saat offline dan pasangan B menandai `UNPAID_PENDING` saat offline, status `PAID` (disertai `linked_transaction_id`) memiliki prioritas lebih tinggi daripada `UNPAID_PENDING` / `SNOOZED`, dan jika ada 2 transaksi pembayaran untuk 1 `bill_instance` yang sama, sistem memberi notifikasi *Duplicate Bill Payment Alert* agar salah satu bisa direkonsiliasi.
   - **Budget & Pengaturan (`budget_categories`):** Menggunakan *Last-Write-Wins (LWW)* berbasis timestamp sinkronisasi dengan log riwayat singkat.
4. **Indikator Status Sinkronisasi:**
   - Ikon status kecil dan tidak mengganggu di header: **Tersinkron (Hijau lembut)**, **Menyinkronkan... (Animasi halus)**, atau **Mode Offline — X perubahan menunggu (Abu/Amber lembut)**.

---

## 4. Desain UI/UX & Kenyamanan Mata (*Eye-Comfort Finance UI*)

Karena pengelolaan keuangan rumah tangga menuntut ketelitian tinggi, antarmuka dirancang khusus untuk meminimalkan kelelahan mata (*eye strain*) dan kesalahan baca angka:

### 4.1 Sistem Warna Lembut (*Eye-Comfort Palette*)
- **Light Mode (Warm Paper / Alabaster):**
  - Background Utama: `#F7F8F5` (Warm Off-White lembut, menghindari `#FFFFFF` murni yang menyilaukan)
  - Surface / Card: `#FFFFFF` dengan border halus `#E4E8E1`
  - Teks Utama: `#1E2923` (Deep Slate Forest, kontras nyaman bukan hitam pekat)
  - Aksen Utama: `#2E6F5E` (Calm Sage Emerald — menenangkan & identik dengan kesehatan finansial)
  - Status Peringatan / Over-Budget: `#C86D51` (Warm Terracotta — jelas terbaca tanpa merah neon menusuk)
  - Status Prioritas 1 / 2 / 3: `#2E6F5E` / `#4A7C9B` / `#8A79A8` (warna pastel-muted yang harmonis)
- **Dark Mode (OLED-Friendly Soft Slate):**
  - Background Utama: `#121715` (Deep Charcoal-Sage, menghindari `#000000` kontras ekstrem)
  - Surface / Card: `#1B221F` dengan border `#2A3430`
  - Teks Utama: `#E6ECE8` (Soft Chalk)

### 4.2 Tipografi Angka & Keterbacaan
- **Font:** `Plus Jakarta Sans` atau `Inter` dengan fitur OpenType **`fontFeatures: [FontFeature.tabularFigures()]`** pada seluruh nominal uang, persentase, dan tanggal agar kolom angka sejajar presisi.
- **Format Nominal Konsisten:** Pemisah ribuan titik (`Rp1.250.000`), selisih positif/negatif diberi prefix eksplisit (`+Rp` / `-Rp`) serta ikon penunjuk agar tetap ramah bagi penyandang buta warna.

### 4.3 Struktur Navigasi (5 Titik Utama yang Intuitif)
1. **Tab 1 — Beranda (Ringkasan & Quick Status):** Saldo aman hari ini, ringkasan pemasukan pasti vs tambahan, progres Prioritas 1-2-3, tagihan jatuh tempo terdekat, dan status streak mingguan.
2. **Tab 2 — Anggaran & Pemasukan:** Pengaturan sumber pemasukan (Pasti/Tidak Pasti + realisasi), pos budget per tingkat prioritas, dan simulasi kecukupan dana.
3. **Tombol Tengah (`+`) — Quick Input:** Sheet/modal input transaksi super cepat (< 5 detik) + opsi *"Tidak Ada Pengeluaran Hari Ini"*.
4. **Tab 3 — Tagihan & Notifikasi:** Daftar tagihan aktif (1x, mingguan, bulanan), status periode berjalan, riwayat snooze/belum bayar, dan pengaturan pengingat.
5. **Tab 4 — Laporan & Target:** Laporan keuangan bulanan terintegrasi (Pemasukan, Pengeluaran, Tagihan Belum Ditunaikan, Over-Budget) + halaman Achievement & Badge.

---

## 5. Model Data Inti (Logical Data Schema)

| Tabel / Entitas | Kolom Kunci & Deskripsi |
| :--- | :--- |
| `households` | `id (UUID)`, `name`, `invite_code`, `month_start_day` (default 1, bisa diset tgl gajian mis. 25), `created_at` |
| `household_members` | `id`, `household_id`, `user_id`, `display_name`, `role (OWNER/PARTNER)`, `joined_at` |
| `income_sources` | `id`, `household_id`, `name`, `type (FIXED/VARIABLE)`, `recurrence (MONTHLY/WEEKLY/ONCE)`, `estimated_amount`, `created_at`, `updated_at` |
| `income_entries` | `id`, `household_id`, `source_id`, `period_month (YYYY-MM)`, `status (ESTIMATED/RECEIVED)`, `amount`, `received_at`, `created_by`, `updated_at` |
| `budget_categories` | `id`, `household_id`, `name`, `priority (1/2/3)`, `monthly_limit`, `icon_key`, `is_active`, `sort_order`, `updated_at` |
| `transactions` | `id (UUID)`, `household_id`, `category_id (nullable)`, `bill_instance_id (nullable)`, `type (EXPENSE/INCOME/TRANSFER)`, `amount`, `note`, `occurred_at`, `created_by`, `updated_at`, `deleted_at (soft delete)` |
| `bill_templates` | `id`, `household_id`, `title`, `estimated_amount`, `category_id`, `schedule_type (ONCE/WEEKLY/MONTHLY)`, `due_day`, `due_weekday`, `due_date`, `reminder_time (HH:mm)`, `is_active`, `updated_at` |
| `bill_instances` | `id`, `household_id`, `template_id`, `period_key`, `due_at`, `status (UPCOMING/REMINDED/SNOOZED/UNPAID_PENDING/PAID)`, `snoozed_until`, `paid_transaction_id`, `updated_by`, `updated_at` |
| `achievements` | `id`, `household_id`, `user_id`, `period_type (WEEKLY/MONTHLY)`, `period_key`, `code`, `status (IN_PROGRESS/ACHIEVED/MISSED)`, `progress_value`, `target_value`, `achieved_at` |
| `sync_outbox` | `local_seq`, `mutation_id (UUID)`, `entity_type`, `entity_id`, `operation (UPSERT/DELETE)`, `payload_json`, `retry_count`, `created_at` |

---

## 6. Kebutuhan Non-Fungsional (NFR) & Strategi Biaya Nol (Gratis)

| Aspek | Target Spesifikasi |
| :--- | :--- |
| **Performa Startup & UI** | Cold start ke Beranda ≤ 1.5 detik; animasi stabil 60fps; query laporan bulanan di SQLite lokal ≤ 100ms untuk 10.000+ transaksi. |
| **Keandalan Notifikasi** | Menggunakan `ExactAlarm` / `AndroidScheduleMode` + `WorkManager` / `UNUserNotificationCenter` agar notifikasi tepat waktu walau aplikasi ditutup (*terminated*). |
| **Arsitektur Gratis (Zero-Cost)** | **Backend:** Supabase Free Tier (500MB PostgreSQL, 50K MAU, Realtime WebSocket) atau Firebase Spark Plan. Karena seluruh bacaan UI & kalkulasi laporan dilakukan di **SQLite lokal**, bandwidth & kuota server hanya dipakai saat mengirim/menerima perubahan delta (hemat > 95% kuota server). |
| **Keamanan & Privasi** | Row Level Security (RLS) di Postgres / Security Rules di Firestore memastikan data hanya dapat diakses oleh `user_id` yang terdaftar di `household_members`. Kunci PIN / Biometrik opsional di sisi lokal. |

---

## 7. Keputusan Arsitektur Teknis Final (Recommended Stack)

1. **Mobile App:** **Flutter** (Dart) dengan state management **Riverpod** (dukungan reactive streams yang sangat bersih untuk arsitektur offline-first).
2. **Local Storage:** **Drift (SQLite)** + **SQLite3 Flutter Libs** (migrasi skema aman, tipe data kuat, query agregasi cepat untuk laporan bulanan).
3. **Cloud Sync & Auth:** **Supabase (PostgreSQL + Auth + Realtime)** *Free Tier* (alasan utama: skema relasional laporan bulanan & join antar tabel `income`–`budget`–`bill_instances`–`transactions` jauh lebih presisi dan bebas risiko pembengkakan limit pembacaan harian seperti NoSQL).
4. **Actionable Notifications & Background Tasks:** **`flutter_local_notifications`** (dengan `onDidReceiveBackgroundNotificationResponse` top-level callback untuk tombol `Input Nanti` dan `Belum Ada Pembayaran` saat app tertutup) + **`workmanager`** untuk pengecekan inactivity (*Notif Sedih*) dan evaluasi target (*Notif Cantik*).
