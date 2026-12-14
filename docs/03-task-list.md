# Daftar Task Eksekusi (Actionable Backlog): Zaynaku

> **Panduan Eksekusi:** Task diurutkan secara sekuensial berdasarkan dependensi teknis agar tingkat keberhasilan sistem maksimal. Setiap task memiliki **Output Teknis** dan **Acceptance Criteria (DoD)** yang terukur sehingga bisa langsung dikerjakan satu per satu.

---

## Ringkasan Fase Pengerjaan

| Fase | Fokus Utama | Estimasi Output |
| :--- | :--- | :--- |
| **Fase 0** | Setup Proyek, Design System Eye-Comfort, & Fondasi Arsitektur | Repo Flutter siap jalan, tema Light/Dark, navigasi dasar |
| **Fase 1** | Local-First Database (Drift) & Engine Sync Offline-Online | Skema SQLite, Outbox Sync Queue, Auth & Household Workspace |
| **Fase 2** | Modul Pemasukan (Pasti/Tidak Pasti), Budgeting Prioritas, & Quick Input | Input < 5 detik, Waterfall Budget, Real-time update lintas halaman |
| **Fase 3** | Smart Bill Notifications & Actionable Triggers (Fitur Unggulan) | Jadwal 1x/Mingguan/Bulanan, tombol `Input Nanti`, `Belum Ada Pembayaran`, & tap `Input Sekarang` |
| **Fase 4** | Laporan Keuangan Bulanan Terintegrasi & Export | Ringkasan cashflow, Tagihan Belum Ditunaikan, Over-Budget, Export PDF/Teks |
| **Fase 5** | Achievement Mingguan/Bulanan & Notifikasi Emosional (Cantik/Sedih) | Gamifikasi streak, background inactivity check, notif cantik & sedih |
| **Fase 6** | QA Hardening, Uji Konflik Offline-Kolaborasi, & Rilis | Automated tests, uji 2 perangkat real-time, optimasi cold-start & build APK/IPA |

---

## Fase 0: Setup Proyek & Eye-Comfort Design System

### `TASK-001` — Inisialisasi Proyek Flutter & Struktur Clean Feature-First
- **Dependensi:** -
- **Detail Pekerjaan:**
  - Buat proyek Flutter (`zaynaku`) dengan struktur folder berbasis fitur (`core/`, `features/auth_household/`, `features/income/`, `features/budget/`, `features/transactions/`, `features/bills/`, `features/reports/`, `features/achievements/`).
  - Setup package inti di `pubspec.yaml`: `flutter_riverpod`, `go_router`, `drift`, `sqlite3_flutter_libs`, `supabase_flutter`, `flutter_local_notifications`, `timezone`, `workmanager`, `uuid`, `intl`, `connectivity_plus`.
  - Konfigurasi lint ketat (`flutter_lints`) dan environment variables (`--dart-define`) agar API keys tidak pernah di-hardcode.
- **Acceptance Criteria (DoD):**
  - `flutter analyze` bebas error/warning.
  - Aplikasi berjalan di emulator Android & iOS dengan splash/shell awal.

### `TASK-002` — Implementasi Eye-Comfort Design System & Komponen Dasar
- **Dependensi:** `TASK-001`
- **Detail Pekerjaan:**
  - Implementasikan palet warna *Eye-Comfort* Light Mode (`#F7F8F5` bg, `#2E6F5E` primary sage, `#C86D51` soft terracotta) dan Dark Mode (`#121715` bg, `#1B221F` surface).
  - Konfigurasi tipografi `Plus Jakarta Sans` / `Inter` dengan helper widget `MoneyText` yang menerapkan `FontFeature.tabularFigures()` dan format `Rp` Indonesia presisi.
  - Buat komponen UI reusable: `PriorityBadge` (`P1 Wajib`, `P2 Penting`, `P3 Fleksibel`), `BudgetProgressBar` (aman/warning/over-budget), `SyncStatusChip`, dan *App Shell* dengan 4 tab bawah + tombol tengah `+` (*Quick Input*).
- **Acceptance Criteria (DoD):**
  - Seluruh angka uang di layar sejajar kolomnya (*tabular*) dan kontras memenuhi WCAG AA di Light & Dark Mode.
  - Navigasi 4 tab + FAB `+` berfungsi lancar 60fps.

---

## Fase 1: Offline-First Database & Kolaborasi Real-Time

