-- The owner may also add the odometer, to keep the reminders up to date.
-- An owner reading never counts as verified: it carries its own source ('proprietario').
-- No reading is ever deleted and the car's current km never goes down by itself. For a typing mistake the
-- owner sends an explanation, and only the team may annul the reading, which stays in the history as annulled.
-- A shop that reads less than what is recorded, by a shop or by the owner, has to explain it.

alter table odometer_readings drop constraint odometer_readings_source_check;
alter table odometer_readings add constraint odometer_readings_source_check check (source in ('oficina', 'proprietario'));
alter table odometer_readings add column created_by uuid references profiles on delete set null;
alter table odometer_readings add constraint owner_reading_has_no_proof
  check (source = 'oficina' or (service_id is null and photo_path is null and not photo_verified));
alter table odometer_readings alter column created_at set default clock_timestamp();   -- two readings never tie
alter table odometer_readings add column voided_at timestamptz;                            -- annulled by the team
alter table odometer_readings add constraint only_owner_reading_voided check (voided_at is null or source = 'proprietario');
create index odometer_readings_created_by on odometer_readings (created_by);
-- who typed it is not shown to shops or to the next owner
revoke select on odometer_readings from anon, authenticated;
grant select (id, plate, km, read_on, source, photo_path, photo_verified, service_id, note, flagged, created_at, voided_at) on odometer_readings to authenticated;

create table km_corrections (
  id uuid primary key default gen_random_uuid(),
  reading_id uuid not null references odometer_readings on delete cascade,
  requested_by uuid references profiles on delete set null,
  reason text not null check (length(trim(reason)) between 10 and 500),
  status text not null default 'pendente' check (status in ('pendente', 'aceita', 'recusada')),
  answer text check (length(answer) <= 500),
  decided_by uuid references profiles on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default clock_timestamp()
);
create unique index km_corrections_one_open on km_corrections (reading_id) where status = 'pendente';
create index km_corrections_reading on km_corrections (reading_id, created_at desc);
create index km_corrections_requested_by on km_corrections (requested_by);
create index km_corrections_decided_by on km_corrections (decided_by);
alter table km_corrections enable row level security;
revoke insert, update, delete on km_corrections from anon, authenticated;    -- written only by the functions below
create policy "staff reads km corrections" on km_corrections for select to authenticated using ((select is_staff()));

alter table vehicles add column odometer_source text check (odometer_source in ('oficina', 'proprietario'));
alter table vehicles disable trigger user;
update vehicles set odometer_source = 'oficina' where odometer_km is not null;
alter table vehicles enable trigger user;

create or replace function public.lock_odometer() returns trigger language plpgsql set search_path = public as $$
begin
  if (new.odometer_km is distinct from old.odometer_km or new.odometer_source is distinct from old.odometer_source)
     and current_setting('role', true) <> 'postgres' and pg_trigger_depth() < 2 then
    raise exception 'Use a tela de quilometragem para atualizar a km.';
  end if;
  return new;
end $$;

create or replace function public.vehicle_insert_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then new.odometer_km := null; new.odometer_source := null; end if;
  return new;
end $$;

-- The least a shop may record without explaining. An owner reading made after the date of the service
-- does not count: a shop may write down last week's service today.
create or replace function private.km_floor(p_plate text, p_on date) returns int
language sql stable security definer set search_path = public as $$
  select max(km) from odometer_readings
  where plate = p_plate and voided_at is null and (source = 'oficina' or read_on <= p_on)
$$;

create or replace function public.check_odometer() returns trigger language plpgsql security definer set search_path = public as $$
declare top int;
begin
  if new.source = 'oficina' then
    top := private.km_floor(new.plate, new.read_on);
    if top is not null and new.km < top then
      if coalesce(trim(new.note), '') = '' then
        raise exception 'Quilometragem % menor que o ultimo registro (% km)', new.km, top;
      end if;
      new.flagged := true;
    end if;
  else
    select odometer_km into top from vehicles where plate = new.plate;
    if new.km < top then
      raise exception 'A quilometragem não pode ser menor que a atual (% km).', top;
    end if;
  end if;
  return new;
end $$;

create or replace function public.refresh_odometer() returns trigger
language plpgsql security definer set search_path = public, private as $$
declare v_plate text := case when tg_op = 'DELETE' then old.plate else new.plate end; v_shop int; v_owner int;
begin
  select max(km) into v_shop from odometer_readings where plate = v_plate and source = 'oficina';
  select max(km) into v_owner from odometer_readings where plate = v_plate and source = 'proprietario' and voided_at is null;
  update vehicles set odometer_km = greatest(v_shop, v_owner),
         odometer_source = case when v_owner > coalesce(v_shop, 0) then 'proprietario' when v_shop is not null then 'oficina' end
    where plate = v_plate;
  return null;
