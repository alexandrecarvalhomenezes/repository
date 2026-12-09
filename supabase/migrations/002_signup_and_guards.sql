-- O Meu Mecânico — signup and account guards.
-- Run once in the Supabase SQL Editor (already included at the end of supabase/schema.sql).
--
-- 1. A profile row is created automatically when someone signs up (email confirmation means the
--    browser has no session yet, so the app cannot insert it itself).
-- 2. Nobody can change their own account kind (e.g. turn themselves into staff).
-- 3. A shop always starts "em_analise" and only staff can change its status.
-- 4. Only accounts of kind "shop" can register a shop.

-- 1) profile on signup
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, kind, full_name, phone)
  values (
    new.id,
    case when new.raw_user_meta_data->>'kind' = 'shop' then 'shop'::account_kind else 'owner'::account_kind end,
    nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
    nullif(trim(new.raw_user_meta_data->>'phone'), '')
  )
  on conflict (id) do nothing;
  return new;
end $$;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- 2) profiles: read and edit only your own row; the kind is locked
drop policy if exists "own profile" on profiles;
drop policy if exists "read own profile" on profiles;
drop policy if exists "edit own profile" on profiles;
create policy "read own profile" on profiles for select to authenticated
  using (id = (select auth.uid()) or (select is_staff()));
create policy "edit own profile" on profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

create or replace function public.profile_kind_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  -- Changes made in the Supabase dashboard or SQL Editor (not through the app) are always allowed.
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if new.kind is distinct from old.kind and not is_staff() then
    raise exception 'O tipo de conta não pode ser alterado.';
  end if;
  return new;
end $$;
revoke execute on function public.profile_kind_guard() from public, anon, authenticated;
drop trigger if exists profile_kind_guard on profiles;
create trigger profile_kind_guard before update on profiles
  for each row execute function public.profile_kind_guard();

-- 3 and 4) shops: status is staff-only, and only shop accounts register a shop
create or replace function public.shop_status_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  -- Changes made in the Supabase dashboard or SQL Editor (not through the app) are always allowed.
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if is_staff() then return new; end if;
  if tg_op = 'INSERT' then
    if (select kind from profiles where id = auth.uid()) is distinct from 'shop' then
      raise exception 'Só contas de oficina podem cadastrar uma oficina.';
    end if;
    new.status := 'em_analise';
  elsif new.status is distinct from old.status then
    raise exception 'Só a equipe O Meu Mecânico muda a situação da oficina.';
  end if;
  return new;
end $$;
revoke execute on function public.shop_status_guard() from public, anon, authenticated;
drop trigger if exists shop_status_guard on shops;
create trigger shop_status_guard before insert or update on shops
  for each row execute function public.shop_status_guard();
