-- GymPack: tabeller og tilgang. Kjøres én gang i et tomt prosjekt.
create schema if not exists private;
revoke all on schema private from public;
create table private.settings(
  id int primary key default 1 check (id = 1),
  join_code text not null default substr(replace(gen_random_uuid()::text, '-', ''), 1, 10),
  cron_secret text not null default replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
  vapid_public text, vapid_private text);
insert into private.settings default values;

create table public.members(user_id uuid primary key references auth.users on delete cascade, joined_at timestamptz not null default now());
create table public.docs(
  path text primary key check (length(path) < 300),
  data jsonb not null check (octet_length(data::text) < 262144),
  updated_at timestamptz not null default now());
create table public.push_subs(
  endpoint text primary key check (endpoint like 'https://%'),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  sub jsonb not null);
alter table public.members enable row level security;
alter table public.docs enable row level security;
alter table public.push_subs enable row level security;
revoke all on public.members, public.docs, public.push_subs from anon, authenticated;
grant select on public.members to authenticated;
grant select, insert, update, delete on public.docs, public.push_subs to authenticated;
grant all on public.members, public.docs, public.push_subs to service_role;

create function public.is_member() returns boolean language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.members where user_id = auth.uid()) $$;
-- Alle tre leser alt, unntatt private målinger. Hver skriver bare sitt eget.
create function public.can_read(p text) returns boolean language sql stable set search_path = '' as
$$ select public.is_member() and (p not like 'data/%' or split_part(p, '/', 3) = auth.uid()::text) $$;
create function public.can_write(p text) returns boolean language sql stable set search_path = '' as
$$ select public.is_member() and (p = 'config/season'
  or (split_part(p, '/', 1) in ('players','workouts','likes','measures','meals','comments','chat') and split_part(p, '/', 2) = auth.uid()::text)
  or (p like 'data/users/%' and split_part(p, '/', 3) = auth.uid()::text)) $$;
create policy r on public.docs for select to authenticated using (public.can_read(path));
create policy i on public.docs for insert to authenticated with check (public.can_write(path));
create policy u on public.docs for update to authenticated using (public.can_write(path)) with check (public.can_write(path));
create policy d on public.docs for delete to authenticated using (public.can_write(path));
create policy r on public.members for select to authenticated using (user_id = auth.uid());
create policy own on public.push_subs for all to authenticated using (user_id = auth.uid() and public.is_member()) with check (user_id = auth.uid() and public.is_member());

-- Bli med: riktig gruppekode, og aldri flere enn tre.
create function public.join_group(code text) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then return false; end if;
  if public.is_member() then return true; end if;
  perform 1 from private.settings where id = 1 for update;
  if (select count(*) from public.members) >= 3 then return false; end if;
  if not exists(select 1 from private.settings where join_code = lower(trim(code))) then perform pg_sleep(1); return false; end if;
  insert into public.members(user_id) values (auth.uid());
  return true;
end $$;
-- Bare for påminnelsesfunksjonen
create function public.remind_settings(pub text default null, priv text default null) returns json language plpgsql security definer set search_path = '' as $$
begin
  if pub is not null then update private.settings set vapid_public = pub, vapid_private = priv where vapid_public is null; end if;
  return (select row_to_json(s) from (select cron_secret, vapid_public, vapid_private from private.settings) s);
end $$;
revoke execute on function public.is_member(), public.can_read(text), public.can_write(text), public.join_group(text), public.remind_settings(text, text) from public, anon, authenticated;
grant execute on function public.is_member(), public.can_read(text), public.can_write(text), public.join_group(text) to authenticated;
grant execute on function public.remind_settings(text, text) to service_role;

-- Bilder: lukket mappe, filnavnet starter med eierens id
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types) values ('photos', 'photos', false, 8388608, array['image/jpeg','image/png','image/webp']);
create policy photos_r on storage.objects for select to authenticated using (bucket_id = 'photos' and public.is_member());
create policy photos_i on storage.objects for insert to authenticated with check (bucket_id = 'photos' and public.is_member() and split_part(name, '_', 1) = auth.uid()::text);
create policy photos_d on storage.objects for delete to authenticated using (bucket_id = 'photos' and public.is_member() and split_part(name, '_', 1) = auth.uid()::text);

alter publication supabase_realtime add table public.docs;