end $$;
create trigger odometer_refresh after insert or delete or update of voided_at on odometer_readings
  for each row execute function public.refresh_odometer();

create or replace function public.add_owner_km(p_plate text, p_km int)
returns void language plpgsql security definer set search_path = public as $$
declare v vehicles; me uuid := (select auth.uid());
begin
  select * into v from vehicles where plate = p_plate and owner_id = me for update;
  if v.plate is null then raise exception 'Só o dono do carro adiciona a quilometragem por aqui.'; end if;
  if p_km is null or p_km < 1 or p_km > 2000000 then raise exception 'Informe uma quilometragem válida.'; end if;
  if p_km < v.odometer_km then
    raise exception 'A quilometragem não pode ser menor que a atual (% km). Se o painel foi trocado, a oficina registra com explicação.',
      replace(to_char(v.odometer_km, 'FM999,999,999'), ',', '.');
  end if;
  if (select count(*) from odometer_readings where plate = p_plate and source = 'proprietario' and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Você já atualizou a km várias vezes hoje. Tente amanhã.';
  end if;
  insert into odometer_readings (plate, km, read_on, source, created_by)
    values (p_plate, p_km, (now() at time zone 'America/Sao_Paulo')::date, 'proprietario', me);
end $$;

-- For typing mistakes: the owner explains, the team decides. The reading keeps counting until then.
create or replace function public.request_km_correction(p_reading uuid, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare o odometer_readings; me uuid := (select auth.uid());
begin
  select r.* into o from odometer_readings r join vehicles v on v.plate = r.plate
    where r.id = p_reading and v.owner_id = me and r.source = 'proprietario' for update of r;
  if o.id is null then raise exception 'Só dá para pedir correção de uma quilometragem adicionada pelo proprietário do seu carro.'; end if;
  if o.voided_at is not null then raise exception 'Este registro já foi anulado pela equipe.'; end if;
  if p_reason is null or length(trim(p_reason)) < 10 then raise exception 'Explique o que aconteceu, com pelo menos 10 letras.'; end if;
  if exists (select 1 from km_corrections where reading_id = p_reading and status = 'pendente') then
    raise exception 'A equipe já está analisando este registro.';
  end if;
  if (select count(*) from km_corrections where reading_id = p_reading) >= 3 then
    raise exception 'A equipe já respondeu três pedidos sobre este registro.';
  end if;
  insert into km_corrections (reading_id, requested_by, reason) values (p_reading, me, left(trim(p_reason), 500));
end $$;

-- Team only (or the database console, where there is no signed-in person).
create or replace function public.decide_km_correction(p_id uuid, p_accept boolean, p_answer text)
returns void language plpgsql security definer set search_path = public, private as $$
declare c km_corrections; o odometer_readings; me uuid := (select auth.uid());
begin
  if me is not null and not is_staff() then raise exception 'Só a equipe decide pedidos de correção.'; end if;
  if p_accept is null or coalesce(trim(p_answer), '') = '' then raise exception 'Informe a decisão e a resposta para o proprietário.'; end if;
  select * into c from km_corrections where id = p_id and status = 'pendente' for update;
  if c.id is null then raise exception 'Este pedido já foi respondido.'; end if;
  update km_corrections set status = case when p_accept then 'aceita' else 'recusada' end, answer = left(trim(p_answer), 500),
         decided_by = me, decided_at = now() where id = p_id;
  select * into o from odometer_readings where id = c.reading_id;
  if p_accept then
    update odometer_readings set voided_at = now() where id = o.id;
    -- a shop reading marked as a reduction only because of the annulled one is no longer a reduction
    update odometer_readings s set flagged = false
      where s.plate = o.plate and s.flagged and s.created_at > o.created_at
        and not exists (select 1 from odometer_readings e where e.plate = s.plate and e.voided_at is null and e.created_at < s.created_at
                        and e.km > s.km and (e.source = 'oficina' or e.read_on <= s.read_on));
  end if;
  perform private.notify((select owner_id from vehicles where plate = o.plate),
    case when p_accept then 'km_correcao_aceita' else 'km_correcao_recusada' end, o.id::text, now(),
    jsonb_build_object('plate', o.plate, 'km', o.km));
end $$;

drop function public.km_history(text);
create function public.km_history(p_plate text)
returns table (id uuid, km int, read_on date, shop_name text, photo_path text, note text, flagged boolean, by_owner boolean, mismatch boolean,
               voided boolean, request text, answer text)
language sql stable security definer set search_path = public, private as $$
  select o.id, o.km, o.read_on, sh.trade_name, o.photo_path, o.note, o.flagged, o.source = 'proprietario',
         -- a later shop reading came out lower than what the owner typed
         o.source = 'proprietario' and o.voided_at is null and exists (select 1 from odometer_readings s where s.plate = o.plate and s.source = 'oficina'
           and s.read_on >= o.read_on and s.created_at > o.created_at and s.km < o.km),
         o.voided_at is not null, c.status, case when c.requested_by = (select auth.uid()) then c.answer end
  from odometer_readings o join vehicles v on v.plate = o.plate left join services s on s.id = o.service_id left join shops sh on sh.id = s.shop_id
  left join lateral (select k.status, k.answer, k.requested_by from km_corrections k where k.reading_id = o.id order by k.created_at desc limit 1) c on true
  where o.plate = p_plate and v.owner_id = (select auth.uid()) order by o.read_on desc, o.created_at desc
$$;

drop function public.shop_plate_status(text);
create function public.shop_plate_status(p_plate text)
returns table (plate text, brand text, model text, model_year int, color text, has_owner boolean, link_status text, odometer_km int, odometer_source text, shop_km int)
language plpgsql stable security definer set search_path = public as $$
declare v_shop uuid := approved_shop_id();
begin
  return query
    select v.plate, v.brand, v.model, v.model_year, v.color, v.owner_id is not null, l.status,
           case when x.can then v.odometer_km end, case when x.can then v.odometer_source end,
           case when x.can then (select max(o.km) from odometer_readings o where o.plate = v.plate and o.source = 'oficina') end
    from vehicles v left join vehicle_links l on l.plate = v.plate and l.shop_id = v_shop
    cross join lateral (select coalesce(l.status = 'ativo' or (l.status = 'convite' and v.owner_id is null), false) can) x
    where v.plate = p_plate;
end $$;

-- Same as before; the mark of a reduction now follows the reading, which the team may clear.
create or replace function public.shop_car_history(p_plate text)
returns table (id uuid, service_date date, category text, odometer_km int, odometer_flagged boolean, problem text, work_done text,
               parts text, status text, invoice_status text, declared boolean, is_mine boolean)
language sql stable security definer set search_path = public as $$
  select s.id, s.service_date, s.category, s.odometer_km,
         exists (select 1 from odometer_readings o where o.service_id = s.id and o.flagged), s.problem, s.work_done,
         (select string_agg(p.quantity || '× ' || p.name, ', ' order by p.name) from service_parts p where p.service_id = s.id),
         s.status, s.invoice_status, s.declared, s.shop_id is not distinct from (select my_shop_id())
  from services s
  where s.plate = p_plate and (select my_shop_id()) is not null
    and (shop_has_access(p_plate) or s.shop_id = (select my_shop_id()))
  order by s.service_date desc, s.created_at desc
$$;

-- Same as before, except that what the owner recorded up to the date of the service also counts.
create or replace function public.launch_service(
  p_plate text, p_category text, p_date date, p_problem text, p_work text,
  p_km int default null, p_km_note text default null, p_km_photo text default null, p_km_photo_sha text default null,
  p_hours numeric default 0, p_labor numeric default 0, p_detailing_value numeric default 0,
  p_parts jsonb default '[]', p_detailing text[] default '{}', p_invoice text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_shop uuid := approved_shop_id(); v vehicles; v_link text; v_id uuid; v_parts numeric := 0; v_top int;
begin
  select * into v from vehicles where plate = p_plate for update;
  select status into v_link from vehicle_links where shop_id = v_shop and plate = p_plate;
  if v.plate is null or not (v_link is not distinct from 'ativo' or (v_link is not distinct from 'convite' and v.owner_id is null)) then
    raise exception 'O dono ainda não aceitou a sua empresa para este carro.';
  end if;
  if p_date is null or p_date > current_date then raise exception 'A data do serviço não pode ser no futuro.'; end if;
  if coalesce(trim(p_problem), '') = '' or coalesce(trim(p_work), '') = '' then
    raise exception 'Informe o problema e o que foi feito.';
  end if;
  if p_km is null and p_category <> 'estetica' then raise exception 'Informe a quilometragem do painel.'; end if;
  if p_km is not null and (p_km < 1 or p_km > 2000000) then raise exception 'Informe uma quilometragem válida.'; end if;
  if p_km is null and p_km_photo is not null then raise exception 'Informe a quilometragem que aparece na foto.'; end if;
  if (p_km_photo is null) <> (p_km_photo_sha is null) then raise exception 'Não foi possível conferir a foto. Tire outra.'; end if;
  v_top := private.km_floor(p_plate, p_date);
  if p_km < v_top and coalesce(trim(p_km_note), '') = '' then
    raise exception 'A quilometragem é menor que a última registrada (% km). Confira ou explique o motivo.', v_top;
  end if;
  if jsonb_typeof(coalesce(p_parts, '[]')) <> 'array' or jsonb_array_length(coalesce(p_parts, '[]')) > 60 then
    raise exception 'Informe no máximo 60 peças.';
  end if;
  if least(p_hours, p_labor, p_detailing_value) < 0 then raise exception 'Os valores não podem ser negativos.'; end if;
  perform check_service_doc(v_shop, p_km_photo);
  perform check_service_doc(v_shop, p_invoice);
  if p_km_photo_sha is not null and exists (select 1 from services where odometer_photo_sha256 = p_km_photo_sha) then
    raise exception 'Esta foto do painel já foi usada em outro serviço. Tire uma nova.';
  end if;

  select coalesce(sum(round((x->>'unit_value')::numeric, 2) * (x->>'quantity')::int), 0) into v_parts
    from jsonb_array_elements(coalesce(p_parts, '[]')) x;

  insert into services (plate, shop_id, owner_id, category, service_date, odometer_km, odometer_note, odometer_photo_path,
                        odometer_photo_taken_at, odometer_photo_sha256, problem, work_done, labor_hours, labor_value,
                        parts_value, detailing_value, invoice_path, invoice_status)
    values (p_plate, v_shop, v.owner_id, p_category, p_date, p_km,
            case when p_km < v_top then trim(p_km_note) end, p_km_photo,
            case when p_km_photo is not null then now() end, p_km_photo_sha, trim(p_problem), trim(p_work),
            coalesce(p_hours, 0), coalesce(p_labor, 0), v_parts,
            case when p_category = 'estetica' then coalesce(p_detailing_value, 0) else 0 end,
            p_invoice, case when p_invoice is null then 'nenhuma' else 'analise' end)
    returning id into v_id;
  insert into service_parts (service_id, name, quantity, unit_value)
    select v_id, trim(x->>'name'), (x->>'quantity')::int, round((x->>'unit_value')::numeric, 2)
    from jsonb_array_elements(coalesce(p_parts, '[]')) x;
  if p_category = 'estetica' then
    insert into service_detailing (service_id, detailing_id) select v_id, d from (select distinct unnest(p_detailing) d) x;
  end if;
  if v.owner_id is not null then
    insert into notifications (user_id, kind, ref_id) values (v.owner_id, 'confirmar_servico', v_id::text);
  end if;
  return v_id;
end $$;

-- The public report says who informed the last km.
create or replace function public.report_public(p_token text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'plate', v.plate, 'brand', v.brand, 'model', v.model, 'version', v.version, 'model_year', v.model_year, 'color', v.color,
    'odometer_km', v.odometer_km, 'odometer_source', v.odometer_source,
    'shop_km', (select jsonb_build_object('km', o.km, 'read_on', o.read_on) from odometer_readings o
                where o.plate = v.plate and o.source = 'oficina' order by o.km desc limit 1),
    'show_values', l.show_values,
    'services', (select coalesce(jsonb_agg(jsonb_build_object('date', s.service_date, 'category', s.category, 'work_done', s.work_done, 'km', s.odometer_km,
        'photo', s.odometer_photo_path is not null, 'km_lower', exists (select 1 from odometer_readings o where o.service_id = s.id and o.flagged), 'status', s.status, 'verified', s.invoice_status = 'verificada',
        'shop', coalesce(sh.trade_name, s.declared_shop_name),
        'value', case when l.show_values and s.owner_id = l.owner_id then s.labor_value + s.parts_value + s.detailing_value end) order by s.service_date desc, s.created_at desc), '[]')
      from services s left join shops sh on sh.id = s.shop_id where s.plate = v.plate and s.status <> 'contestado'))
  from share_links l join vehicles v on v.plate = l.plate and v.owner_id = l.owner_id
  where l.token = p_token and l.revoked_at is null
$$;

do $$ declare f text; begin
  foreach f in array array['add_owner_km(text, int)', 'request_km_correction(uuid, text)', 'decide_km_correction(uuid, boolean, text)', 'km_history(text)', 'shop_plate_status(text)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
revoke execute on function public.refresh_odometer() from public, anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
