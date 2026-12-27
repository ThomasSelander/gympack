-- Åpen gruppe med invitasjon. Den første som blir med, eier gruppa og kan invitere, bytte lenke og fjerne folk.
alter table public.members add column is_owner boolean not null default false;
create or replace function public.code_ok(code text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if exists(select 1 from private.settings where join_code = lower(trim(code))) then return true; end if;
  perform pg_sleep(1); return false;
end $$;
create or replace function public.add_member(uid uuid, code text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from private.settings where id = 1 for update;
  if not exists(select 1 from private.settings where join_code = lower(trim(code))) then return false; end if;
  insert into public.members(user_id, is_owner) values (uid, not exists(select 1 from public.members)) on conflict do nothing;
  return true;
end $$;
create or replace function public.join_group(code text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return false; end if;
  if public.is_member() then return true; end if;
  if not public.code_ok(code) then return false; end if;
  return public.add_member(auth.uid(), code);
end $$;
create function public.is_owner() returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.members where user_id = auth.uid() and is_owner) $$;
create function public.invite_code(fresh boolean default false) returns text language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_owner() then return null; end if;
  if fresh then update private.settings set join_code = substr(replace(gen_random_uuid()::text, '-', ''), 1, 10) where id = 1; end if;
  return (select join_code from private.settings where id = 1);
end $$;
create function public.remove_member(uid uuid) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_owner() or uid = auth.uid() then return false; end if;
  delete from public.members where user_id = uid;
  delete from public.push_subs where user_id = uid;
  delete from public.docs where path = 'players/' || uid::text;
  update private.settings set join_code = substr(replace(gen_random_uuid()::text, '-', ''), 1, 10) where id = 1;
  return true;
end $$;
revoke execute on function public.is_owner(), public.invite_code(boolean), public.remove_member(uuid) from public, anon, authenticated;
grant execute on function public.is_owner(), public.invite_code(boolean), public.remove_member(uuid) to authenticated;
