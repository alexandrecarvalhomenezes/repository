-- 015: which vehicles a company serves, by brand and by type.
-- The owner's search shows only the companies that serve the brand and the type of the current vehicle.
--   brands = '{}'         -> every brand
--   vehicle_types = '{}'  -> not informed (shown for every type)

alter table shops add column vehicle_types text[] not null default '{}';
alter table shops add constraint shop_vehicle_types_known
  check (vehicle_types <@ array['carro', 'moto', 'caminhao', 'van', 'onibus', 'outro'] and cardinality(vehicle_types) <= 6 and array_position(vehicle_types, null) is null);
alter table shops add constraint shop_brands_size
  check (cardinality(brands) <= 80 and array_position(brands, null) is null and length(array_to_string(brands, '')) <= 4000);

-- The result has a new column, so the function is created again.
drop function public.shops_public(text, uuid);
create function public.shops_public(p_q text default null, p_id uuid default null)
returns table (id uuid, trade_name text, street text, number text, district text, city text, state text, lat double precision, lng double precision,
               specialties text[], brands text[], vehicle_types text[], hours jsonb, opening_hours text, about text, photos text[], founder boolean,
               n bigint, stars numeric, attendance numeric, service numeric, agility numeric, punctuality numeric, score numeric)
language sql stable security definer set search_path = public, private as $$
  with r as (
    select sv.shop_id, count(*) n, avg(rt.attendance) a, avg(rt.service) s, avg(rt.proactivity) g, avg(rt.punctuality) p,
           avg(rt.after_two_days) d, avg((sv.invoice_status = 'verificada')::int) inv, bool_or(rt.shop_reply is not null) rep
    from services sv join ratings rt on rt.service_id = sv.id where sv.status = 'confirmado' group by sv.shop_id
  ), m as (
    select shop_id, array_agg(storage_path order by position, id) photos from shop_media where kind = 'foto' group by shop_id
  )
  select sh.id, sh.trade_name, sh.street, sh.number, sh.district, sh.city, sh.state::text, sh.lat, sh.lng,
         sh.specialties, sh.brands, sh.vehicle_types, sh.hours, sh.opening_hours, sh.about, coalesce(m.photos, '{}'), sh.founder,
         coalesce(r.n, 0), round((r.a + r.s + r.g + r.p) / 4, 2), round(r.a, 1), round(r.s, 1), round(r.g, 1), round(r.p, 1),
         -- same formula as private.shop_ranking, plus a small bonus for a complete profile
         round(((coalesce(((r.a + r.s + r.g + r.p) / 4 + coalesce(r.d, (r.a + r.s + r.g + r.p) / 4)) / 2, 0) * coalesce(r.n, 0) + 4.2 * 20) / (coalesce(r.n, 0) + 20))
           + 0.15 * coalesce(r.inv, 0) + case when r.rep then 0.05 else 0 end
           + case when m.photos is not null and sh.hours <> '{}' and sh.lat is not null then 0.05 else 0 end, 3)
  from shops sh left join r on r.shop_id = sh.id left join m on m.shop_id = sh.id
  where sh.status = 'aprovada' and (p_id is null or sh.id = p_id)
    and (coalesce(trim(p_q), '') = '' or not exists (
      select 1 from unnest(string_to_array(vehref_norm(trim(p_q)), ' ')) w
      where w <> '' and position(w in vehref_norm(concat_ws(' ', sh.trade_name, sh.district, sh.city, sh.state))) = 0))
  order by 24 desc, sh.trade_name
  limit 500
$$;

revoke all on function public.shops_public(text, uuid) from public, anon;
grant execute on function public.shops_public(text, uuid) to authenticated;

create or replace function public.staff_edit_shop(p_id uuid, p_changes jsonb, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s shops; n shops; r text := private.reason(p_reason); d jsonb;
begin
  perform private.staff();
  select * into s from shops where id = p_id for update;
  if s.id is null then raise exception 'Empresa não encontrada.'; end if;
  n := jsonb_populate_record(s, private.pick(p_changes, array['legal_name', 'trade_name', 'cnpj', 'state_registration', 'phone', 'email', 'cep', 'street', 'number', 'district', 'city', 'state', 'lat', 'lng', 'specialties', 'brands', 'vehicle_types', 'about']));
  if n.legal_name is null or n.trade_name is null or n.phone is null or n.email is null or n.cep is null or n.street is null or n.number is null or n.district is null or n.city is null or n.state is null then
    raise exception 'Preencha todos os dados obrigatórios da empresa.';
  end if;
  if n.cnpj is distinct from s.cnpj then
    if n.cnpj is null or n.cnpj !~ '^[0-9]{14}$' then raise exception 'Confira o CNPJ.'; end if;
    if exists (select 1 from shops where cnpj = n.cnpj) then raise exception 'Já existe outra empresa com este CNPJ.'; end if;
  end if;
  n.specialties := coalesce(n.specialties, '{}'); n.brands := coalesce(n.brands, '{}'); n.vehicle_types := coalesce(n.vehicle_types, '{}');
  d := private.diff(to_jsonb(s), to_jsonb(n));
  if d = '{}' then raise exception 'Informe o que mudou.'; end if;
  update shops set (legal_name, trade_name, cnpj, state_registration, phone, email, cep, street, number, district, city, state, lat, lng, specialties, brands, vehicle_types, about)
    = (n.legal_name, n.trade_name, n.cnpj, n.state_registration, n.phone, n.email, n.cep, n.street, n.number, n.district, n.city, n.state, n.lat, n.lng, n.specialties, n.brands, n.vehicle_types, n.about) where id = p_id;
  perform private.log('Corrigiu os dados da empresa', 'oficina', n.trade_name, r, d, null, s.account_id, p_id);
end $$;
