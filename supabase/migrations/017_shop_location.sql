-- 017: the point of each company on the map.
--   * the point must be inside Brazil, and a company is approved only with it;
--   * when an approved company moves the point (200 m or more) or changes the address, the team gets it in the queue
--     and either accepts it or puts the last checked place back.

update shops set lat = null, lng = null where (lat is null) <> (lng is null) or lat not between -34 and 6 or lng not between -75 and -28;
alter table shops add constraint shop_point_in_brazil
  check ((lat is null and lng is null) or (lat is not null and lng is not null and lat between -34 and 6 and lng between -75 and -28));
alter table shops add column checked_location jsonb;            -- last place the team checked: point and address
alter table shops add column location_changed_at timestamptz;   -- waiting for the team since

create function private.km_between(a_lat double precision, a_lng double precision, b_lat double precision, b_lng double precision)
returns double precision language sql immutable as $$
  select 12742 * asin(least(1, sqrt(sin(radians(b_lat - a_lat) / 2) ^ 2 + cos(radians(a_lat)) * cos(radians(b_lat)) * sin(radians(b_lng - a_lng) / 2) ^ 2)))
$$;
create function private.km_text(p_from jsonb, p_lat double precision, p_lng double precision) returns text language sql immutable set search_path = private as $$
  select case when d >= 0.2 then case when d < 1 then round(d * 1000) || ' m' else replace(round(d::numeric, 1)::text, '.', ',') || ' km' end end
  from (select km_between((p_from->>'lat')::float8, (p_from->>'lng')::float8, p_lat, p_lng) d) x
$$;
create function private.shop_address(s public.shops) returns text language sql immutable as $$
  select concat_ws('|', trim(s.cep), lower(trim(s.street)), lower(trim(s.number)), lower(trim(s.district)), lower(trim(s.city)), s.state)
$$;
create function private.shop_place(s public.shops) returns jsonb language sql immutable as $$
  select jsonb_build_object('lat', s.lat, 'lng', s.lng, 'cep', s.cep, 'street', s.street, 'number', s.number, 'district', s.district, 'city', s.city, 'state', s.state)
$$;
update shops s set checked_location = private.shop_place(s) where s.status = 'aprovada';

create function public.shop_location_guard() returns trigger language plpgsql security definer set search_path = public, private as $$
declare v_team boolean := is_staff() or (select auth.uid()) is null;   -- the team, or the database itself
        v_moved boolean;
begin
  if tg_op = 'INSERT' then
    new.location_changed_at := null;
    new.checked_location := case when new.status = 'aprovada' and v_team then private.shop_place(new) end;
    return new;
  end if;
  if new.cnpj like 'excluida-%' then   -- deleted account: no address is kept
    new.checked_location := null;
    new.location_changed_at := null;
    return new;
  end if;
  if new.status = 'aprovada' and old.status <> 'aprovada' then
    if new.lat is null then raise exception 'Falta o ponto no mapa. Peça para a empresa marcar ou use o ponto do endereço.'; end if;
    new.checked_location := private.shop_place(new);
    new.location_changed_at := null;
    return new;
  end if;
  v_moved := (new.lat, new.lng) is distinct from (old.lat, old.lng) or private.shop_address(new) <> private.shop_address(old);
  if v_team then
    if v_moved then new.checked_location := private.shop_place(new); new.location_changed_at := null; end if;
    return new;
  end if;
  -- the company cannot write the team's columns
  new.checked_location := old.checked_location;
  new.location_changed_at := old.location_changed_at;
  if not v_moved or new.status <> 'aprovada' then return new; end if;
  if new.lat is null and new.account_id is not null then raise exception 'Marque o ponto da empresa no mapa.'; end if;
  new.location_changed_at := case
    when private.km_text(new.checked_location, new.lat, new.lng) is not null
      or private.shop_address(new) <> private.shop_address(jsonb_populate_record(new, new.checked_location))
    then coalesce(old.location_changed_at, now()) end;
  return new;
end $$;
revoke execute on function public.shop_location_guard() from public, anon, authenticated;
create trigger shop_location_guard before insert or update on shops for each row execute function public.shop_location_guard();

-- Same as before; now marking the point also sends the registration back to the queue.
create or replace function public.shop_review_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if tg_op = 'INSERT' then new.review_note := null; return new; end if;
  new.review_note := old.review_note;
  if old.status = 'em_analise' and (new.legal_name, new.trade_name, new.cnpj, new.state_registration, new.phone, new.email, new.cep, new.street, new.number, new.district, new.city, new.state, new.lat, new.lng)
     is distinct from (old.legal_name, old.trade_name, old.cnpj, old.state_registration, old.phone, old.email, old.cep, old.street, old.number, old.district, old.city, old.state, old.lat, old.lng) then
    new.review_note := null;
  end if;
  return new;
end $$;

