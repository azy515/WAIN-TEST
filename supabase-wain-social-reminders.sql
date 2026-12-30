-- WAIN group trips, invitation links, notifications and place suggestions
-- Applied to Supabase project lmjnvwyxmugxywtraaqk on 2026-12-30.

alter table public.wain_trips
  add column if not exists place_name text,
  add column if not exists invite_code text,
  add column if not exists place_lat double precision,
  add column if not exists place_lon double precision,
  add column if not exists pot_id uuid references public.wain_pots(id) on delete set null;

update public.wain_trips
set invite_code = replace(gen_random_uuid()::text, '-', '')
where invite_code is null;

alter table public.wain_trips
  alter column invite_code set default replace(gen_random_uuid()::text, '-', ''),
  alter column invite_code set not null;

create unique index if not exists wain_trips_invite_code_uidx
  on public.wain_trips(invite_code);

create table if not exists public.wain_place_suggestions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  place_name text not null check (char_length(btrim(place_name)) between 2 and 100),
  city text not null default 'الرياض' check (char_length(btrim(city)) between 2 and 80),
  details text,
  status text not null default 'pending' check (status in ('pending','reviewing','approved','rejected')),
  created_at timestamptz not null default now()
);
alter table public.wain_place_suggestions enable row level security;
drop policy if exists "Users submit own place suggestions" on public.wain_place_suggestions;
create policy "Users submit own place suggestions" on public.wain_place_suggestions
for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "Users read own place suggestions" on public.wain_place_suggestions;
create policy "Users read own place suggestions" on public.wain_place_suggestions
for select to authenticated using ((select auth.uid()) = user_id);
revoke all on public.wain_place_suggestions from public, anon, authenticated;
grant select on public.wain_place_suggestions to authenticated;
grant insert(user_id,place_name,city,details) on public.wain_place_suggestions to authenticated;

create table if not exists public.wain_notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null,
  body text not null,
  trip_id uuid references public.wain_trips(id) on delete cascade,
  kind text not null default 'general',
  read_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.wain_notifications enable row level security;
drop policy if exists "Users read own notifications" on public.wain_notifications;
create policy "Users read own notifications" on public.wain_notifications
for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Users update own notifications" on public.wain_notifications;
create policy "Users update own notifications" on public.wain_notifications
for update to authenticated using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);
revoke all on public.wain_notifications from public, anon, authenticated;
grant select on public.wain_notifications to authenticated;
grant update(read_at) on public.wain_notifications to authenticated;

create or replace function public.wain_create_trip_v3(
  p_title text,p_starts timestamptz,p_kind text,
  p_place_name text default null,p_place_lat double precision default null,p_place_lon double precision default null
) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Login required'; end if;
  if p_starts is null or p_starts <= now() then raise exception 'Invalid time'; end if;
  if length(btrim(coalesce(p_title,''))) < 2 then raise exception 'اكتب اسم الطلعة'; end if;
  if p_kind not in ('split','host') then raise exception 'Invalid trip type'; end if;
  if (p_place_lat is null) <> (p_place_lon is null) then raise exception 'Invalid place coordinates'; end if;
  insert into public.wain_trips(owner_id,title,starts_at,kind,place_name,place_lat,place_lon)
  values(auth.uid(),btrim(p_title),p_starts,p_kind,nullif(btrim(coalesce(p_place_name,'')),''),p_place_lat,p_place_lon)
  returning id into v_id;
  insert into public.wain_trip_members(trip_id,user_id,status)
  values(v_id,auth.uid(),'accepted')
  on conflict(trip_id,user_id) do update set status='accepted';
  return v_id;
end; $$;

create or replace function public.wain_get_trip(p_id uuid)
returns jsonb language sql security definer set search_path = '' as $$
  select jsonb_build_object('id',t.id,'title',t.title,'starts_at',t.starts_at,'kind',t.kind,
    'place_name',t.place_name,'place_lat',t.place_lat,'place_lon',t.place_lon,'pot_id',t.pot_id,'invite_code',t.invite_code,
    'my_status',coalesce(m.status,'pending'),'is_owner',(t.owner_id=(select auth.uid())),
    'owner_name',coalesce(op.display_name,op.username,'صاحب الطلعة'))
  from public.wain_trips t
  left join public.wain_trip_members m on m.trip_id=t.id and m.user_id=(select auth.uid())
  left join public.profiles op on op.id=t.owner_id
  where t.id=p_id and (select auth.uid()) is not null
    and (t.owner_id=(select auth.uid()) or m.user_id=(select auth.uid()));
$$;

create or replace function public.wain_get_trip_by_invite(p_code text)
returns jsonb language sql security definer set search_path = '' as $$
  select jsonb_build_object('id',t.id,'title',t.title,'starts_at',t.starts_at,'kind',t.kind,
    'place_name',t.place_name,'place_lat',t.place_lat,'place_lon',t.place_lon,'invite_code',t.invite_code,
    'my_status',coalesce(m.status,'pending'),'is_owner',(t.owner_id=(select auth.uid())),
    'owner_name',coalesce(op.display_name,op.username,'صاحب الطلعة'))
  from public.wain_trips t
  left join public.wain_trip_members m on m.trip_id=t.id and m.user_id=(select auth.uid())
  left join public.profiles op on op.id=t.owner_id
  where t.invite_code=p_code and (select auth.uid()) is not null;
$$;

