-- Restrict group-linked pot details and contributions to accepted outing members.
create or replace function public.wain_get_pot(p_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_pot public.wain_pots%rowtype; v_payments jsonb; v_paid numeric; v_linked boolean;
begin
  if auth.uid() is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into v_pot from public.wain_pots where id=p_id;
  if not found then return null; end if;
  select exists(select 1 from public.wain_trips where pot_id=p_id) into v_linked;
  if v_linked and v_pot.owner_id<>auth.uid() and not exists(
    select 1 from public.wain_trips t join public.wain_trip_members m on m.trip_id=t.id
    where t.pot_id=p_id and m.user_id=auth.uid() and m.status='accepted'
  ) then raise exception 'اقبل دعوة الطلعة أولاً لعرض القطّة'; end if;
  select coalesce(sum(amount),0) into v_paid from public.wain_pot_payments where pot_id=p_id and status='confirmed';
  select coalesce(jsonb_agg(jsonb_build_object('id',x.id,'amount',x.amount,'status',x.status,'is_mine',(x.user_id=auth.uid()),'created_at',x.created_at) order by x.created_at),'[]'::jsonb)
  into v_payments from public.wain_pot_payments x where x.pot_id=p_id;
  return jsonb_build_object('pot',to_jsonb(v_pot),'payments',v_payments,'paid_total',v_paid,
    'remaining',greatest(v_pot.total_amount-v_paid,0),'is_owner',(v_pot.owner_id=auth.uid()));
end; $$;

create or replace function public.wain_add_pot_payment(p_pot_id uuid,p_amount numeric)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_pot public.wain_pots%rowtype; v_paid numeric; v_linked boolean;
begin
  if auth.uid() is null then raise exception 'سجّل الدخول أولاً'; end if;
  select * into v_pot from public.wain_pots where id=p_pot_id;
  if not found then raise exception 'القطّة غير موجودة'; end if;
  select exists(select 1 from public.wain_trips where pot_id=p_pot_id) into v_linked;
  if v_linked and not exists(
    select 1 from public.wain_trips t join public.wain_trip_members m on m.trip_id=t.id
    where t.pot_id=p_pot_id and m.user_id=auth.uid() and m.status='accepted'
  ) then raise exception 'اقبل دعوة الطلعة أولاً للمشاركة في القطّة'; end if;
  if v_pot.owner_id=auth.uid() then raise exception 'أنت صاحب القطّة، ما تحتاج تسجل دفعة لنفسك'; end if;
  if p_amount is null or p_amount<=0 then raise exception 'أدخل مبلغاً صحيحاً'; end if;
  select coalesce(sum(amount),0) into v_paid from public.wain_pot_payments where pot_id=p_pot_id and status='confirmed';
  if v_paid>=v_pot.total_amount then raise exception 'اكتمل مبلغ القطّة'; end if;
  if p_amount>v_pot.total_amount-v_paid then raise exception 'المبلغ أكبر من المتبقي'; end if;
  insert into public.wain_pot_payments(pot_id,user_id,amount) values(p_pot_id,auth.uid(),p_amount) returning id into v_id;
  return v_id;
end; $$;
revoke all on function public.wain_get_pot(uuid) from public,anon;
revoke all on function public.wain_add_pot_payment(uuid,numeric) from public,anon;
grant execute on function public.wain_get_pot(uuid) to authenticated;
grant execute on function public.wain_add_pot_payment(uuid,numeric) to authenticated;
