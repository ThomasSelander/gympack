-- Økter rett fra Garmin. Hver person slår det på selv.
alter table private.health add column auto boolean, add column auto_from date;
create table private.garmin_seen (user_id uuid references public.members(user_id) on delete cascade, gid bigint, primary key (user_id, gid));
alter table private.garmin_seen enable row level security;

create or replace function public.health_status() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object('on', h.user_id is not null, 'share', coalesce(h.share, false), 'garmin', h.garmin_secret is not null, 'garmin_at', h.garmin_at, 'garmin_err', h.garmin_err,
    'auto', h.auto, 'apple', h.apple_hash is not null, 'apple_at', h.apple_at) from (select 1) x left join private.health h on h.user_id = auth.uid() where public.is_member() $$;

-- I sesongen hentes alt fra sesongstart (høyst 14 dager tilbake), ellers bare fra og med i dag
create function private.auto_on(uid uuid, show boolean) returns void language plpgsql security definer set search_path = '' as $$
declare t date := (now() at time zone 'Europe/Oslo')::date; s date := coalesce((select (data->>'start')::date from public.docs where path = 'config/season'), '2026-12-28');
begin update private.health set auto = show, auto_from = case when t >= s then greatest(s, t - 13) else t end, garmin_try = null where user_id = uid; end $$;
create function public.health_auto(show boolean) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_member() or not exists(select 1 from private.health where user_id = auth.uid() and garmin_secret is not null) then return false; end if;
  perform private.auto_on(auth.uid(), show); return true;
end $$;

create function private.garmin_act(uid uuid, r jsonb) returns boolean language plpgsql security definer set search_path = '' as $$
declare g bigint := (r->>'gid')::bigint;
begin
  insert into private.garmin_seen values (uid, g) on conflict do nothing; if not found then return false; end if; -- sett før, også hvis den er slettet
  if exists(select 1 from public.docs where path like 'workouts/' || uid::text || '/items/%' and data->>'day' = r->>'day' and coalesce(data->>'src', '') <> 'garmin'
    and (data->>'sport' = r->>'sport' or abs(extract(epoch from (data->>'time')::time - (r->>'time')::time)) <= 2700)) then return false; end if; -- alt logget for hånd
  insert into public.docs(path, data, updated_at) values ('workouts/' || uid::text || '/items/g' || g, r - 'gid', now()) on conflict do nothing; return true;
end $$;

create or replace function public.health_srv(op text, uid uuid default null, val text default null, rows jsonb default null) returns json language plpgsql security definer set search_path = '' as $$
declare s uuid; r jsonb; n int := 0;
begin
  if op = 'cron' then return to_json((select cron_secret from private.settings) = val);
  elsif op = 'member' then return to_json(exists(select 1 from public.members where user_id = uid));
  elsif op = 'connect' then
    insert into private.health(user_id) values (uid) on conflict do nothing;
    select garmin_secret into s from private.health where user_id = uid;
    if s is null then s := vault.create_secret(val, 'garmin-' || uid::text); else perform vault.update_secret(s, val); end if;
    update private.health set garmin_secret = s, garmin_err = null where user_id = uid; return to_json(true);
  elsif op = 'due' then
    return (select coalesce(json_agg(json_build_object('uid', h.user_id, 'key', d.decrypted_secret, 'fra', case when h.auto then h.auto_from end)), '[]') from private.health h join vault.decrypted_secrets d on d.id = h.garmin_secret
      where (uid is null or h.user_id = uid) and (h.garmin_try is null or h.garmin_try < now() - case when uid is null then interval '10 minutes' else interval '1 minute' end));
  elsif op = 'try' then update private.health set garmin_try = now() where user_id = uid; return to_json(true);
  elsif op = 'done' then update private.health set garmin_err = val, garmin_at = case when val is null then now() else garmin_at end where user_id = uid; return to_json(true);
  elsif op = 'acts' then
    if not exists(select 1 from private.health where user_id = uid and auto) then return to_json(0); end if;
    for r in select * from jsonb_array_elements(rows) loop if private.garmin_act(uid, r) then n := n + 1; end if; end loop; return to_json(n);
  elsif op = 'apple' then
    select user_id into uid from private.health where apple_hash = encode(sha256(val::bytea), 'hex'); if uid is null then return to_json(false); end if;
    for r in select * from jsonb_array_elements(rows) loop perform private.health_put(uid, (r->>'day')::date, r - 'day'); end loop;
    update private.health set apple_at = now() where user_id = uid; return to_json(true);
  elsif op = 'put' then
    for r in select * from jsonb_array_elements(rows) loop perform private.health_put(uid, (r->>'day')::date, r - 'day'); end loop; return to_json(true);
  end if;
  return null;
end $$;
revoke execute on function public.health_auto(boolean), private.auto_on(uuid, boolean), private.garmin_act(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.health_auto(boolean) to authenticated;

-- Hver halvtime fra morgen til kveld
select cron.schedule('gympack-helse', '5,35 4-23 * * *', $$
  select net.http_post(url := 'https://qandodylvyatrwsadxco.supabase.co/functions/v1/health',
    headers := jsonb_build_object('content-type', 'application/json', 'x-cron-secret', (select cron_secret from private.settings)), body := '{}'::jsonb, timeout_milliseconds := 60000) $$);
