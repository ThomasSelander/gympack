-- Kjøres én gang etter 5-okter.sql. Auth sletter brukeren etter at Storage har fjernet bildene.
begin;

-- Hent neste parti av brukerens bildestier. Kun Edge Function har tilgang.
create function public.account_photos(uid uuid) returns table(name text)
language sql stable security definer set search_path = '' as $$
  select o.name from storage.objects o
  where o.bucket_id = 'photos' and split_part(o.name, '_', 1) = uid::text
  order by o.name limit 100
$$;
revoke execute on function public.account_photos(uuid) from public, anon, authenticated;
grant execute on function public.account_photos(uuid) to service_role;

-- Kjør i samme transaksjon som slettingen i Auth, før medlemskapet forsvinner.
-- Privat helsedata, abonnementer og Garmin-koblinger ryddes av eksisterende fremmednøkler/triggere.
create function private.account_cleanup() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.members where user_id = old.id) then
    perform 1 from private.settings where id = 1 for update;
    if exists (select 1 from public.members where user_id = old.id and is_owner) then
      update public.members set is_owner = true where user_id = (
        select user_id from public.members where user_id <> old.id order by joined_at, user_id limit 1
      );
    end if;
    update private.settings set join_code = substr(replace(gen_random_uuid()::text, '-', ''), 1, 10) where id = 1;
  end if;
  delete from public.docs
    where (split_part(path, '/', 1) in ('players', 'workouts', 'likes', 'measures', 'meals', 'comments', 'chat', 'health')
           and split_part(path, '/', 2) = old.id::text)
       or (path like 'data/users/%' and split_part(path, '/', 3) = old.id::text);
  return old;
end $$;
revoke execute on function private.account_cleanup() from public, anon, authenticated;
create trigger gympack_account_cleanup before delete on auth.users
  for each row execute function private.account_cleanup();
commit;
