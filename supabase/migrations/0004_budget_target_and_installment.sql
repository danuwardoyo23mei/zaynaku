-- Zaynaku V4: Target amount reference & Installment budget category kind

alter table public.budget_categories
  add column if not exists target_amount bigint not null default 0 check (target_amount >= 0);

alter table public.budget_categories drop constraint if exists budget_categories_category_kind_check;
alter table public.budget_categories
  add constraint budget_categories_category_kind_check
  check (category_kind in ('EXPENSE', 'SAVING_FUND', 'INSTALLMENT'));