### `TASK-003` — Desain & Implementasi Skema Database Lokal (Drift / SQLite)
- **Dependensi:** `TASK-001`
- **Detail Pekerjaan:**
  - Definisikan seluruh tabel di Drift: `households`, `household_members`, `income_sources`, `income_entries`, `budget_categories`, `transactions`, `bill_templates`, `bill_instances`, `achievements`, dan `sync_outbox`.
  - Tambahkan *database index* pada `transactions(household_id, occurred_at)`, `bill_instances(household_id, status, due_at)`, dan `income_entries(household_id, period_month)` agar query laporan < 50ms.
  - Buat DAO (*Data Access Objects*) dengan `watch*()` reactive `Stream` untuk setiap domain.
- **Acceptance Criteria (DoD):**
  - Code generation Drift (`build_runner`) sukses tanpa error.
  - Unit test CRUD & reactive stream pada SQLite berjalan 100% pass.

### `TASK-004` — Setup Backend Supabase (PostgreSQL + RLS + Realtime)
- **Dependensi:** `TASK-003`
- **Detail Pekerjaan:**
  - Buat skema SQL migrasi di Supabase yang identik dengan entitas sinkronisasi lokal.
  - Terapkan **Row Level Security (RLS)** pada seluruh tabel sehingga pengguna hanya bisa membaca/menulis data milik `household_id` tempat ia terdaftar di `household_members`.
  - Buat RPC / database constraint idempotensi menggunakan `mutation_id` (UUID) agar retry dari offline queue tidak menciptakan duplikat.
  - Aktifkan Supabase Realtime pada tabel `transactions`, `bill_instances`, `budget_categories`, `income_entries`, dan `household_members`.
- **Acceptance Criteria (DoD):**
  - Uji akses lintas rumah tangga ditolak oleh RLS (403/empty).
  - Insert mutasi dengan `mutation_id` sama 2x hanya menghasilkan 1 baris data.

### `TASK-005` — Engine Offline-First Outbox Sync & Conflict Resolution
- **Dependensi:** `TASK-003`, `TASK-004`
- **Detail Pekerjaan:**
  - Implementasikan `SyncRepository` yang mencatat setiap mutasi lokal ke tabel `sync_outbox` di dalam transaksi SQLite yang sama (*atomic local write*).
  - Buat `SyncWorker` yang otomatis terpicu saat aplikasi online (`connectivity_plus`) atau saat ada perubahan baru, mengirim batch outbox secara FIFO dengan *exponential backoff*.
  - Implementasikan *Realtime Subscriber* yang menerima event perubahan dari anggota keluarga lain, melakukan *conflict resolution* (`PAID` menang atas `UNPAID_PENDING` pada `bill_instances`, *append-only* pada `transactions`, LWW pada `budget_categories`), lalu memperbarui SQLite lokal sehingga UI otomatis ter-refresh.
- **Acceptance Criteria (DoD):**
  - Matikan internet -> buat 5 transaksi & ubah 1 tagihan -> nyalakan internet -> semua 6 mutasi masuk ke Supabase dan muncul di perangkat pasangan dalam ≤ 3 detik tanpa duplikasi.

### `TASK-006` — Autentikasi, Local Guest Mode, & Undangan Rumah Tangga
- **Dependensi:** `TASK-004`, `TASK-005`
- **Detail Pekerjaan:**
  - Buat alur login (Google Sign-In / Email OTP) + opsi *"Mulai Langsung Offline (Guest)"* yang dapat di-upgrade ke akun cloud kapan saja dengan migrasi `household_id` lokal.
  - Buat fitur **Buat Ruang Keluarga** & **Gabung via Kode 6-Digit / Link Undangan** beserta daftar anggota di pengaturan.
- **Acceptance Criteria (DoD):**
  - Pengguna Guest yang sudah menginput data tetap menyimpan seluruh datanya setelah menghubungkan akun Google & mengundang pasangan.

---

## Fase 2: Modul Pemasukan, Budgeting Prioritas, & Quick Input

### `TASK-007` — Modul Multi-Sumber Pemasukan (Pasti vs Tidak Pasti)
- **Dependensi:** `TASK-003`, `TASK-005`
- **Detail Pekerjaan:**
  - Buat UI & logika manajemen sumber pemasukan: klasifikasi `FIXED` (Gaji/Tunjangan) dan `VARIABLE` (Freelance/Sampingan/Bonus).
  - Buat tampilan bulanan yang memisahkan nominal **Estimasi (Belum Masuk)** dan **Terealisasi (Sudah Masuk)** beserta tombol 1-tap **"Tandai Sudah Diterima"** (dengan input penyesuaian nominal riil).
  - Buat generator otomatis entry pemasukan rutin `FIXED` setiap pergantian periode bulan (berdasarkan `month_start_day` keluarga).
