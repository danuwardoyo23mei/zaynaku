-- Zaynaku Initial Schema (PostgreSQL / Supabase Free Tier)
-- Offline-first sync friendly with idempotent mutation_id support and strict Household RLS.

create extension if not exists "pgcrypto";

-- ============================================================================
-- 1. HOUSEHOLDS & MEMBERS (Kolaborasi Keluarga)
-- ============================================================================

create table if not exists public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 80),
  invite_code text not null unique,
  month_start_day int not null default 1 check (month_start_day between 1 and 28),
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.household_members (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  display_name text not null check (char_length(trim(display_name)) between 1 and 60),
  role text not null default 'PARTNER' check (role in ('OWNER', 'PARTNER')),
  joined_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, user_id)
);

create index if not exists idx_household_members_user_id on public.household_members(user_id);

-- ============================================================================
-- 2. INCOME MANAGEMENT (Pemasukan Pasti vs Tidak Pasti)
-- ============================================================================

create table if not exists public.income_sources (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 80),
  income_type text not null check (income_type in ('FIXED', 'VARIABLE')),
  recurrence text not null check (recurrence in ('MONTHLY', 'WEEKLY', 'ONCE')),
  estimated_amount bigint not null default 0 check (estimated_amount >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_income_sources_household on public.income_sources(household_id);

create table if not exists public.income_entries (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  source_id uuid references public.income_sources(id) on delete set null,
  title text not null check (char_length(trim(title)) between 1 and 100),
  income_type text not null check (income_type in ('FIXED', 'VARIABLE')),
  period_month text not null check (period_month ~ '^\d{4}-\d{2}$'),
  status text not null default 'ESTIMATED' check (status in ('ESTIMATED', 'RECEIVED')),
  amount bigint not null check (amount >= 0),
  received_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_income_entries_household_period
  on public.income_entries(household_id, period_month);

-- ============================================================================
-- 3. PRIORITY-BASED BUDGETING (P1 Wajib, P2 Penting, P3 Fleksibel)
-- ============================================================================

create table if not exists public.budget_categories (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 60),
  priority int not null check (priority in (1, 2, 3)),
  monthly_limit bigint not null default 0 check (monthly_limit >= 0),
  icon_key text not null default 'wallet',
  sort_order int not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_budget_categories_household
  on public.budget_categories(household_id, priority, sort_order);

-- ============================================================================
-- 4. SMART BILL TEMPLATES & INSTANCES (Notifikasi Tagihan 1x / Mingguan / Bulanan)
-- ============================================================================

create table if not exists public.bill_templates (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  category_id uuid references public.budget_categories(id) on delete set null,
  title text not null check (char_length(trim(title)) between 1 and 100),
  estimated_amount bigint not null default 0 check (estimated_amount >= 0),
  schedule_type text not null check (schedule_type in ('ONCE', 'WEEKLY', 'MONTHLY')),
  due_day int check (due_day between 1 and 31),
  due_weekday int check (due_weekday between 1 and 7),
  due_date date,
  reminder_hour int not null default 8 check (reminder_hour between 0 and 23),
  reminder_minute int not null default 0 check (reminder_minute between 0 and 59),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_bill_templates_household on public.bill_templates(household_id);

create table if not exists public.bill_instances (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  template_id uuid not null references public.bill_templates(id) on delete cascade,
  category_id uuid references public.budget_categories(id) on delete set null,
  title text not null,
  estimated_amount bigint not null default 0 check (estimated_amount >= 0),
  period_key text not null,
  due_at timestamptz not null,
  status text not null default 'UPCOMING' check (
    status in ('UPCOMING', 'REMINDED', 'SNOOZED', 'UNPAID_PENDING', 'PAID')
  ),
  snoozed_until timestamptz,
  paid_transaction_id uuid,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (template_id, period_key)
);

create index if not exists idx_bill_instances_household_status_due
  on public.bill_instances(household_id, status, due_at);

-- ============================================================================
-- 5. TRANSACTIONS (Input Super Cepat & Sumber Laporan Bulanan)
-- ============================================================================

create table if not exists public.transactions (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  category_id uuid references public.budget_categories(id) on delete set null,
  bill_instance_id uuid references public.bill_instances(id) on delete set null,
  tx_type text not null default 'EXPENSE' check (tx_type in ('EXPENSE', 'INCOME', 'TRANSFER')),
  amount bigint not null check (amount > 0),
  note text not null default '',
  occurred_at timestamptz not null,
  mutation_id uuid unique,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_transactions_household_occurred
  on public.transactions(household_id, occurred_at desc);

-- ============================================================================
-- 6. ACHIEVEMENTS & IDEMPOTENT SYNC LOG
-- ============================================================================

create table if not exists public.achievements (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  period_type text not null check (period_type in ('WEEKLY', 'MONTHLY')),
  period_key text not null,
  code text not null,
  status text not null default 'IN_PROGRESS' check (status in ('IN_PROGRESS', 'ACHIEVED', 'MISSED')),
  progress_value int not null default 0,
  target_value int not null default 1,
  achieved_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (household_id, period_type, period_key, code)
);

create table if not exists public.applied_mutations (
  mutation_id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  entity_type text not null,
  entity_id uuid not null,
  applied_by uuid references auth.users(id) on delete set null,
  applied_at timestamptz not null default now()
);

-- ============================================================================
-- 7. UPDATED_AT TRIGGERS
-- ============================================================================

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'households',
    'household_members',
    'income_sources',
    'income_entries',
    'budget_categories',
    'bill_templates',
    'bill_instances',
    'transactions',
    'achievements'
  ] loop
    execute format('drop trigger if exists trg_%I_updated_at on public.%I;', tbl, tbl);
    execute format(
      'create trigger trg_%I_updated_at before update on public.%I for each row execute function public.set_updated_at();',
      tbl, tbl
    );
  end loop;
end;
$$;

-- ============================================================================
-- 8. ROW LEVEL SECURITY (RLS) & INVITE JOIN RPC
-- ============================================================================

create or replace function public.is_household_member(hid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1
    from public.household_members hm
    where hm.household_id = hid
      and hm.user_id = auth.uid()
  );
$$;

alter table public.households enable row level security;
alter table public.household_members enable row level security;
alter table public.income_sources enable row level security;
alter table public.income_entries enable row level security;
alter table public.budget_categories enable row level security;
alter table public.bill_templates enable row level security;
alter table public.bill_instances enable row level security;
alter table public.transactions enable row level security;
alter table public.achievements enable row level security;
alter table public.applied_mutations enable row level security;

-- Households policies
drop policy if exists "households_select_member" on public.households;
create policy "households_select_member" on public.households
  for select using (created_by = auth.uid() or public.is_household_member(id));

drop policy if exists "households_insert_authenticated" on public.households;
create policy "households_insert_authenticated" on public.households
  for insert with check (auth.uid() is not null and (created_by is null or created_by = auth.uid()));

drop policy if exists "households_update_member" on public.households;
create policy "households_update_member" on public.households
  for update using (public.is_household_member(id))
  with check (public.is_household_member(id));

-- Household members policies
drop policy if exists "members_select_same_household" on public.household_members;
create policy "members_select_same_household" on public.household_members
  for select using (public.is_household_member(household_id));

drop policy if exists "members_insert_self" on public.household_members;
create policy "members_insert_self" on public.household_members
  for insert with check (auth.uid() = user_id);

drop policy if exists "members_update_self_or_owner" on public.household_members;
create policy "members_update_self_or_owner" on public.household_members
  for update using (
    auth.uid() = user_id or exists (
      select 1 from public.household_members owner_hm
      where owner_hm.household_id = household_members.household_id
        and owner_hm.user_id = auth.uid()
        and owner_hm.role = 'OWNER'
    )
  );

-- Standard household-scoped policies for all financial tables
do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'income_sources',
    'income_entries',
    'budget_categories',
    'bill_templates',
    'bill_instances',
    'transactions',
    'achievements',
    'applied_mutations'
  ] loop
    execute format('drop policy if exists "%1$s_member_all" on public.%1$I;', tbl);
    execute format(
      'create policy "%1$s_member_all" on public.%1$I for all using (public.is_household_member(household_id)) with check (public.is_household_member(household_id));',
      tbl
    );
  end loop;
end;
$$;

-- Secure RPC to create a household + OWNER membership atomically
create or replace function public.create_household_with_owner(
  p_name text,
  p_display_name text,
  p_month_start_day int default 1
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_household_id uuid;
  v_invite_code text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  v_invite_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));

  insert into public.households (name, invite_code, month_start_day, created_by)
  values (trim(p_name), v_invite_code, least(greatest(p_month_start_day, 1), 28), auth.uid())
  returning id into v_household_id;

  insert into public.household_members (household_id, user_id, display_name, role)
  values (v_household_id, auth.uid(), trim(p_display_name), 'OWNER');

  return v_household_id;
end;
$$;

-- Secure RPC to join a household via 6-char invite code
create or replace function public.join_household_by_invite_code(
  p_invite_code text,
  p_display_name text
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_household_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;

  select id into v_household_id
  from public.households
  where upper(invite_code) = upper(trim(p_invite_code))
  limit 1;

  if v_household_id is null then
    raise exception 'Kode undangan tidak ditemukan';
  end if;

  insert into public.household_members (household_id, user_id, display_name, role)
  values (v_household_id, auth.uid(), trim(p_display_name), 'PARTNER')
  on conflict (household_id, user_id) do nothing;

  return v_household_id;
end;
$$;

-- ============================================================================
-- 8b. ROLE GRANTS FOR AUTHENTICATED USERS (RLS still enforces household scope)
-- ============================================================================

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant execute on function public.is_household_member(uuid) to authenticated;
grant execute on function public.create_household_with_owner(text, text, int) to authenticated;
grant execute on function public.join_household_by_invite_code(text, text) to authenticated;

-- ============================================================================
-- 9. ENABLE REALTIME PUBLICATION (Idempotent)
-- ============================================================================

do $$
declare
  tbl text;
begin
  foreach tbl in array array[
    'households',
    'household_members',
    'income_sources',
    'income_entries',
    'budget_categories',
    'bill_templates',
    'bill_instances',
    'transactions',
    'achievements'
  ] loop
    if not exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = tbl
    ) then
      execute format('alter publication supabase_realtime add table public.%I;', tbl);
    end if;
  end loop;
end;
$$;
