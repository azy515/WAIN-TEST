-- WAIN security hardening applied 2026-12-30.
-- These trigger/maintenance functions should not be callable through PostgREST.
revoke all on function public.handle_new_user() from public,anon,authenticated;
revoke all on function public.rls_auto_enable() from public,anon,authenticated;

-- Legacy trip-response RPC accepted any authenticated UUID without an invite token.
-- New clients must use wain_respond_trip_by_invite with the unguessable invite code.
revoke all on function public.wain_respond_trip(uuid,text) from public,anon,authenticated;

-- The old trip creation/list RPCs are authenticated-only.
revoke all on function public.wain_create_trip(text,timestamptz,text) from public,anon;
revoke all on function public.wain_list_trips() from public,anon;
grant execute on function public.wain_create_trip(text,timestamptz,text) to authenticated;
grant execute on function public.wain_list_trips() to authenticated;

-- New WAIN RPCs are authenticated-only; their function bodies enforce auth.uid().
revoke all on function public.wain_create_trip_v3(text,timestamptz,text,text,double precision,double precision) from public,anon;
revoke all on function public.wain_create_trip_with_pot(text,timestamptz,text,double precision,double precision,numeric) from public,anon;
revoke all on function public.wain_get_trip(uuid) from public,anon;
revoke all on function public.wain_get_trip_by_invite(text) from public,anon;
revoke all on function public.wain_respond_trip_by_invite(text,text) from public,anon;
revoke all on function public.wain_list_notifications() from public,anon;
revoke all on function public.wain_mark_notification_read(uuid) from public,anon;
grant execute on function public.wain_create_trip_v3(text,timestamptz,text,text,double precision,double precision) to authenticated;
grant execute on function public.wain_create_trip_with_pot(text,timestamptz,text,double precision,double precision,numeric) to authenticated;
grant execute on function public.wain_get_trip(uuid) to authenticated;
grant execute on function public.wain_get_trip_by_invite(text) to authenticated;
grant execute on function public.wain_respond_trip_by_invite(text,text) to authenticated;
grant execute on function public.wain_list_notifications() to authenticated;
grant execute on function public.wain_mark_notification_read(uuid) to authenticated;
notify pgrst,'reload schema';

-- Pin SECURITY DEFINER function search paths to the empty path.
alter function public.wain_create_pot(text,text,numeric,timestamptz) set search_path='';
alter function public.wain_list_pots() set search_path='';
alter function public.wain_confirm_pot_payment(uuid) set search_path='';
alter function public.wain_create_trip(text,timestamptz,text) set search_path='';
alter function public.wain_create_trip_v2(text,timestamptz,text,text) set search_path='';
alter function public.wain_list_trips() set search_path='';