- **Acceptance Criteria (DoD):**
  - Total *Saldo Aman* hanya menghitung pemasukan berstatus `RECEIVED`, sedangkan pemasukan `ESTIMATED` tampil terpisah sebagai proyeksi.

### `TASK-008` — Modul Budgeting Berbasis Tingkatan Prioritas (P1, P2, P3)
- **Dependensi:** `TASK-007`
- **Detail Pekerjaan:**
  - Buat UI penyusunan pos anggaran yang dikelompokkan ke **Prioritas 1 (Wajib)**, **Prioritas 2 (Penting)**, dan **Prioritas 3 (Fleksibel)** lengkap dengan template kategori awal rumah tangga Indonesia (Dapur, Listrik/Air, Cicilan, Susu/Sekolah, Dana Darurat, Jajan, dll.).
  - Implementasikan **Waterfall Coverage Calculator**: menghitung apakah `Total Pemasukan Pasti` cukup meng-cover `Total Budget P1`, lalu sisa untuk `P2` dan `P3`, serta menampilkan peringatan lembut jika `Budget P1 > Pemasukan Pasti`.
  - Implementasikan progress bar real-time per kategori (hijau `<80%`, amber `80-100%`, terracotta `>100%` Over-Budget).
- **Acceptance Criteria (DoD):**
  - Perubahan limit budget atau masuknya transaksi pengeluaran langsung mengubah persentase & status over-budget secara real-time di semua tab.

### `TASK-009` — Layar Quick Input Transaksi Super Cepat (< 5 Detik)
- **Dependensi:** `TASK-008`
- **Detail Pekerjaan:**
  - Bangun *Bottom Sheet* / layar Quick Input yang dipicu oleh tombol `+` tengah:
    - Custom Numpad ergonomis di area bawah (dengan tombol cepat `+10rb`, `+50rb`, `+100rb`).
    - Selector kategori yang diurutkan otomatis (paling sering dipakai & prioritas P1→P3).
    - Mode pre-fill parameter opsional (`billInstanceId`, `defaultAmount`, `defaultCategoryId`, `defaultNote`).
  - Tambahkan aksi cepat **"Nihil Pengeluaran Hari Ini"** untuk menjaga streak pencatatan di hari tanpa transaksi.
- **Acceptance Criteria (DoD):**
  - Dari tap tombol `+` hingga transaksi tersimpan di SQLite membutuhkan ≤ 3 ketukan (setelah nominal) dan durasi tulis lokal < 50ms.

---

## Fase 3: Smart Bill Notifications & Actionable Triggers (Fitur Unggulan)

### `TASK-010` — CRUD Tagihan & Generator Jadwal (Sekali, Mingguan, Bulanan)
- **Dependensi:** `TASK-003`, `TASK-008`
- **Detail Pekerjaan:**
  - Buat UI pembuatan & edit `bill_templates` dengan pilihan jadwal:
    - `ONCE` (Sekali aktif — tanggal & jam).
    - `WEEKLY` (Berulang mingguan — hari & jam).
    - `MONTHLY` (Berulang bulanan — tanggal 1-31 & jam, dengan *clamp* otomatis ke tanggal terakhir di bulan pendek seperti Februari).
  - Buat `BillInstanceGenerator` yang menghasilkan `bill_instances` untuk periode berjalan & periode berikutnya, serta melakukan sinkronisasi ulang penjadwalan notifikasi lokal setiap kali data tagihan berubah (termasuk saat menerima sync dari pasangan).
- **Acceptance Criteria (DoD):**
  - Tagihan tanggal 31 otomatis jatuh pada 28/29 Feb pada bulan Februari.
  - Saat pasangan A menandai tagihan lunas, perangkat pasangan B otomatis membatalkan notifikasi lokal untuk `bill_instance` tersebut.

