-- Ekstra Garmin-tall er frivillige. De ligger under egne målinger, aldri i delt «health» eller «workouts».
begin;
alter table private.health add column insights boolean not null default false;

create or replace function public.health_status() returns json language sql stable security definer set search_path = '' as $$
  select json_build_object('on', h.user_id is not null, 'share', coalesce(h.share, false), 'garmin', h.garmin_secret is not null, 'garmin_at', h.garmin_at, 'garmin_err', h.garmin_err,
    'auto', h.auto, 'insights', h.insights, 'apple', h.apple_hash is not null, 'apple_at', h.apple_at) from (select 1) x left join private.health h on h.user_id = auth.uid() where public.is_member() $$;

create function public.health_insights(show boolean) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_member() or show is null then return false; end if;
  update private.health set insights = show, garmin_try = case when show and not insights then null else garmin_try end
    where user_id = auth.uid() and garmin_secret is not null;
  return found;
end $$;
revoke execute on function public.health_insights(boolean) from public, anon;
grant execute on function public.health_insights(boolean) to authenticated;

create function private.insights_cleanup() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' or new.garmin_secret is null or not new.insights then
    delete from public.docs where path like 'data/users/' || old.user_id::text || '/garmin-%';
    if tg_op <> 'DELETE' then new.insights := false; end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end $$;
revoke execute on function private.insights_cleanup() from public, anon, authenticated;
create trigger insights_cleanup before delete or update of garmin_secret, insights on private.health
  for each row when (old.insights) execute function private.insights_cleanup();

-- Bare synkroniseringstjenesten. Lås og kontroller samtykket på nytt etter henting hos Garmin.
create function public.garmin_private(uid uuid, entries jsonb default null) returns boolean language plpgsql security definer set search_path = '' as $$
declare item record; workouts boolean; payload jsonb;
begin
  select auto into workouts from private.health where user_id = uid and insights and garmin_secret is not null for update;
  if not found then return false; end if;
  for item in select * from jsonb_each(entries) loop
    if item.key ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then
      payload := item.value || jsonb_build_object('day', item.key);
    elsif item.key ~ '^g[0-9]+$' and workouts then
      -- Ikke lagre informasjon om økter som er slettet eller hoppet over.
      perform 1 from public.docs where path = 'workouts/' || uid::text || '/items/' || item.key and data->>'src' = 'garmin' for share;
      if not found then continue; end if;
      payload := item.value;
    else continue;
    end if;
    insert into public.docs(path, data, updated_at) values ('data/users/' || uid::text || '/garmin-' || item.key, payload, now())
      on conflict (path) do update set data = docs.data || excluded.data, updated_at = now()
        where docs.data is distinct from docs.data || excluded.data;
  end loop;
  return true;
end $$;
revoke execute on function public.garmin_private(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.garmin_private(uuid, jsonb) to service_role;

create function private.garmin_workout_cleanup() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.docs where path = 'data/users/' || split_part(old.path, '/', 2) || '/garmin-' || split_part(old.path, '/', 4);
  return old;
end $$;
revoke execute on function private.garmin_workout_cleanup() from public, anon, authenticated;
create trigger garmin_workout_cleanup after delete on public.docs
  for each row when (old.path ~ '^workouts/[0-9a-f-]+/items/g[0-9]+$') execute function private.garmin_workout_cleanup();
commit;
