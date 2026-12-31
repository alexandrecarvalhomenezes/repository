-- O Meu Mecânico — a shop that registers a plate also records the vehicle type
-- (before this, a motorcycle added by a shop was stored as a car).
-- The parameter has a default, so an older app version keeps working.

drop function public.shop_add_plate(text, text, text, int, text);

create or replace function public.shop_add_plate(p_plate text, p_brand text default null, p_model text default null, p_year int default null, p_color text default null, p_type text default 'carro')
returns text language plpgsql security definer set search_path = public as $$
declare v_shop uuid := approved_shop_id(); v vehicles; l vehicle_links; v_name text;
begin
  select * into v from vehicles where vehicles.plate = p_plate for update;
  if v.plate is null then
    if p_plate !~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$' then raise exception 'Informe uma placa válida.'; end if;
    if coalesce(trim(p_brand), '') = '' or coalesce(trim(p_model), '') = '' then
      raise exception 'Informe a marca e o modelo do carro.';
    end if;
    insert into vehicles (plate, vehicle_type, brand, model, model_year, color, lookup_source)
      values (p_plate, coalesce(p_type, 'carro'), trim(p_brand), trim(p_model), p_year, nullif(trim(p_color), ''), 'manual') returning * into v;
  end if;
  select * into l from vehicle_links where shop_id = v_shop and vehicle_links.plate = p_plate;

  if v.owner_id is null then
    insert into vehicle_links (shop_id, plate, status) values (v_shop, p_plate, 'convite')
      on conflict (shop_id, plate) do update set status = 'convite', decided_at = null;
    insert into vehicle_invites (plate, shop_id) values (p_plate, v_shop)
      on conflict (plate, shop_id) do update set code = new_code(), created_at = now(), claimed_at = null, claimed_by = null
      where vehicle_invites.claimed_at is not null;
    return 'convite';
  end if;

  if l.status in ('ativo', 'pendente') then return l.status; end if;
  if l.status in ('recusado', 'removido') and l.decided_at > now() - interval '7 days' then
    raise exception 'O dono recusou o acesso há pouco tempo. Espere 7 dias para pedir de novo.';
  end if;
  insert into vehicle_links (shop_id, plate, status) values (v_shop, p_plate, 'pendente')
    on conflict (shop_id, plate) do update set status = 'pendente', requested_at = now(), decided_at = null;
  insert into notifications (user_id, kind, ref_id) values (v.owner_id, 'vinculo', p_plate);
  return 'pendente';
end $$;
revoke execute on function public.shop_add_plate(text, text, text, int, text, text) from public, anon;
grant execute on function public.shop_add_plate(text, text, text, int, text, text) to authenticated;

-- The app reads the catalog tables directly, so these helpers are not needed.
drop function public.veh_brands(text);
drop function public.veh_models(bigint, text);