### `TASK-011` — Implementasi Actionable Local Notifications (Android & iOS)
- **Dependensi:** `TASK-009`, `TASK-010`
- **Detail Pekerjaan:**
  - Konfigurasikan `flutter_local_notifications` dengan *Notification Channel* khusus tagihan & kategori aksi (`BILL_ACTION_CATEGORY`).
  - Tambahkan 2 action buttons langsung pada notifikasi:
    1. **`action_snooze` ("Input Nanti"):** Ditangani oleh top-level `@pragma('vm:entry-point')` background callback → update `BillInstance.status = 'SNOOZED'`, simpan `snoozed_until = now + 2 jam`, jadwalkan notifikasi ulang lokal tanpa membuka app.
    2. **`action_unpaid` ("Belum Ada Pembayaran"):** Ditangani oleh background callback → update `BillInstance.status = 'UNPAID_PENDING'` di SQLite + tulis mutasi ke `sync_outbox` → jadwalkan pengingat ulang besok hari + tampilkan ringkasan status di daftar *Tagihan Belum Ditunaikan*.
  - Tambahkan handler **Tap Body Notifikasi (`Input Sekarang`)**: Deep-link ke rute `/quick-input?billInstanceId=<id>` baik saat app *foreground*, *background*, maupun *terminated* (`getNotificationAppLaunchDetails`).
  - Saat transaksi dari tagihan disimpan, otomatis set `BillInstance.status = 'PAID'`, tautkan `paid_transaction_id`, dan jika `WEEKLY`/`MONTHLY`, pastikan `BillInstance` periode berikutnya sudah terjadwal.
- **Acceptance Criteria (DoD):**
  - Uji pada perangkat Android fisik (status app *killed/terminated*):
    - Klik `"Input Nanti"` → notifikasi hilang & muncul lagi sesuai durasi snooze tanpa membuka app.
    - Klik `"Belum Ada Pembayaran"` → saat app dibuka, tagihan langsung berstatus *Belum Ditunaikan* di Dashboard & Laporan serta tersinkron ke pasangan.
    - Klik notifikasi utama → langsung terbuka *Quick Input* terisi nominal & kategori tagihan.

---

## Fase 4: Laporan Keuangan Bulanan Terintegrasi & Export

### `TASK-012` — Query Agregasi Laporan Bulanan & Halaman Laporan
- **Dependensi:** `TASK-007`, `TASK-008`, `TASK-011`
- **Detail Pekerjaan:**
  - Buat `MonthlyReportRepository` yang menghitung secara reaktif dari SQLite untuk bulan terpilih (`YYYY-MM`):
    1. **Ringkasan Pemasukan:** Total Terealisasi (`FIXED` vs `VARIABLE`) dan Total Estimasi yang belum masuk.
    2. **Ringkasan Pengeluaran:** Total Pengeluaran vs Total Anggaran, plus *Net Cashflow* & *Safe-to-Spend*.
    3. **Daftar Tagihan Belum Ditunaikan:** Seluruh `bill_instances` berstatus `UNPAID_PENDING` atau lewat jatuh tempo (`due_at < now && status != 'PAID'`), lengkap dengan total nominal tunggakan & tombol aksi *"Input Bayar"*.
    4. **Daftar Pengeluaran Over-Budget:** Seluruh kategori dengan `actual > monthly_limit`, menampilkan tingkat prioritas, nominal budget, realisasi, selisih nominal, dan persentase pembengkakan.
    5. **Breakdown Per Tingkatan Prioritas (P1, P2, P3):** Visualisasi bar proporsional yang nyaman di mata.
  - Buat pemilih bulan (*Month Switcher*) untuk melihat perbandingan antar bulan.
- **Acceptance Criteria (DoD):**
  - Seluruh angka di halaman laporan berubah otomatis dalam < 100ms setiap kali ada transaksi baru, perubahan budget, atau perubahan status tagihan (baik lokal maupun dari pasangan).

### `TASK-013` — Fitur Share & Export Laporan Bulanan (Teks Rapi & PDF)
- **Dependensi:** `TASK-012`
- **Detail Pekerjaan:**
  - Tambahkan generator ringkasan teks terformat rapi (siap kirim ke WhatsApp pasangan) memuat poin: Pemasukan, Pengeluaran, Tagihan Belum Ditunaikan, dan Pos Over-Budget.
  - Tambahkan export **PDF Laporan Bulanan** offline menggunakan package `pdf` dengan tata letak bersih dan tipografi *tabular*.
- **Acceptance Criteria (DoD):**
  - PDF dapat dibuat saat offline dan dibagikan via share sheet OS dengan angka yang 100% cocok dengan layar Laporan.

---

## Fase 5: Achievement Mingguan/Bulanan & Notifikasi Emosional

