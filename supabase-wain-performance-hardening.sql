-- WAIN access grants, RLS policy optimization, and FK indexes.
revoke all on public.wain_notifications from public,anon,authenticated;
grant select on public.wain_notifications to authenticated;
grant update(read_at) on public.wain_notifications to authenticated;
revoke all on public.wain_place_suggestions from public,anon,authenticated;
grant select on public.wain_place_suggestions to authenticated;
grant insert(user_id,place_name,city,details) on public.wain_place_suggestions to authenticated;
revoke all on public.wain_subscriptions from public,anon,authenticated;
grant select on public.wain_subscriptions to authenticated;

drop policy if exists "Users update own profile" on public.profiles;
drop policy if exists "Users can update own display name" on public.profiles;
create policy "Users update own profile" on public.profiles
for update to authenticated using ((select auth.uid())=id)
with check ((select auth.uid())=id);

drop policy if exists "Users view own favorites" on public.favorites;
create policy "Users view own favorites" on public.favorites
for select to authenticated using ((select auth.uid())=user_id);
drop policy if exists "Users add own favorites" on public.favorites;
create policy "Users add own favorites" on public.favorites
for insert to authenticated with check ((select auth.uid())=user_id);
drop policy if exists "Users delete own favorites" on public.favorites;
create policy "Users delete own favorites" on public.favorites
for delete to authenticated using ((select auth.uid())=user_id);

drop policy if exists "Users add own reviews" on public.reviews;
create policy "Users add own reviews" on public.reviews
for insert to authenticated with check ((select auth.uid())=user_id);
drop policy if exists "Users edit own reviews" on public.reviews;
create policy "Users edit own reviews" on public.reviews
for update to authenticated using ((select auth.uid())=user_id)
with check ((select auth.uid())=user_id);
drop policy if exists "Users delete own reviews" on public.reviews;
create policy "Users delete own reviews" on public.reviews
for delete to authenticated using ((select auth.uid())=user_id);

create index if not exists wain_notifications_user_created_idx on public.wain_notifications(user_id,created_at desc);
create index if not exists wain_notifications_trip_idx on public.wain_notifications(trip_id);
create index if not exists wain_place_suggestions_user_created_idx on public.wain_place_suggestions(user_id,created_at desc);
create index if not exists wain_pot_payments_user_idx on public.wain_pot_payments(user_id);
create index if not exists wain_trip_members_user_idx on public.wain_trip_members(user_id);
create index if not exists wain_trips_owner_idx on public.wain_trips(owner_id);
create index if not exists wain_trips_pot_idx on public.wain_trips(pot_id);
