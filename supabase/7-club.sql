-- Frivillige konkurranser og gruppeplaner. Ingen endring i reglene for private dokumenter.
begin;
create or replace function public.can_write(p text) returns boolean language sql stable set search_path = '' as
$$ select public.is_member() and (p = 'config/season'
  or (split_part(p, '/', 1) in ('players','workouts','likes','measures','meals','comments','chat') and split_part(p, '/', 2) = auth.uid()::text)
  or (p like 'data/users/%' and split_part(p, '/', 3) = auth.uid()::text)
  or (p ~ '^(plans|contests|entries)/[^/]+/items/[a-zA-Z0-9_-]{1,150}$' and split_part(p, '/', 2) = auth.uid()::text)) $$;

-- Behold bare regelsettet. Resultater beregnes fra dokumenter som fortsatt er delt.
create function private.keep_season() returns trigger language plpgsql security definer set search_path = '' as $$
declare
  prior jsonb := case when tg_op = 'INSERT' then '{"start":"2026-12-28","end":"2027-06-20"}'::jsonb else old.data end;
  first_day text := prior->>'start';
  last_day text := prior->>'end';
begin
  if first_day ~ '^\d{4}-\d\d-\d\d$' and last_day ~ '^\d{4}-\d\d-\d\d$'
     and first_day <= last_day and last_day < (now() at time zone 'Europe/Oslo')::date::text
     and (tg_op = 'DELETE' or new.data->>'start' > last_day) then
    insert into public.docs(path,data)
      select 'seasons/' || first_day, jsonb_object_agg(key,value)
      from jsonb_each(prior) where key in ('start','end','goal','minMin','maxDay','maxWeek','need')
      on conflict do nothing;
  end if;
  return null;
end $$;
revoke execute on function private.keep_season() from public, anon, authenticated;
create trigger remember_season after insert or update on public.docs for each row
  when (new.path = 'config/season') execute function private.keep_season();
create trigger remember_deleted_season after delete on public.docs for each row
  when (old.path = 'config/season') execute function private.keep_season();

-- Fjern tilknyttede svar når en plan eller konkurranse slettes, også når arrangøren forlater gruppa.
create function private.remove_signups() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.path like 'contests/%' then
    delete from public.docs where path like 'entries/%' and data->>'contest' = old.path;
  else
    delete from public.docs where path like 'plans/%' and data->>'plan' = old.path
      and split_part(path, '/', 4) = 'r-' || split_part(old.path, '/', 2) || '-' || split_part(old.path, '/', 4);
  end if;
  return old;
end $$;
revoke execute on function private.remove_signups() from public, anon, authenticated;
create trigger remove_signups after delete on public.docs for each row
  when (old.path like 'contests/%' or (old.path like 'plans/%' and split_part(old.path, '/', 4) not like 'r-%'))
  execute function private.remove_signups();

create function private.club_cleanup() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.docs where split_part(path,'/',1) in ('plans','contests','entries')
    and split_part(path,'/',2) = old.user_id::text;
  update public.docs set data = jsonb_set(data, '{invited}', (data->'invited') - old.user_id::text)
    where path like 'plans/%' and jsonb_typeof(data->'invited')='array' and (data->'invited') ? old.user_id::text;
  return old;
end $$;
revoke execute on function private.club_cleanup() from public, anon, authenticated;
create trigger forget_club before delete on public.members for each row execute function private.club_cleanup();
commit;
