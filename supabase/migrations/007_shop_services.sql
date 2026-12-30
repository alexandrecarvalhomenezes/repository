-- O Meu Mecânico — the shop records a service by plate.
-- Run once, after 006 (already included at the end of supabase/schema.sql).
--
--   * A shop types a plate. If the car has an owner, the owner must accept the shop first. If it has
--     no owner, the shop registers the car, records the service and sends an invite code by WhatsApp.
--   * Links and services are now written only through the functions below. The old update policies let
--     an owner or a shop change ANY column of a service (values, km, invoice seal), so they are removed.
--   * Only approved shops record services.
--   * An invoice carries the customer's personal data: only the shop, the staff and the person who
--     owned the car at the time can open it (not a later owner).

-- ---------- columns ----------
alter table services add column owner_id uuid references profiles on delete set null;  -- owner at the time of the service
create index services_plate on services (plate, service_date desc);
create index services_shop on services (shop_id, created_at desc);

-- Parts are typed by the shop; the catalog is optional.
alter table service_parts drop constraint service_parts_pkey;
alter table service_parts add column id uuid primary key default gen_random_uuid();
alter table service_parts alter column part_id drop not null;
alter table service_parts add column name text not null check (length(trim(name)) between 1 and 120);
alter table service_parts add column unit_value numeric(10,2) not null default 0 check (unit_value >= 0);
create index service_parts_service on service_parts (service_id);

create table vehicle_invites (
  code text primary key default new_code(),
  plate text not null references vehicles on delete cascade,
  shop_id uuid not null references shops on delete cascade,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  claimed_by uuid references profiles on delete set null,
  unique (plate, shop_id)
);
alter table vehicle_invites enable row level security;
create policy "shop reads own invites" on vehicle_invites for select to authenticated using (shop_id = (select my_shop_id()));

-- ---------- policies: writes go through the functions ----------
drop policy "shop requests link" on vehicle_links;
drop policy "owner decides link" on vehicle_links;
drop policy "shop creates service on linked car" on services;
drop policy "owner confirms or contests" on services;
drop policy "shop uploads invoice" on services;
drop policy "shop adds parts" on service_parts;
drop policy "shop adds detailing" on service_detailing;
-- prices of parts must not reach other shops: only who can read the service row reads its parts
drop policy "parts follow service" on service_parts;
create policy "parts follow service" on service_parts for select to authenticated
  using (service_id in (select id from services));
drop policy "owner declares past service" on services;
create policy "owner declares past service" on services for insert to authenticated
  with check (declared and invoice_status = 'nenhuma' and owner_id = (select auth.uid())
              and plate in (select plate from vehicles where owner_id = (select auth.uid())));

-- An owner cannot type the odometer when registering the car either.
create or replace function public.vehicle_insert_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user in ('authenticated', 'anon') then new.odometer_km := null; end if;
  return new;
end $$;
revoke execute on function public.vehicle_insert_guard() from public, anon, authenticated;
create trigger vehicle_insert_guard before insert on vehicles for each row execute function public.vehicle_insert_guard();