### `TASK-014` — Engine Target Achievement Mingguan & Bulanan
- **Dependensi:** `TASK-009`, `TASK-011`, `TASK-012`
- **Detail Pekerjaan:**
  - Implementasikan `AchievementEngine` untuk mengevaluasi target:
    - **Mingguan:** *Streak Catat Harian / Nihil Pengeluaran* (target min 5/7 hari), *Minggu Disiplin Tagihan* (0 tagihan terabaikan).
    - **Bulanan:** *Penjaga Prioritas 1* (0 over-budget di P1), *Cashflow Positif* (pengeluaran ≤ pemasukan terealisasi).
  - Buat UI kartu pencapaian di Beranda & halaman koleksi Badge di Tab Laporan/Target.
- **Acceptance Criteria (DoD):**
  - Progres mingguan dan bulanan ter-update otomatis setiap kali pengguna mencatat transaksi atau menekan *"Nihil Pengeluaran Hari Ini"*.

### `TASK-015` — Notifikasi Cantik (Celebration) & Notifikasi Sedih (Inactivity)
- **Dependensi:** `TASK-014`
- **Detail Pekerjaan:**
  - **Notifikasi Cantik:** Terpicu saat target mingguan/bulanan terpenuhi atau *streak* 7 hari tercapai → mengirim notifikasi lokal dengan gaya ceria & memicu dialog perayaan ringan (*confetti* lembut) saat dibuka.
  - **Notifikasi Sedih:** Daftarkan tugas periodik via `workmanager` (1x sehari di luar *Quiet Hours* 21:30–07:30) untuk mengecek `last_activity_at` (transaksi/konfirmasi nihil terakhir):
    - Jika tidak ada aktivitas **≥ 2 hari** (level ringan) atau **≥ 4 hari** (level sedih), kirim notifikasi empatik dengan tombol cepat *"Catat Sekarang"* dan *"Hari Ini Nihil Pengeluaran"*.
    - Terapkan cooldown minimal 48 jam antar notifikasi sedih agar tidak mengganggu pengguna.
  - Buat pengaturan preferensi notifikasi (toggle notif motivasi/sedih & atur *Quiet Hours*).
- **Acceptance Criteria (DoD):**
  - Simulasi waktu tidak aktif ≥ 3 hari memicu notifikasi sedih di luar *Quiet Hours*, dan tombol *"Hari Ini Nihil Pengeluaran"* langsung memperbarui aktivitas tanpa membuka layar penuh.

---

## Fase 6: Hardening, Pengujian Offline-Kolaborasi, & Persiapan Rilis

### `TASK-016` — Pengujian Komprehensif (Unit, Widget, & Skenario Offline-Sync)
- **Dependensi:** Semua task Fase 1–5
- **Detail Pekerjaan:**
  - Tulis unit test untuk: kalkulasi Waterfall Budget P1-P2-P3, perhitungan tanggal tagihan (termasuk tgl 31 di bulan Februari/April), resolusi konflik `bill_instance`, dan agregasi Over-Budget.
  - Lakukan uji integrasi 2 perangkat fisik:
    1. Skenario *Airplane Mode*: catat transaksi, tunda tagihan, bayar tagihan, lalu nyalakan internet bersamaan.
    2. Skenario *App Terminated*: uji seluruh 3 aksi notifikasi tagihan saat app ditutup total.
- **Acceptance Criteria (DoD):**
  - Seluruh automated unit & widget test lulus 100%.
  - Tidak ada data hilang, duplikasi pembayaran tagihan, atau crash saat berpindah status offline↔online.

### `TASK-017` — Optimasi Performa, Izin OS, & Persiapan Build Rilis
- **Dependensi:** `TASK-016`
- **Detail Pekerjaan:**
  - Buat alur onboarding permintaan izin yang ramah pengguna untuk `POST_NOTIFICATIONS` (Android 13+), `SCHEDULE_EXACT_ALARM`, dan panduan pengecualian *Battery Optimization* (khusus vendor Xiaomi/Oppo/Vivo/Samsung agar notifikasi tagihan tidak dimatikan sistem).
  - Profiling cold-start & frame rendering (pastikan cold start ≤ 1.5 detik dan tidak ada *jank* di daftar transaksi panjang).
  - Siapkan ikon aplikasi, splash screen bertema *Eye-Comfort*, dan build Android App Bundle (`.aab`) / APK rilis.
- **Acceptance Criteria (DoD):**
  - Release build berjalan mulus tanpa error pada perangkat uji Android & iOS, dengan ukuran APK optimal dan cold start sesuai target.
