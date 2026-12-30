-- WAIN: manual group-pot tracking
-- Run this whole script in Supabase SQL Editor.
create table if not exists public.wain_pots (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(trim(title)) between 2 and 80),
  place_name text not null,
  total_amount numeric(10,2) not null check (total_amount > 0),
  starts_at timestamptz not null,
  created_at timestamptz not null default now()
);

create table if not exists public.wain_pot_payments (
  id uuid primary key default gen_random_uuid(),
  pot_id uuid not null references public.wain_pots(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  amount numeric(10,2) not null check (amount > 0),
  status text not null default 'pending' check (status in ('pending','confirmed')),
  created_at timestamptz not null default now(),
  confirmed_at timestamptz
);

create index if not exists wain_pots_owner_created_idx on public.wain_pots(owner_id, created_at desc);
create index if not exists wain_pot_payments_pot_idx on public.wain_pot_payments(pot_id, created_at);
alter table public.wain_pots enable row level security;
alter table public.wain_pot_payments enable row level security;
revoke all on public.wain_pots from anon, authenticated;
revoke all on public.wain_pot_payments from anon, authenticated;

create or replace function public.wain_create_pot(
  p_title text, p_place_name text, p_total_amount numeric, p_starts_at timestamptz
) returns uuid
language plpgsql security definer set search_path = public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'سجّل الدخول أولاً'; end if;
  if length(trim(coalesce(p_title,''))) < 2 then raise exception 'اكتب اسم القطّة'; end if;
  if length(trim(coalesce(p_place_name,''))) < 2 then raise exception 'اختر المكان'; end if;
  if p_total_amount is null or p_total_amount <= 0 then raise exception 'أدخل مبلغاً صحيحاً'; end if;
  if p_starts_at is null or p_starts_at <= now() then raise exception 'اختر موعداً في المستقبل'; end if;
  insert into public.wain_pots(owner_id,title,place_name,total_amount,starts_at)
  values(auth.uid(),trim(p_title),trim(p_place_name),p_total_amount,p_starts_at)
  returning id into v_id;
  return v_id;
end $$;

create or replace function public.wain_list_pots()
returns jsonb language sql security definer set search_path = public
as $$
  select coalesce(jsonb_agg(to_jsonb(p) order by p.created_at desc),'[]'::jsonb)
  from public.wain_pots p
  where p.owner_id = auth.uid()
     or exists(select 1 from public.wain_pot_payments x where x.pot_id=p.id and x.user_id=auth.uid());
$$;

create or replace function public.wain_get_pot(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public
as $$
declare v_pot public.wain_pots%rowtype; v_payments jsonb; v_paid numeric;
begin
  if auth.uid() is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into v_pot from public.wain_pots where id=p_id;
  if not found then return null; end if;
  select coalesce(sum(amount),0) into v_paid from public.wain_pot_payments
    where pot_id=p_id and status='confirmed';
  select coalesce(jsonb_agg(jsonb_build_object(
    'id',id,'amount',amount,'status',status,'is_mine',(user_id=auth.uid()),
    'created_at',created_at
  ) order by created_at),'[]'::jsonb)
  into v_payments from public.wain_pot_payments where pot_id=p_id;
  return jsonb_build_object('pot',to_jsonb(v_pot),'payments',v_payments,'paid_total',v_paid,
    'remaining',greatest(v_pot.total_amount-v_paid,0),'is_owner',(v_pot.owner_id=auth.uid()));
end $$;

create or replace function public.wain_add_pot_payment(p_pot_id uuid, p_amount numeric)
returns uuid language plpgsql security definer set search_path = public
as $$
declare v_id uuid; v_pot public.wain_pots%rowtype; v_paid numeric;
begin
  if auth.uid() is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into v_pot from public.wain_pots where id=p_pot_id;
  if not found then raise exception 'القطّة غير موجودة'; end if;
  if v_pot.owner_id=auth.uid() then raise exception 'أنت صاحب القطّة، ما تحتاج تسجل دفعة لنفسك'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'أدخل مبلغاً صحيحاً'; end if;
  select coalesce(sum(amount),0) into v_paid from public.wain_pot_payments
    where pot_id=p_pot_id and status='confirmed';
  if v_paid >= v_pot.total_amount then raise exception 'اكتمل مبلغ القطّة'; end if;
  if p_amount > v_pot.total_amount-v_paid then raise exception 'المبلغ أكبر من المتبقي'; end if;
  insert into public.wain_pot_payments(pot_id,user_id,amount)
  values(p_pot_id,auth.uid(),p_amount) returning id into v_id;
  return v_id;
end $$;

create or replace function public.wain_confirm_pot_payment(p_payment_id uuid)
returns boolean language plpgsql security definer set search_path = public
as $$
declare v_owner uuid;
begin
  select p.owner_id into v_owner
  from public.wain_pot_payments x join public.wain_pots p on p.id=x.pot_id
  where x.id=p_payment_id;
  if v_owner is null then raise exception 'الدفعة غير موجودة'; end if;
  if v_owner <> auth.uid() then raise exception 'فقط صاحب القطّة يقدر يؤكد التحويل'; end if;
  update public.wain_pot_payments set status='confirmed',confirmed_at=now()
  where id=p_payment_id and status='pending';
  return found;
end $$;

grant execute on function public.wain_create_pot(text,text,numeric,timestamptz) to authenticated;
grant execute on function public.wain_list_pots() to authenticated;
grant execute on function public.wain_get_pot(uuid) to authenticated;
grant execute on function public.wain_add_pot_payment(uuid,numeric) to authenticated;
grant execute on function public.wain_confirm_pot_payment(uuid) to authenticated;
notify pgrst, 'reload schema';
