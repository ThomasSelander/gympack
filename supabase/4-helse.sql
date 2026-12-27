-- Søvn og skritt. Garmin-nøkler ligger kryptert i Vault. Bare serveren kan lese dem.
create table private.health (
  user_id uuid primary key references public.members(user_id) on delete cascade,
  share boolean not null default false,
  garmin_secret uuid, garmin_at timestamptz, garmin_try timestamptz, garmin_err text,
  apple_hash text unique, apple_at timestamptz
);
create function private.health_gone() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if old.garmin_secret is not null then delete from vault.secrets where id = old.garmin_secret; end if;
  delete from public.docs where path like 'health/' || old.user_id::text || '/%';
  return old;
end $$;
create trigger health_gone after delete on private.health for each row execute function private.health_gone();

-- Tallene leses av eieren selv, og av gruppa bare når eieren har valgt det. Ingen kan skrive dem direkte.
create function public.health_shared(uid text) returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from private.health where user_id::text = uid and share) $$;
create or replace function public.can_read(p text) returns boolean language sql stable set search_path = '' as $$
  select public.is_member() and case split_part(p, '/', 1)
    when 'data' then split_part(p, '/', 3) = auth.uid()::text
    when 'health' then split_part(p, '/', 2) = auth.uid()::text or public.health_shared(split_part(p, '/', 2))
    else true end $$;

create function private.health_put(uid uuid, day date, d jsonb) returns void language plpgsql security definer set search_path = '' as $$
declare k text := 'health/' || uid::text || '/items/' || day::text; o jsonb;
begin
  if day > (now() at time zone 'Europe/Oslo')::date or day < (now() at time zone 'Europe/Oslo')::date - 40 then return; end if;
  d := jsonb_strip_nulls(d); if not (d ? 'steps' or d ? 'sleep') then return; end if;
  select data into o from public.docs where path = k;
  o := coalesce(o, '{}') || d || jsonb_build_object('day', day::text);
  insert into public.docs(path, data, updated_at) values (k, o, now())
    on conflict (path) do update set data = excluded.data, updated_at = now() where public.docs.data is distinct from excluded.data;
end $$;

-- For innloggede medlemmer: bare egen rad
create function public.health_status() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object('on', h.user_id is not null, 'share', coalesce(h.share, false), 'garmin', h.garmin_secret is not null, 'garmin_at', h.garmin_at, 'garmin_err', h.garmin_err,
    'apple', h.apple_hash is not null, 'apple_at', h.apple_at) from (select 1) x left join private.health h on h.user_id = auth.uid() where public.is_member() $$;
create function public.health_share(show boolean) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_member() then return false; end if;
  insert into private.health(user_id, share) values (auth.uid(), show) on conflict (user_id) do update set share = excluded.share; return true;
end $$;
create function public.health_apple_key() returns text language plpgsql security definer set search_path = '' as $$
declare k text := 'gp' || replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  if not public.is_member() then return null; end if;
  k := left(k, 34);
  insert into private.health(user_id, apple_hash) values (auth.uid(), encode(sha256(k::bytea), 'hex'))
    on conflict (user_id) do update set apple_hash = excluded.apple_hash, apple_at = null;
  return k;
end $$;
create function public.health_manual(day date, steps int default null, sleep int default null) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_member() or not exists(select 1 from private.health where user_id = auth.uid()) then return false; end if;
  if steps not between 0 and 150000 or sleep not between 0 and 86400 then return false; end if;
  perform private.health_put(auth.uid(), day, jsonb_build_object('steps', steps, 'sleep', sleep, 'src', 'egen')); return true;
end $$;
create function public.health_off(kind text) returns boolean language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  if kind = 'garmin' then
    select garmin_secret into s from private.health where user_id = auth.uid();
    update private.health set garmin_secret = null, garmin_at = null, garmin_err = null, garmin_try = null where user_id = auth.uid();
    if s is not null then delete from vault.secrets where id = s; end if;
  elsif kind = 'apple' then update private.health set apple_hash = null, apple_at = null where user_id = auth.uid();
  elsif kind = 'alt' then delete from private.health where user_id = auth.uid();
  else return false; end if;
  return true;
end $$;

-- Bare for serverfunksjonen «health»
create function public.health_srv(op text, uid uuid default null, val text default null, rows jsonb default null) returns json language plpgsql security definer set search_path = '' as $$
declare s uuid; r jsonb;
begin
  if op = 'cron' then return to_json((select cron_secret from private.settings) = val);
  elsif op = 'member' then return to_json(exists(select 1 from public.members where user_id = uid));
  elsif op = 'connect' then
    insert into private.health(user_id) values (uid) on conflict do nothing;
    select garmin_secret into s from private.health where user_id = uid;
    if s is null then s := vault.create_secret(val, 'garmin-' || uid::text); else perform vault.update_secret(s, val); end if;
    update private.health set garmin_secret = s, garmin_err = null where user_id = uid; return to_json(true);
  elsif op = 'due' then
    return (select coalesce(json_agg(json_build_object('uid', h.user_id, 'key', d.decrypted_secret)), '[]') from private.health h join vault.decrypted_secrets d on d.id = h.garmin_secret
      where (uid is null or h.user_id = uid) and (h.garmin_try is null or h.garmin_try < now() - interval '10 minutes'));
  elsif op = 'try' then update private.health set garmin_try = now() where user_id = uid; return to_json(true);
  elsif op = 'done' then update private.health set garmin_err = val, garmin_at = case when val is null then now() else garmin_at end where user_id = uid; return to_json(true);
  elsif op = 'apple' then
    select user_id into uid from private.health where apple_hash = encode(sha256(val::bytea), 'hex'); if uid is null then return to_json(false); end if;
    for r in select * from jsonb_array_elements(rows) loop perform private.health_put(uid, (r->>'day')::date, r - 'day'); end loop;
    update private.health set apple_at = now() where user_id = uid; return to_json(true);
  elsif op = 'put' then
    for r in select * from jsonb_array_elements(rows) loop perform private.health_put(uid, (r->>'day')::date, r - 'day'); end loop; return to_json(true);
  end if;
  return null;
end $$;
revoke execute on function public.health_shared(text), public.health_status(), public.health_share(boolean), public.health_apple_key(), public.health_manual(date, int, int), public.health_off(text), public.health_srv(text, uuid, text, jsonb), private.health_put(uuid, date, jsonb), private.health_gone() from public, anon, authenticated;
grant execute on function public.health_shared(text), public.health_status(), public.health_share(boolean), public.health_apple_key(), public.health_manual(date, int, int), public.health_off(text) to authenticated;
grant execute on function public.health_srv(text, uuid, text, jsonb) to service_role;
alter table private.health enable row level security;

-- Henter fra Garmin fire ganger om dagen
select cron.schedule('gympack-helse', '20 6,10,15,20 * * *', $$
  select net.http_post(url := 'https://qandodylvyatrwsadxco.supabase.co/functions/v1/health',
    headers := jsonb_build_object('content-type', 'application/json', 'x-cron-secret', (select cron_secret from private.settings)), body := '{}'::jsonb, timeout_milliseconds := 60000) $$);