create function public.staff_check_location(p_id uuid, p_ok boolean, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s shops; o shops; r text := nullif(left(trim(p_reason), 500), '');
begin
  perform private.staff();
  if p_ok is null then raise exception 'Informe a decisão.'; end if;
  if not p_ok then r := private.reason(p_reason); end if;
  select * into s from shops where id = p_id for update;
  if s.location_changed_at is null then raise exception 'Esta mudança já foi conferida.'; end if;
  if p_ok then
    update shops set checked_location = private.shop_place(s), location_changed_at = null where id = p_id;
  else
    o := jsonb_populate_record(s, s.checked_location);
    update shops set (lat, lng, cep, street, number, district, city, state) = (o.lat, o.lng, o.cep, o.street, o.number, o.district, o.city, o.state),
      location_changed_at = null where id = p_id;
    perform private.tell(s.account_id, p_id::text, 'O endereço da empresa voltou ao anterior', r, '/empresa/dados');
  end if;
  perform private.log(case when p_ok then 'Conferiu o novo local da empresa' else 'Voltou o local da empresa ao anterior' end, 'oficina', s.trade_name, r,
    private.diff(case when p_ok then s.checked_location else private.shop_place(s) end, case when p_ok then private.shop_place(s) else s.checked_location end), null, s.account_id, p_id);
end $$;
revoke execute on function public.staff_check_location(uuid, boolean, text) from public, anon;
grant execute on function public.staff_check_location(uuid, boolean, text) to authenticated;

create or replace function public.staff_queue()
returns table (kind text, id text, since timestamptz, plate text, car text, person_id uuid, person text, shop_id uuid, shop text, service_id uuid, title text, detail text)
language plpgsql stable security definer set search_path = public, private as $$
#variable_conflict use_column
begin
  perform private.staff();
  return query
  with q as (
    select 'suporte' k, t.id::text i, t.updated_at s, t.plate pl, t.user_id pe, (select x.id from shops x where x.account_id = t.user_id) sh, t.service_id sv, t.subject ti,
           (select m.body from support_messages m where m.ticket_id = t.id order by m.id desc limit 1) de
      from support_tickets t where t.status = 'aberto'
    union all
    select 'empresa', s.id::text, s.created_at, null, s.account_id, s.id, null, 'Conferir cadastro da empresa', s.legal_name || ' · CNPJ ' || s.cnpj
      from shops s where s.status = 'em_analise' and s.review_note is null
    union all
    select 'contestacao', s.id::text, s.created_at, s.plate, s.owner_id, s.shop_id, s.id, 'Dono contestou o serviço', coalesce(s.contest_note, s.work_done)
      from services s where s.status = 'contestado'
    union all
    select 'km', c.id::text, c.created_at, o.plate, c.requested_by, null, null, 'Pedido de correção de km', c.reason
      from km_corrections c join odometer_readings o on o.id = c.reading_id where c.status = 'pendente'
    union all
    select 'nota', s.id::text, s.created_at, s.plate, s.owner_id, s.shop_id, s.id, 'Conferir nota fiscal', s.work_done
      from services s where s.invoice_status = 'analise' and s.status not in ('contestado', 'anulado')
    union all
    select 'cobertura', c.id::text, c.created_at, c.plate, c.owner_id, null, null, case c.kind when 'seguro' then 'Conferir seguro' else 'Conferir proteção veicular' end, c.provider_name
      from vehicle_coverages c where c.status = 'em_analise'
    union all
    select 'comprovante', p.id::text, p.created_at, c.plate, c.owner_id, null, null, 'Conferir comprovante de pagamento', c.provider_name || ' · ' || to_char(p.ref_month, 'MM/YYYY')
      from coverage_payments p join vehicle_coverages c on c.id = p.coverage_id where p.status = 'em_analise' and c.status <> 'cancelada'
    union all
    select 'km_menor', o.id::text, o.created_at, o.plate, s.owner_id, s.shop_id, s.id, 'Km menor que a anterior', coalesce(o.note, 'Sem explicação')
      from odometer_readings o left join services s on s.id = o.service_id
      where o.flagged and o.reviewed_at is null and o.voided_at is null
    union all
    select 'plano', r.id::text, r.created_at, null, s.account_id, s.id, null, 'Empresa quer o plano ' || initcap(r.plan), 'Plano atual: ' || s.plan
      from plan_requests r join shops s on s.id = r.shop_id where r.handled_at is null
    union all
    select 'indicacao', g.id::text, g.created_at, null, g.user_id, null, null, 'Convidar oficina indicada: ' || g.name, concat_ws(' · ', g.phone, g.city)
      from shop_suggestions g where g.handled_at is null
    union all
    select 'ponto', s.id::text, s.location_changed_at, null, s.account_id, s.id, null, 'Empresa mudou de endereço ou de ponto no mapa',
           concat_ws(' · ', 'O ponto andou ' || private.km_text(s.checked_location, s.lat, s.lng), case when private.shop_address(s) is distinct from private.shop_address(jsonb_populate_record(s, s.checked_location)) then 'Endereço novo' end)
      from shops s where s.location_changed_at is not null and s.status = 'aprovada'
  )
  select q.k, q.i, q.s, q.pl, (select v.brand || ' ' || v.model from vehicles v where v.plate = q.pl), q.pe,
         (select p.full_name from profiles p where p.id = q.pe), q.sh, (select x.trade_name from shops x where x.id = q.sh), q.sv, q.ti, left(q.de, 200)
  from q order by q.s limit 500;
end $$;
