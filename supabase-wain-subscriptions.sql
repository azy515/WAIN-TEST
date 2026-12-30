-- WAIN Plus subscription status storage.
-- Payment creation/renewal is intentionally not enabled until a billing provider is selected.
create table if not exists public.wain_subscriptions(
  user_id uuid primary key references auth.users(id) on delete cascade,
  plan text not null check(plan in ('monthly','yearly')),
  status text not null default 'pending' check(status in ('pending','active','expired','cancelled')),
  started_at timestamptz,
  expires_at timestamptz,
  provider text,
  created_at timestamptz not null default now()
);
alter table public.wain_subscriptions enable row level security;
drop policy if exists "Users read own subscription" on public.wain_subscriptions;
create policy "Users read own subscription" on public.wain_subscriptions
for select to authenticated using ((select auth.uid())=user_id);
revoke all on public.wain_subscriptions from public,anon,authenticated;
grant select on public.wain_subscriptions to authenticated;
