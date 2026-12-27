-- Registrering med gruppekode og daglig påminnelse. Kjøres etter at funksjonene «join» og «remind» er lagt ut.
create function public.code_ok(code text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if (select count(*) from public.members) < 3 and exists(select 1 from private.settings where join_code = lower(trim(code))) then return true; end if;
  perform pg_sleep(1); return false;
end $$;
create function public.add_member(uid uuid, code text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from private.settings where id = 1 for update;
  if (select count(*) from public.members) >= 3 or not exists(select 1 from private.settings where join_code = lower(trim(code))) then return false; end if;
  insert into public.members(user_id) values (uid) on conflict do nothing;
  return true;
end $$;
revoke execute on function public.code_ok(text), public.add_member(uuid, text) from public, anon, authenticated;
grant execute on function public.code_ok(text), public.add_member(uuid, text) to service_role;
create extension if not exists pg_cron;
create extension if not exists pg_net;
-- 18 og 19 UTC dekker sommer- og vintertid. Funksjonen sender bare når klokka er 20 i Oslo.
select cron.schedule('gympack', '0 18,19 * * *', $$
  select net.http_post(url := 'https://qandodylvyatrwsadxco.supabase.co/functions/v1/remind',
    headers := jsonb_build_object('content-type', 'application/json', 'x-cron-secret', (select cron_secret from private.settings)), body := '{}'::jsonb) $$);
