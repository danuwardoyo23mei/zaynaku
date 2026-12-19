-- Zaynaku V5: Chronological ledger anchor (`opening_balance` & `balance_as_of`) on funding_accounts

alter table public.funding_accounts
  add column if not exists opening_balance bigint not null default 0,
  add column if not exists balance_as_of timestamptz;
