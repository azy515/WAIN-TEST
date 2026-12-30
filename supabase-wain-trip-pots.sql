-- Link the group-contribution pot directly to a WAIN group outing.
alter table public.wain_trips
  add column if not exists pot_id uuid references public.wain_pots(id) on delete set null;

create or replace function public.wain_create_trip_with_pot(
  p_title text,p_starts timestamptz,p_place_name text,
  p_place_lat double precision,p_place_lon double precision,p_total_amount numeric
) returns uuid language plpgsql security definer set search_path = '' as $$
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
end; $$;
revoke all on function public.wain_create_trip_with_pot(text,timestamptz,text,double precision,double precision,numeric) from public,anon;
grant execute on function public.wain_create_trip_with_pot(text,timestamptz,text,double precision,double precision,numeric) to authenticated;
