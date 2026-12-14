-- Zaynaku V3: Family Asset & Investment Holdings

create table if not exists public.asset_holdings (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 100),
  asset_type text not null default 'GOLD' check (
    asset_type in ('GOLD', 'MUTUAL_FUND', 'DEPOSIT', 'STOCK', 'PROPERTY', 'OTHER')
  ),
  quantity_label text not null default '',
  cost_basis bigint not null default 0,
  current_value bigint not null default 0,
  notes text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_asset_holdings_household
  on public.asset_holdings(household_id, current_value desc);

alter table public.transactions drop constraint if exists transactions_tx_type_check;
alter table public.transactions
  add constraint transactions_tx_type_check
  check (tx_type in ('EXPENSE', 'INCOME', 'TRANSFER', 'SAVING_IN', 'INVEST_IN'));

alter table public.asset_holdings enable row level security;
drop policy if exists "asset_holdings_member_all" on public.asset_holdings;
create policy "asset_holdings_member_all" on public.asset_holdings
  for all using (public.is_household_member(household_id))
  with check (public.is_household_member(household_id));

grant select, insert, update, delete on public.asset_holdings to authenticated;

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'asset_holdings'
  ) then
    alter publication supabase_realtime add table public.asset_holdings;
  end if;
end;
$$;