-- ---------- private Storage: dashboard photos and invoices ----------
-- Path: <shop id>/<plate>/<file>
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('service-docs', 'service-docs', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic'])
on conflict (id) do nothing;
create policy "shop uploads service docs" on storage.objects for insert to authenticated
  with check (bucket_id = 'service-docs' and (storage.foldername(name))[1] = (select my_shop_id())::text);
create policy "service docs readers" on storage.objects for select to authenticated
  using (bucket_id = 'service-docs' and (
    (storage.foldername(name))[1] = (select my_shop_id())::text
    or (select is_staff())
    or exists (select 1 from services s where s.odometer_photo_path = objects.name)       -- services RLS: current owner
    or exists (select 1 from services s where s.invoice_path = objects.name and s.owner_id = (select auth.uid()))
  ));

-- ---------- helpers ----------
create or replace function public.approved_shop_id() returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  select id into v from shops where account_id = (select auth.uid()) and status = 'aprovada';
  if v is null then raise exception 'Só empresas aprovadas podem lançar serviços. Aguarde a conferência do CNPJ.'; end if;
  return v;
end $$;
revoke execute on function public.approved_shop_id() from public, anon, authenticated;

create or replace function public.check_service_doc(p_shop uuid, p_path text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if p_path is null then return; end if;
  if split_part(p_path, '/', 1) <> p_shop::text
     or not exists (select 1 from storage.objects o where o.bucket_id = 'service-docs' and o.name = p_path) then
    raise exception 'Não encontramos o arquivo enviado. Envie de novo.';
  end if;
end $$;
revoke execute on function public.check_service_doc(uuid, text) from public, anon, authenticated;

-- ---------- shop: plate, link and invite ----------
create or replace function public.shop_plate_status(p_plate text)
returns table (plate text, brand text, model text, model_year int, color text, has_owner boolean, link_status text, odometer_km int)
language plpgsql stable security definer set search_path = public as $$
declare v_shop uuid := approved_shop_id();
begin
  return query
    select v.plate, v.brand, v.model, v.model_year, v.color, v.owner_id is not null, l.status,
           case when l.status = 'ativo' or (l.status = 'convite' and v.owner_id is null) then v.odometer_km end
    from vehicles v left join vehicle_links l on l.plate = v.plate and l.shop_id = v_shop
    where v.plate = p_plate;
end $$;

create or replace function public.shop_add_plate(p_plate text, p_brand text default null, p_model text default null, p_year int default null, p_color text default null)
returns text language plpgsql security definer set search_path = public as $$
declare v_shop uuid := approved_shop_id(); v vehicles; l vehicle_links; v_name text;
begin
  select * into v from vehicles where vehicles.plate = p_plate for update;
  if v.plate is null then
    if p_plate !~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$' then raise exception 'Informe uma placa válida.'; end if;
    if coalesce(trim(p_brand), '') = '' or coalesce(trim(p_model), '') = '' then
      raise exception 'Informe a marca e o modelo do carro.';
    end if;
    insert into vehicles (plate, brand, model, model_year, color, lookup_source)
      values (p_plate, trim(p_brand), trim(p_model), p_year, nullif(trim(p_color), ''), 'manual') returning * into v;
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

create or replace function public.shop_cars()
returns table (plate text, brand text, model text, model_year int, link_status text, has_owner boolean, invite_code text, last_service date)
language sql stable security definer set search_path = public as $$
  select v.plate, v.brand, v.model, v.model_year, l.status, v.owner_id is not null,
         (select i.code from vehicle_invites i where i.plate = l.plate and i.shop_id = l.shop_id and i.claimed_at is null and v.owner_id is null),
         (select max(s.service_date) from services s where s.plate = l.plate and s.shop_id = l.shop_id)
  from vehicle_links l join vehicles v on v.plate = l.plate
  where l.shop_id = (select my_shop_id()) and l.status in ('ativo', 'pendente', 'convite')
  order by l.requested_at desc
$$;

-- The car's history for a shop the owner accepted: other shops appear without name or prices.
create or replace function public.shop_car_history(p_plate text)
returns table (id uuid, service_date date, category text, odometer_km int, odometer_flagged boolean, problem text, work_done text,
               parts text, status text, invoice_status text, declared boolean, is_mine boolean)
language sql stable security definer set search_path = public as $$
  select s.id, s.service_date, s.category, s.odometer_km, s.odometer_note is not null, s.problem, s.work_done,
         (select string_agg(p.quantity || '× ' || p.name, ', ' order by p.name) from service_parts p where p.service_id = s.id),
         s.status, s.invoice_status, s.declared, s.shop_id is not distinct from (select my_shop_id())
  from services s
  where s.plate = p_plate and (select my_shop_id()) is not null
    and (shop_has_access(p_plate) or s.shop_id = (select my_shop_id()))
  order by s.service_date desc, s.created_at desc
$$;

-- ---------- shop: record the service ----------
-- p_parts: [{"name": "Filtro de óleo", "quantity": 1, "unit_value": 35.9}]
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
  select max(km) into v_top from odometer_readings where plate = p_plate;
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

create or replace function public.attach_invoice(p_service uuid, p_path text)
returns void language plpgsql security definer set search_path = public as $$
declare v_shop uuid := approved_shop_id();
begin
  if p_path is null then raise exception 'Envie o arquivo da nota fiscal.'; end if;
  perform check_service_doc(v_shop, p_path);
  update services set invoice_path = p_path, invoice_status = 'analise'
    where id = p_service and shop_id = v_shop and invoice_status in ('nenhuma', 'recusada');
  if not found then raise exception 'Este serviço já tem nota fiscal em análise ou verificada.'; end if;
end $$;

-- ---------- owner: shops and services ----------
create or replace function public.decide_link(p_plate text, p_shop uuid, p_accept boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from vehicles where plate = p_plate and owner_id = (select auth.uid())) then
    raise exception 'Só o dono do carro decide quais empresas têm acesso.';
  end if;
  update vehicle_links set decided_at = now(),
         status = case when p_accept then 'ativo' when status = 'ativo' then 'removido' else 'recusado' end
    where plate = p_plate and shop_id = p_shop
      and ((p_accept and status = 'pendente') or (not p_accept and status in ('pendente', 'ativo')));
  if not found then raise exception 'Este pedido já foi respondido.'; end if;
end $$;

create or replace function public.confirm_service(p_service uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update services s set status = 'confirmado', confirmed_at = now()
    where s.id = p_service and s.status = 'aguardando' and s.owner_id = (select auth.uid())
      and exists (select 1 from vehicles v where v.plate = s.plate and v.owner_id = (select auth.uid()));
  if not found then raise exception 'Este serviço já foi respondido.'; end if;
end $$;

create or replace function public.contest_service(p_service uuid, p_reason text, p_paid numeric default null, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_reason is null or p_reason not in ('nao_feito', 'valor_diferente', 'incompleto', 'km_errado') then
    raise exception 'Informe o motivo da contestação.';
  end if;
  if p_reason = 'valor_diferente' and (p_paid is null or p_paid < 0) then raise exception 'Informe quanto você pagou.'; end if;
  update services s set status = 'contestado', contest_reason = p_reason, contest_paid = p_paid, contest_note = nullif(trim(p_note), '')
    where s.id = p_service and s.status = 'aguardando' and s.owner_id = (select auth.uid())
      and exists (select 1 from vehicles v where v.plate = s.plate and v.owner_id = (select auth.uid()));
  if not found then raise exception 'Este serviço já foi respondido.'; end if;
  insert into notifications (user_id, kind, ref_id)
    select sh.account_id, 'servico_contestado', p_service::text from services s join shops sh on sh.id = s.shop_id where s.id = p_service;
end $$;

-- ---------- codes: one link receives a transferred car or claims an invited one ----------
create or replace function public.preview_code(p_code text)
returns table (kind text, plate text, brand text, model text, model_year int, color text, reason transfer_reason, transfer_date date, from_name text)
language sql stable security definer set search_path = public as $$
  select 'transferencia', v.plate, v.brand, v.model, v.model_year, v.color, t.reason, t.transfer_date, short_name(p.full_name)
  from vehicle_transfers t join vehicles v on v.plate = t.plate left join profiles p on p.id = t.from_owner
  where t.code = clean_code(p_code) and t.status = 'pendente' and (select auth.uid()) is not null
  union all
  select 'convite', v.plate, v.brand, v.model, v.model_year, v.color, null::transfer_reason, null::date, s.trade_name
  from vehicle_invites i join vehicles v on v.plate = i.plate join shops s on s.id = i.shop_id
  where i.code = clean_code(p_code) and i.claimed_at is null and v.owner_id is null and (select auth.uid()) is not null
$$;

create or replace function public.accept_code(p_code text)
returns text language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid()); t_id uuid; i vehicle_invites; v_owner uuid;
begin
  select id into t_id from vehicle_transfers where code = clean_code(p_code) and status = 'pendente';
  if t_id is not null then
    perform complete_transfer(t_id);
    return (select plate from vehicle_transfers where id = t_id);
  end if;
  select * into i from vehicle_invites where code = clean_code(p_code) and claimed_at is null for update;
  if i.code is null then raise exception 'Código não encontrado ou já usado.'; end if;
  if (select kind from profiles where id = me) is distinct from 'owner' then
    raise exception 'Entre com uma conta de proprietário para receber o carro.';
  end if;
  select owner_id into v_owner from vehicles where plate = i.plate for update;
  if v_owner is not null then raise exception 'Este carro já tem dono no app.'; end if;
  update vehicles set owner_id = me where plate = i.plate;
  update vehicle_invites set claimed_at = now(), claimed_by = me where code = i.code;
  -- services recorded by the inviting shop now wait for this owner's confirmation
  update services set owner_id = me
    where plate = i.plate and shop_id = i.shop_id and owner_id is null and status = 'aguardando' and created_at >= i.created_at;
  -- every shop that invited needs the owner's yes to keep seeing the car
  update vehicle_links set status = 'pendente', requested_at = now() where plate = i.plate and status in ('convite', 'ativo');
  return i.plate;
end $$;

create or replace function public.decline_code(p_code text)
returns void language plpgsql security definer set search_path = public as $$
declare t vehicle_transfers;
begin
  update vehicle_transfers set status = 'recusada', decided_at = now()
    where code = clean_code(p_code) and status = 'pendente' and from_owner <> (select auth.uid()) returning * into t;
  if t.id is null then raise exception 'Transferência não encontrada ou já respondida.'; end if;
  insert into notifications (user_id, kind, ref_id) values (t.from_owner, 'transferencia_recusada', t.id::text);
end $$;

do $$ declare f text; begin
  foreach f in array array[
    'shop_plate_status(text)', 'shop_add_plate(text, text, text, int, text)', 'shop_cars()', 'shop_car_history(text)',
    'launch_service(text, text, date, text, text, int, text, text, text, numeric, numeric, numeric, jsonb, text[], text)',
    'attach_invoice(uuid, text)', 'decide_link(text, uuid, boolean)', 'confirm_service(uuid)',
    'contest_service(uuid, text, numeric, text)', 'preview_code(text)', 'accept_code(text)', 'decline_code(text)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
