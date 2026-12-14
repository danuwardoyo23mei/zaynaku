-- Zaynaku V2 Revisions: Funding Accounts, Saving Fund Kind, Installment Payoff, Receipt/Account Tx fields

create table if not exists public.funding_accounts (
  id uuid primary key,
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 80),
  account_type text not null default 'CASH' check (account_type in ('CASH', 'EWALLET', 'BANK')),
  purpose text not null default '',
  balance bigint not null default 0,
  icon_key text not null default 'wallet',
  sort_order int not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index if not exists idx_funding_accounts_household
  on public.funding_accounts(household_id, sort_order);

alter table public.income_entries
  add column if not exists account_id uuid references public.funding_accounts(id) on delete set null;

alter table public.budget_categories
  add column if not exists category_kind text not null default 'EXPENSE'
  check (category_kind in ('EXPENSE', 'SAVING_FUND'));

alter table public.bill_templates
  add column if not exists bill_kind text not null default 'REGULAR'
  check (bill_kind in ('REGULAR', 'INSTALLMENT'));

alter table public.bill_templates
  add column if not exists total_payoff_amount bigint;

alter table public.bill_templates
  add column if not exists paid_total_amount bigint not null default 0;

alter table public.transactions
  add column if not exists account_id uuid references public.funding_accounts(id) on delete set null;

alter table public.transactions
  add column if not exists to_account_id uuid references public.funding_accounts(id) on delete set null;

alter table public.transactions drop constraint if exists transactions_tx_type_check;
alter table public.transactions
  add constraint transactions_tx_type_check
  check (tx_type in ('EXPENSE', 'INCOME', 'TRANSFER', 'SAVING_IN'));

alter table public.funding_accounts enable row level security;
drop policy if exists "funding_accounts_member_all" on public.funding_accounts;
create policy "funding_accounts_member_all" on public.funding_accounts
  for all using (public.is_household_member(household_id))
  with check (public.is_household_member(household_id));

grant select, insert, update, delete on public.funding_accounts to authenticated;

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'funding_accounts'
  ) then
    alter publication supabase_realtime add table public.funding_accounts;
  end if;
end;
$$;
