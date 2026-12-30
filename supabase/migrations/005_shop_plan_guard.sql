-- O Meu Mecânico — a shop cannot change its own plan or founder seal.
-- Run once, after 004 (already included at the end of supabase/schema.sql).
--
-- Before this, a signed-in shop could set plan = 'plus' or founder = true through the API.
-- Only staff, or a change made in the Supabase dashboard, may set them.
create or replace function public.shop_plan_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if is_staff() then return new; end if;
  if tg_op = 'INSERT' then
    new.plan := 'gratis';
    new.founder := false;
  elsif new.plan is distinct from old.plan or new.founder is distinct from old.founder then
    raise exception 'Só a equipe O Meu Mecânico muda o plano da empresa.';
  end if;
  return new;
end $$;
revoke execute on function public.shop_plan_guard() from public, anon, authenticated;
drop trigger if exists shop_plan_guard on shops;
create trigger shop_plan_guard before insert or update on shops
  for each row execute function public.shop_plan_guard();
