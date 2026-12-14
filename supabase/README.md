# Setup Backend Gratis Zaynaku (Supabase Free Tier)

File [0001_initial_schema.sql](file:///d:/DANU%20TITIP/ZAYNAKU/supabase/migrations/0001_initial_schema.sql) berisi seluruh tabel database, Row Level Security (RLS), fungsi RPC undangan keluarga, dan Realtime publication.

## Langkah Setup (Gratis, Tanpa Kartu Kredit)
1. Buka [supabase.com](https://supabase.com) dan buat project baru (*Free Plan*).
2. Masuk ke menu **SQL Editor** di dashboard Supabase.
3. Copy-paste seluruh isi `supabase/migrations/0001_initial_schema.sql` lalu klik **Run**.
4. Masuk ke **Project Settings → API** dan salin:
   - `Project URL` (`SUPABASE_URL`)
   - `anon public key` (`SUPABASE_ANON_KEY`)
5. Jalankan aplikasi Flutter dengan environment flags:
   ```bash
   flutter run --dart-define=SUPABASE_URL=https://xxx.supabase.co --dart-define=SUPABASE_ANON_KEY=xxx
   ```
   *(Jika dijalankan tanpa flags tersebut, aplikasi tetap berjalan penuh dalam **Local Offline Mode**).*
