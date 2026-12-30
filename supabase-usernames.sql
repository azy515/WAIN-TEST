-- WAIN: enforce unique usernames and validate profile creation.
-- Applied to Supabase project lmjnvwyxmugxywtraaqk on 2026-12-30.

create unique index if not exists profiles_username_lower_uidx
on public.profiles (lower(btrim(username)));

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_username text;
  v_display_name text;
begin
  v_username := lower(btrim(coalesce(
    nullif(new.raw_user_meta_data ->> 'username',''),
    'user_' || substr(new.id::text, 1, 8)
  )));
  v_display_name := nullif(btrim(coalesce(new.raw_user_meta_data ->> 'display_name','')), '');

  if v_username !~ '^[a-z0-9_]{3,24}$' then
    raise exception 'اسم المستخدم لازم يكون 3 إلى 24 حرفًا إنجليزيًا أو رقمًا أو _.';
  end if;

  insert into public.profiles (id, username, display_name)
  values (new.id, v_username, coalesce(v_display_name, v_username));

  return new;
end;
$function$;