create or replace function public.wain_respond_trip_by_invite(p_code text,p_status text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_trip public.wain_trips%rowtype; v_name text; v_old_status text;
begin
  if auth.uid() is null then raise exception 'Login required'; end if;
  if p_status not in ('accepted','declined') then raise exception 'Invalid status'; end if;
  select * into v_trip from public.wain_trips where invite_code=p_code;
  if not found then raise exception 'Trip not found'; end if;
  if v_trip.owner_id=auth.uid() then raise exception 'Owner is already a member'; end if;
  select status into v_old_status from public.wain_trip_members where trip_id=v_trip.id and user_id=auth.uid();
  insert into public.wain_trip_members(trip_id,user_id,status)
  values(v_trip.id,auth.uid(),p_status)
  on conflict(trip_id,user_id) do update set status=excluded.status;
  if v_old_status is distinct from p_status then
    select coalesce(display_name,username,'أحد أصحابك') into v_name from public.profiles where id=auth.uid();
    insert into public.wain_notifications(user_id,title,body,trip_id,kind)
    values(v_trip.owner_id,
    case when p_status='accepted' then 'أحد أصحابك وافق على الطلعة' else 'أحد أصحابك اعتذر عن الطلعة' end,
    coalesce(v_name,'أحد أصحابك')||case when p_status='accepted' then ' وافق على: ' else ' اعتذر عن: ' end||v_trip.title,
    v_trip.id,'trip_response');
  end if;
end; $;

create or replace function public.wain_list_notifications()
returns setof public.wain_notifications language sql security definer set search_path = '' as $$
  select * from public.wain_notifications where user_id=(select auth.uid()) order by created_at desc limit 30;
$$;
create or replace function public.wain_mark_notification_read(p_id uuid)
returns void language sql security definer set search_path = '' as $$
  update public.wain_notifications set read_at=now() where id=p_id and user_id=(select auth.uid());
$$;

revoke all on function public.handle_new_user() from public,anon,authenticated;
revoke all on function public.rls_auto_enable() from public,anon,authenticated;
revoke all on function public.wain_create_trip(text,timestamptz,text) from public,anon;
revoke all on function public.wain_list_trips() from public,anon;
grant execute on function public.wain_create_trip(text,timestamptz,text) to authenticated;
grant execute on function public.wain_list_trips() to authenticated;
revoke all on function public.wain_respond_trip(uuid,text) from public,anon,authenticated;
revoke all on function public.wain_create_trip_v3(text,timestamptz,text,text,double precision,double precision) from public,anon;
revoke all on function public.wain_get_trip(uuid) from public,anon;
revoke all on function public.wain_get_trip_by_invite(text) from public,anon;
revoke all on function public.wain_respond_trip_by_invite(text,text) from public,anon;
revoke all on function public.wain_list_notifications() from public,anon;
revoke all on function public.wain_mark_notification_read(uuid) from public,anon;
grant execute on function public.wain_create_trip_v3(text,timestamptz,text,text,double precision,double precision) to authenticated;
grant execute on function public.wain_get_trip(uuid) to authenticated;
grant execute on function public.wain_get_trip_by_invite(text) to authenticated;
grant execute on function public.wain_respond_trip_by_invite(text,text) to authenticated;
grant execute on function public.wain_list_notifications() to authenticated;
grant execute on function public.wain_mark_notification_read(uuid) to authenticated;

-- Optional pot attached to a group outing.
create or replace function public.wain_create_trip_with_pot(
  p_title text,p_starts timestamptz,p_place_name text,
  p_place_lat double precision,p_place_lon double precision,p_total_amount numeric
) returns uuid language plpgsql security definer set search_path = '' as $
declare v_trip_id uuid; v_pot_id uuid;
begin
  if auth.uid() is null then raise exception 'Login required'; end if;
  if p_starts is null or p_starts <= now() then raise exception 'Invalid time'; end if;
  if length(btrim(coalesce(p_title,''))) < 2 then raise exception 'اكتب اسم الطلعة'; end if;
  if length(btrim(coalesce(p_place_name,''))) < 2 then raise exception 'اختر مكان القطّة'; end if;
  if p_total_amount is null or p_total_amount <= 0 then raise exception 'أدخل مبلغًا صحيحًا'; end if;
  if (p_place_lat is null) <> (p_place_lon is null) then raise exception 'Invalid place coordinates'; end if;
  insert into public.wain_trips(owner_id,title,starts_at,kind,place_name,place_lat,place_lon)
  values(auth.uid(),btrim(p_title),p_starts,'split',btrim(p_place_name),p_place_lat,p_place_lon)
  returning id into v_trip_id;
  insert into public.wain_trip_members(trip_id,user_id,status)
  values(v_trip_id,auth.uid(),'accepted')
  on conflict(trip_id,user_id) do update set status='accepted';
  insert into public.wain_pots(owner_id,title,place_name,total_amount,starts_at)
  values(auth.uid(),btrim(p_title),btrim(p_place_name),p_total_amount,p_starts)
  returning id into v_pot_id;
  update public.wain_trips set pot_id=v_pot_id where id=v_trip_id;
  return v_trip_id;
end; $;
revoke all on function public.wain_create_trip_with_pot(text,timestamptz,text,double precision,double precision,numeric) from public,anon;
grant execute on function public.wain_create_trip_with_pot(text,timestamptz,text,double precision,double precision,numeric) to authenticated;
revoke all on function public.handle_new_user() from public,anon,authenticated;
revoke all on function public.rls_auto_enable() from public,anon,authenticated;

notify pgrst, 'reload schema';
