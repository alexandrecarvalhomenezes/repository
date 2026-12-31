-- Team area: one queue with everything that needs an answer, search, full record of each car, person and
-- shop, every correction made inside the app, and a support channel.
-- Rules for the whole file:
--   * every function starts with private.staff(), which refuses anyone who is not on the team;
--   * every change asks for a reason and writes who did it, when, and the value before and after;
--   * the team no longer writes straight to the tables, so nothing escapes the log.

-- ---------- log of what the team does ----------
create table staff_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default clock_timestamp(),
  staff_id uuid references profiles on delete set null,
  staff_name text,
  action text not null,
  kind text not null check (kind in ('carro', 'pessoa', 'oficina', 'servico', 'equipe', 'catalogo')),
  label text not null,                -- what the team saw: "ABC1D23 · Honda CR-V"
  reason text,
  changes jsonb,                      -- {"color": ["Prata", "Preto"]}
  plate text, person_id uuid, shop_id uuid, service_id uuid
);
create index staff_log_staff on staff_log (staff_id);
create index staff_log_plate on staff_log (plate, id desc) where plate is not null;
create index staff_log_person on staff_log (person_id, id desc) where person_id is not null;
create index staff_log_shop on staff_log (shop_id, id desc) where shop_id is not null;
create index staff_log_service on staff_log (service_id, id desc) where service_id is not null;
alter table staff_log enable row level security;
revoke all on staff_log from anon, authenticated;
grant select on staff_log to authenticated;
create policy "staff reads the log" on staff_log for select to authenticated using ((select is_staff()));

-- Who may add or remove people from the team.
create table private.team_admins (user_id uuid primary key references public.profiles on delete cascade);

-- ---------- support ----------
create table support_tickets (
  id uuid primary key default gen_random_uuid(),
  number bigint generated always as identity,
  user_id uuid not null references profiles on delete cascade,
  subject text not null check (length(trim(subject)) between 3 and 120),
  plate text references vehicles on delete set null,
  service_id uuid references services on delete set null,
  status text not null default 'aberto' check (status in ('aberto', 'respondido', 'resolvido')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index support_tickets_user on support_tickets (user_id, updated_at desc);
create index support_tickets_status on support_tickets (status, updated_at);
create index support_tickets_plate on support_tickets (plate);
create index support_tickets_service on support_tickets (service_id);
create table support_messages (
  id bigint generated always as identity primary key,
  ticket_id uuid not null references support_tickets on delete cascade,
  sender_id uuid references profiles on delete set null,
  from_team boolean not null,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default clock_timestamp()
);
create index support_messages_ticket on support_messages (ticket_id, id);
create index support_messages_sender on support_messages (sender_id, created_at);
alter table support_tickets enable row level security;
alter table support_messages enable row level security;
revoke all on support_tickets, support_messages from anon, authenticated;
grant select on support_tickets to authenticated;
grant select (id, ticket_id, from_team, body, created_at) on support_messages to authenticated;   -- not who answered
create policy "person and staff read tickets" on support_tickets for select to authenticated
  using (user_id = (select auth.uid()) or (select is_staff()));
create policy "messages follow the ticket" on support_messages for select to authenticated
  using (ticket_id in (select id from support_tickets));

-- ---------- pictures of the car models ----------
-- "model" is the beginning of the model name ("Onix"). A row may have a photo, a body type, or both.
create table car_photos (
  id uuid primary key default gen_random_uuid(),
  vehicle_type text not null check (vehicle_type in ('carro', 'moto', 'caminhao', 'van', 'onibus', 'outro')),
  brand text not null check (length(trim(brand)) between 1 and 60),
  model text not null check (length(trim(model)) between 1 and 80),
  year_from int check (year_from between 1900 and 2100),
  year_to int check (year_to between 1900 and 2100),
  body text check (body in ('hatch', 'seda', 'suv', 'picape', 'moto', 'van', 'caminhao', 'onibus')),
  path text,                          -- file in the bucket car-photos
  credit text, license text, source_url text,
  created_by uuid references profiles on delete set null,
  created_at timestamptz not null default now(),
  check (path is not null or body is not null),
  check (year_to >= year_from)
);
create index car_photos_created_by on car_photos (created_by);
alter table car_photos enable row level security;
revoke all on car_photos from anon, authenticated;
grant select (id, vehicle_type, brand, model, year_from, year_to, body, path, credit, license, source_url) on car_photos to anon, authenticated;
create policy "car photos are public" on car_photos for select using (true);
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('car-photos', 'car-photos', true, 3145728, array['image/webp', 'image/png', 'image/jpeg']) on conflict (id) do nothing;
create policy "staff uploads car photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'car-photos' and (select is_staff()));
create policy "staff reads photo files" on storage.objects for select to authenticated
  using (bucket_id in ('car-photos', 'shop-photos') and (select is_staff()));
-- Service files are proof of the car's history: not even the team deletes them.
create policy "staff deletes files" on storage.objects for delete to authenticated
  using (bucket_id in ('car-photos', 'shop-photos', 'user-docs', 'coverage-docs') and (select is_staff()));

-- ---------- columns for the team's answers ----------
alter table services add column invoice_note text;              -- why the invoice was refused
alter table services add column contest_answer text;
alter table services add column contest_decided_at timestamptz;
alter table services drop constraint services_status_check;
alter table services add constraint services_status_check check (status in ('aguardando', 'confirmado', 'contestado', 'declarado', 'anulado'));
alter table services drop constraint declared_shape;
alter table services add constraint declared_shape check (
  (declared and shop_id is null and odometer_km is null and status in ('declarado', 'anulado') and declared_shop_name is not null)
  or (not declared and shop_id is not null and status <> 'declarado'));
alter table shops add column review_note text;                  -- what the company must fix, or why it is suspended
alter table odometer_readings add column reviewed_at timestamptz;   -- a lower reading the team has looked at
alter table odometer_readings drop constraint only_owner_reading_voided;   -- the reading of an annulled service is annulled too
alter table plan_requests add column handled_at timestamptz;
alter table shop_suggestions add column handled_at timestamptz;

-- A typed plate can be corrected: everything about the car follows the new plate.
do $$ declare r record; begin
  for r in select conrelid::regclass t, conname, pg_get_constraintdef(oid) d from pg_constraint
           where confrelid = 'public.vehicles'::regclass and contype = 'f' loop
    execute format('alter table %s drop constraint %I, add constraint %I %s on update cascade', r.t, r.conname, r.conname, r.d);
  end loop;
end $$;
-- Only the team's function does it: before, the links between the tables were what stopped an owner.
create function public.vehicle_plate_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if new.plate is distinct from old.plate and current_user in ('authenticated', 'anon') then
    raise exception 'Para corrigir a placa, fale com a equipe em Ajuda e suporte.';
  end if;
  return new;
end $$;
create trigger vehicle_plate_guard before update of plate on vehicles for each row execute function public.vehicle_plate_guard();

-- The team changes data only through the functions below.
drop policy "staff decides invoice" on services;
drop policy "staff manages shops" on shops;
drop policy "staff reviews payments" on coverage_payments;
drop policy "owner edits coverage" on vehicle_coverages;
create policy "owner edits coverage" on vehicle_coverages for update to authenticated
  using (owner_id = (select auth.uid()) and plate in (select plate from vehicles where owner_id = (select auth.uid())));

-- ---------- helpers ----------
create function private.staff() returns uuid language plpgsql stable security definer set search_path = public as $$
begin
  if not is_staff() then raise exception 'Só a equipe O Meu Mecânico faz isso.' using errcode = '42501'; end if;
  return auth.uid();
end $$;
create function private.reason(p text) returns text language plpgsql immutable as $$
begin
  if p is null or length(trim(p)) < 5 then raise exception 'Escreva o motivo, com pelo menos 5 letras.'; end if;
  return left(trim(p), 500);
end $$;
create function private.log(p_action text, p_kind text, p_label text, p_reason text, p_changes jsonb default null,
  p_plate text default null, p_person uuid default null, p_shop uuid default null, p_service uuid default null)
returns void language sql security definer set search_path = public as $$
  insert into staff_log (staff_id, staff_name, action, kind, label, reason, changes, plate, person_id, shop_id, service_id)
  select (select auth.uid()), (select full_name from profiles where id = (select auth.uid())), p_action, p_kind, p_label, p_reason,
         nullif(p_changes, '{}'), p_plate, p_person, p_shop, p_service
$$;
create function private.log_of(p_plate text, p_person uuid, p_shop uuid, p_service uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select id, at, staff_name, action, kind, label, reason, changes from staff_log
    where plate = p_plate or person_id = p_person or shop_id = p_shop or service_id = p_service order by id desc limit 50) x
$$;
create function private.diff(a jsonb, b jsonb) returns jsonb language sql immutable as $$
  select coalesce(jsonb_object_agg(k, jsonb_build_array(a->k, b->k)), '{}') from jsonb_object_keys(b) k where a->k is distinct from b->k
$$;
-- Keeps only the fields the team may change; empty text becomes null.
create function private.pick(p jsonb, p_allowed text[]) returns jsonb language plpgsql immutable as $$
declare k text; o jsonb := '{}';
begin
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Informe o que mudou.'; end if;
  for k in select jsonb_object_keys(p) loop
    if not k = any (p_allowed) then raise exception 'Este campo não pode ser alterado por aqui: %', k; end if;
    o := o || jsonb_build_object(k, case when jsonb_typeof(p->k) = 'string' then to_jsonb(nullif(trim(p->>k), '')) else p->k end);
  end loop;
  return o;
end $$;
create function private.car(p_plate text) returns text language sql stable security definer set search_path = public as $$
  select concat_ws(' · ', plate, brand || ' ' || model) from vehicles where plate = p_plate
$$;
create function private.tell(p_user uuid, p_ref text, p_title text, p_text text, p_to text) returns void
language sql security definer set search_path = public, private as $$
  select private.notify(p_user, 'equipe', p_ref, now(), jsonb_build_object('title', p_title, 'text', p_text, 'to', p_to))
$$;
create function private.person(p uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', p.id, 'name', coalesce(p.full_name, 'Sem nome'), 'email', u.email, 'phone', p.phone, 'kind', p.kind)
  from profiles p join auth.users u on u.id = p.id where p.id = $1
$$;
-- A shop reading is a reduction only while an earlier valid reading is higher.
create function private.reflag(p_plate text) returns void language sql security definer set search_path = public as $$
  update odometer_readings s set flagged = x.low
  from (select a.id, exists (select 1 from odometer_readings e where e.plate = a.plate and e.voided_at is null and e.created_at < a.created_at
                             and e.km > a.km and (e.source = 'oficina' or e.read_on <= a.read_on)) low
        from odometer_readings a where a.plate = p_plate and a.source = 'oficina') x
  where s.id = x.id and s.flagged is distinct from x.low
$$;

-- ---------- existing pieces that change ----------
create or replace function public.refresh_odometer() returns trigger
language plpgsql security definer set search_path = public, private as $$
declare v_plate text := case when tg_op = 'DELETE' then old.plate else new.plate end; v_shop int; v_owner int;
begin
  select max(km) into v_shop from odometer_readings where plate = v_plate and source = 'oficina' and voided_at is null;
  select max(km) into v_owner from odometer_readings where plate = v_plate and source = 'proprietario' and voided_at is null;
  update vehicles set odometer_km = greatest(v_shop, v_owner),
         odometer_source = case when v_owner > coalesce(v_shop, 0) then 'proprietario' when v_shop is not null then 'oficina' end
    where plate = v_plate;
  return null;
end $$;
drop trigger odometer_refresh on odometer_readings;
create trigger odometer_refresh after insert or delete or update of voided_at, km on odometer_readings
  for each row execute function public.refresh_odometer();

create or replace function public.service_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := (select account_id from shops where id = new.shop_id);
begin
  if tg_op = 'INSERT' then
    if new.shop_id is not null then perform crm_touch(new.shop_id, new.owner_id, 'servico', 'cliente'); end if;
    return new;
  end if;
  if new.status is distinct from old.status and new.status = 'confirmado' then
    -- when the team decides a contest, it tells both sides itself
    if new.contest_decided_at is not distinct from old.contest_decided_at then perform private.notify(v_shop, 'servico_confirmado', new.id::text); end if;
    perform private.notify(new.owner_id, 'avaliar_pos', new.id::text, now() + interval '2 days');
  end if;
  if new.invoice_status is distinct from old.invoice_status and new.invoice_status in ('verificada', 'recusada') then
    perform private.notify(v_shop, 'nf_' || new.invoice_status, new.id::text, now(),
      case when new.invoice_status = 'recusada' then jsonb_strip_nulls(jsonb_build_object('note', new.invoice_note)) else '{}' end);
    if new.invoice_status = 'verificada' then perform private.notify(new.owner_id, 'nf_verificada', new.id::text); end if;
  end if;
  return new;
end $$;

-- A company that fixes its data goes back to the queue; it cannot write the team's note.
create function public.shop_review_guard() returns trigger language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if tg_op = 'INSERT' then new.review_note := null; return new; end if;
  new.review_note := old.review_note;
  if old.status = 'em_analise' and (new.legal_name, new.trade_name, new.cnpj, new.state_registration, new.phone, new.email, new.cep, new.street, new.number, new.district, new.city, new.state)
     is distinct from (old.legal_name, old.trade_name, old.cnpj, old.state_registration, old.phone, old.email, old.cep, old.street, old.number, old.district, old.city, old.state) then
    new.review_note := null;
  end if;
  return new;
end $$;
create trigger shop_review_guard before insert or update on shops for each row execute function public.shop_review_guard();

-- Same as before, without the annulled services.
create or replace function public.shop_dashboard()
returns jsonb language sql stable security definer set search_path = public, private as $$
  select jsonb_build_object(
    'active', (select count(*) from appointments a where a.shop_id = s.id and a.status = 'confirmado' and a.os_status is not null and a.os_status <> 'entregue'),
    'ready', (select count(*) from appointments a where a.shop_id = s.id and a.status = 'confirmado' and a.os_status = 'pronto'),
    'today', (select count(*) from appointments a where a.shop_id = s.id and a.status in ('pedido', 'confirmado') and (a.starts_at at time zone tz)::date = (now() at time zone tz)::date),
    'requests', (select count(*) from appointments a where a.shop_id = s.id and a.status = 'pedido' and a.ends_at > now()),
    'quotes', (select count(*) from quotes q where q.shop_id = s.id and q.status = 'enviado' and q.valid_until >= current_date),
    'to_confirm', (select count(*) from services v where v.shop_id = s.id and v.status = 'aguardando'),
    'contested', (select count(*) from services v where v.shop_id = s.id and v.status = 'contestado'),
    'no_invoice', (select count(*) from services v where v.shop_id = s.id and v.invoice_status in ('nenhuma', 'recusada') and v.status not in ('contestado', 'anulado') and v.service_date > current_date - 60),
    'done_month', (select count(*) from services v where v.shop_id = s.id and v.status <> 'anulado' and date_trunc('month', v.service_date) = date_trunc('month', current_date)),
    'value_month', case when s.plan <> 'gratis' then (select coalesce(sum(v.labor_value + v.parts_value + v.detailing_value), 0) from services v where v.shop_id = s.id and v.status not in ('contestado', 'anulado') and date_trunc('month', v.service_date) = date_trunc('month', current_date)) end,
    'unread', (select count(*) from messages m join conversations c on c.id = m.conversation_id where c.shop_id = s.id and m.read_at is null and m.sender_id = c.owner_id))
  from (select *, private.shop_tz(state::text) tz from shops where account_id = (select auth.uid())) s
$$;

create or replace function public.report_public(p_token text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'plate', v.plate, 'brand', v.brand, 'model', v.model, 'version', v.version, 'model_year', v.model_year, 'color', v.color, 'vehicle_type', v.vehicle_type,
    'odometer_km', v.odometer_km, 'odometer_source', v.odometer_source,
    'shop_km', (select jsonb_build_object('km', o.km, 'read_on', o.read_on) from odometer_readings o
                where o.plate = v.plate and o.source = 'oficina' and o.voided_at is null order by o.km desc limit 1),
    'show_values', l.show_values,
    'services', (select coalesce(jsonb_agg(jsonb_build_object('date', s.service_date, 'category', s.category, 'work_done', s.work_done, 'km', s.odometer_km,
        'photo', s.odometer_photo_path is not null, 'km_lower', exists (select 1 from odometer_readings o where o.service_id = s.id and o.flagged), 'status', s.status, 'verified', s.invoice_status = 'verificada',
        'shop', coalesce(sh.trade_name, s.declared_shop_name),
        'value', case when l.show_values and s.owner_id = l.owner_id then s.labor_value + s.parts_value + s.detailing_value end) order by s.service_date desc, s.created_at desc), '[]')
      from services s left join shops sh on sh.id = s.shop_id where s.plate = v.plate and s.status not in ('contestado', 'anulado')))
  from share_links l join vehicles v on v.plate = l.plate and v.owner_id = l.owner_id
  where l.token = p_token and l.revoked_at is null
$$;

create or replace function public.shop_plate_status(p_plate text)
returns table (plate text, brand text, model text, model_year int, color text, has_owner boolean, link_status text, odometer_km int, odometer_source text, shop_km int)
language plpgsql stable security definer set search_path = public as $$
declare v_shop uuid := approved_shop_id();
begin
  return query
    select v.plate, v.brand, v.model, v.model_year, v.color, v.owner_id is not null, l.status,
           case when x.can then v.odometer_km end, case when x.can then v.odometer_source end,
           case when x.can then (select max(o.km) from odometer_readings o where o.plate = v.plate and o.source = 'oficina' and o.voided_at is null) end
    from vehicles v left join vehicle_links l on l.plate = v.plate and l.shop_id = v_shop
    cross join lateral (select coalesce(l.status = 'ativo' or (l.status = 'convite' and v.owner_id is null), false) can) x
    where v.plate = p_plate;
end $$;

-- Deleting an account is the same work whether the person or the team does it.
create function private.erase_account(p uuid) returns void language plpgsql security definer set search_path = public as $$
declare v_shop uuid := (select id from shops where account_id = p);
begin
  update appointments set status = 'cancelado' where status in ('pedido', 'confirmado') and os_status is null and (owner_id = p or shop_id = v_shop);
  update vehicle_transfers set status = 'cancelada', decided_at = now() where from_owner = p and status = 'pendente';
  update vehicle_transfers set to_contact = '', reason_note = null, crlv_path = null where from_owner = p;
  update vehicle_ownerships set owner_name = null where owner_id = p;
  delete from crm_contacts where owner_id = p;
  if v_shop is not null then
    delete from vehicle_invites where shop_id = v_shop;
    update vehicle_links set status = 'removido', decided_at = now() where shop_id = v_shop and status in ('ativo', 'pendente', 'convite');
    delete from crm_contacts where shop_id = v_shop;
    delete from shop_media where shop_id = v_shop;
    update shops set status = 'suspensa', cnpj = 'excluida-' || id, legal_name = trade_name, state_registration = null, phone = '', email = '',
           cep = '', street = '', number = '', lat = null, lng = null, pix_key = null, about = null, review_note = null where id = v_shop;
  end if;
  update staff_log set label = 'Conta excluída', changes = null, reason = null where person_id = p and kind = 'pessoa';
  update staff_log set changes = null where shop_id = v_shop and kind = 'oficina';
  delete from auth.users where id = p;     -- profile, messages, notifications, tickets and links go with it
end $$;
create or replace function public.delete_my_account(p_confirm text)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid());
begin
  if me is null then raise exception 'Entre na conta para continuar.'; end if;
  if p_confirm is distinct from 'EXCLUIR' then raise exception 'Digite EXCLUIR para confirmar.'; end if;
  if is_staff() then raise exception 'Contas da equipe são removidas pela administração.'; end if;
  perform private.erase_account(me);
end $$;

create or replace function public.export_my_data()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'gerado_em', now(),
    'perfil', (select to_jsonb(p) from profiles p where p.id = me.id),
    'email', (select email from auth.users where id = me.id),
    'empresa', (select to_jsonb(s) from shops s where s.account_id = me.id),
    'veiculos', (select coalesce(jsonb_agg(to_jsonb(v) - 'lookup_raw'), '[]') from vehicles v where v.owner_id = me.id),
    'servicos', (select coalesce(jsonb_agg(to_jsonb(s)), '[]') from services s where s.owner_id = me.id or s.shop_id = me.shop),
    'agendamentos', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from appointments a where a.owner_id = me.id or a.shop_id = me.shop),
    'orcamentos', (select coalesce(jsonb_agg(to_jsonb(q)), '[]') from quotes q where q.owner_id = me.id or q.shop_id = me.shop),
    'coberturas', (select coalesce(jsonb_agg(to_jsonb(c)), '[]') from vehicle_coverages c where c.owner_id = me.id),
    'transferencias', (select coalesce(jsonb_agg(to_jsonb(t) - 'code'), '[]') from vehicle_transfers t where t.from_owner = me.id),
    'avaliacoes', (select coalesce(jsonb_agg(to_jsonb(r)), '[]') from ratings r join services s on s.id = r.service_id where s.owner_id = me.id),
    'atendimentos', (select coalesce(jsonb_agg(jsonb_build_object('assunto', t.subject, 'aberto_em', t.created_at, 'situacao', t.status, 'mensagens',
        (select jsonb_agg(jsonb_build_object('equipe', m.from_team, 'texto', m.body, 'em', m.created_at) order by m.id) from support_messages m where m.ticket_id = t.id))), '[]') from support_tickets t where t.user_id = me.id),
    'mensagens_enviadas', (select coalesce(jsonb_agg(jsonb_build_object('texto', m.body, 'em', m.created_at)), '[]') from messages m where m.sender_id = me.id))
  from (select (select auth.uid()) id, my_shop_id() shop) me where me.id is not null
$$;

-- ---------- support: the person's side ----------
create function public.open_ticket(p_subject text, p_body text, p_plate text default null, p_service uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid()); v_id uuid;
begin
  if me is null or is_staff() then raise exception 'Entre com a conta de quem precisa de ajuda.'; end if;
  if coalesce(length(trim(p_subject)), 0) < 3 or coalesce(length(trim(p_body)), 0) < 5 then raise exception 'Escreva o assunto e a sua mensagem.'; end if;
  if p_plate is not null and not exists (select 1 from vehicles v where v.plate = p_plate and v.owner_id = me)
     and not exists (select 1 from vehicle_links l where l.plate = p_plate and l.shop_id = my_shop_id()) then
    raise exception 'Este carro não está na sua conta.';
  end if;
  if p_service is not null and not exists (select 1 from services s where s.id = p_service and (s.owner_id = me or s.shop_id = my_shop_id())) then
    raise exception 'Este serviço não está na sua conta.';
  end if;
  perform 1 from profiles where id = me for update;     -- one at a time, so the limit holds
  if (select count(*) from support_tickets where user_id = me and status <> 'resolvido') >= 5
     or (select count(*) from support_tickets where user_id = me and created_at > now() - interval '1 day') >= 10 then
    raise exception 'Você já tem vários atendimentos abertos. Continue a conversa em um deles.';
  end if;
  insert into support_tickets (user_id, subject, plate, service_id) values (me, left(trim(p_subject), 120), p_plate, p_service) returning id into v_id;
  insert into support_messages (ticket_id, sender_id, from_team, body) values (v_id, me, false, left(trim(p_body), 4000));
  return v_id;
end $$;
create function public.reply_ticket(p_id uuid, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid());
begin
  perform 1 from support_tickets where id = p_id and user_id = me for update;
  if not found then raise exception 'Este atendimento não está na sua conta.'; end if;
  if coalesce(trim(p_body), '') = '' then raise exception 'Escreva a mensagem.'; end if;
  if (select count(*) from support_messages where sender_id = me and created_at > now() - interval '1 day') >= 60 then
    raise exception 'Você já enviou muitas mensagens hoje. Tente amanhã.';
  end if;
  insert into support_messages (ticket_id, sender_id, from_team, body) values (p_id, me, false, left(trim(p_body), 4000));
  update support_tickets set status = 'aberto', updated_at = now() where id = p_id;
end $$;

-- ---------- the queue ----------
create function public.staff_queue()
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
  )
  select q.k, q.i, q.s, q.pl, (select v.brand || ' ' || v.model from vehicles v where v.plate = q.pl), q.pe,
         (select p.full_name from profiles p where p.id = q.pe), q.sh, (select x.trade_name from shops x where x.id = q.sh), q.sv, q.ti, left(q.de, 200)
  from q order by q.s limit 500;
end $$;

create function public.staff_totals() returns jsonb language plpgsql stable security definer set search_path = public, private as $$
begin
  perform private.staff();
  return jsonb_build_object(
    'people', (select count(*) from profiles where kind = 'owner'), 'vehicles', (select count(*) from vehicles),
    'shops', (select count(*) from shops where status = 'aprovada'), 'services', (select count(*) from services where status <> 'anulado'),
    'pending', (select count(*) from staff_queue()));
end $$;

-- ---------- search and records ----------
-- Three separate lists, so a person, a car and a shop with similar names never mix.
create function public.staff_search(p_q text) returns jsonb language plpgsql stable security definer set search_path = public, private as $$
declare q text := coalesce(vehref_norm(trim(p_q)), ''); d text := regexp_replace(coalesce(p_q, ''), '\D', '', 'g');
        pl text := upper(regexp_replace(coalesce(p_q, ''), '[^A-Za-z0-9]', '', 'g')); m text := lower(trim(coalesce(p_q, '')));
begin
  perform private.staff();
  return jsonb_build_object(
    'people', (select coalesce(jsonb_agg(x), '[]') from (
      select p.id, p.kind, p.full_name name, u.email, p.phone, (select count(*) from vehicles v where v.owner_id = p.id) cars,
             (select s.trade_name from shops s where s.account_id = p.id) shop
      from profiles p join auth.users u on u.id = p.id
      where q = '' or position(q in vehref_norm(coalesce(p.full_name, ''))) > 0 or position(m in lower(u.email)) > 0
         or (length(d) >= 4 and position(d in coalesce(p.phone, '')) > 0) or p.id::text = m
      order by p.created_at desc limit 25) x),
    'vehicles', (select coalesce(jsonb_agg(x), '[]') from (
      select v.plate, v.brand, v.model, v.model_year, v.color, v.vehicle_type, v.odometer_km, v.owner_id, p.full_name owner
      from vehicles v left join profiles p on p.id = v.owner_id
      where q = '' or (length(pl) >= 3 and position(pl in v.plate) > 0) or position(q in vehref_norm(v.brand || ' ' || v.model)) > 0
         or position(q in vehref_norm(coalesce(p.full_name, ''))) > 0
      order by (v.plate = pl) desc, v.created_at desc limit 25) x),
    'shops', (select coalesce(jsonb_agg(x), '[]') from (
      select s.id, s.trade_name, s.legal_name, s.cnpj, s.city, s.state, s.status, s.plan
      from shops s
      where q = '' or position(q in vehref_norm(s.trade_name || ' ' || s.legal_name)) > 0 or position(q in vehref_norm(s.city)) > 0
         or position(m in lower(s.email)) > 0 or (length(d) >= 4 and (position(d in s.cnpj) > 0 or position(d in s.phone) > 0))
      order by s.created_at desc limit 25) x));
end $$;

create function private.tickets_of(p_user uuid, p_plate text) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (select id, number, subject, status, plate, updated_at from support_tickets
    where user_id = p_user or plate = p_plate order by updated_at desc limit 30) x
$$;
create function private.services_of(p_plate text, p_owner uuid, p_shop uuid) returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select s.id, s.plate, v.brand || ' ' || v.model car, s.service_date, s.category, s.work_done, s.odometer_km, s.status, s.invoice_status, s.declared,
           coalesce(sh.trade_name, s.declared_shop_name) shop, s.shop_id, s.labor_value + s.parts_value + s.detailing_value total, p.full_name owner
    from services s join vehicles v on v.plate = s.plate left join shops sh on sh.id = s.shop_id left join profiles p on p.id = s.owner_id
    where s.plate = p_plate or s.owner_id = p_owner or s.shop_id = p_shop order by s.service_date desc, s.created_at desc limit 100) x
$$;

create function public.staff_person(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public, private as $$
declare o jsonb;
begin
  perform private.staff();
  select private.person(p.id) || jsonb_build_object(
    'full_name', p.full_name, 'whatsapp', p.whatsapp, 'created_at', p.created_at, 'email_confirmed', u.email_confirmed_at is not null,
    'last_sign_in_at', u.last_sign_in_at, 'blocked', coalesce(u.banned_until > now(), false), 'is_admin', exists (select 1 from private.team_admins a where a.user_id = p.id),
    'cars', (select coalesce(jsonb_agg(jsonb_build_object('plate', v.plate, 'brand', v.brand, 'model', v.model, 'model_year', v.model_year, 'color', v.color, 'vehicle_type', v.vehicle_type, 'odometer_km', v.odometer_km) order by v.created_at), '[]') from vehicles v where v.owner_id = p.id),
    'past_cars', (select coalesce(jsonb_agg(jsonb_build_object('plate', w.plate, 'ended_at', w.ended_at) order by w.ended_at desc), '[]') from vehicle_ownerships w where w.owner_id = p.id and w.ended_at is not null),
    'shop', (select jsonb_build_object('id', s.id, 'trade_name', s.trade_name, 'status', s.status) from shops s where s.account_id = p.id),
    'services', case when p.kind = 'owner' then private.services_of(null, p.id, null) else '[]' end,
    'tickets', private.tickets_of(p.id, null), 'log', private.log_of(null, p.id, null, null)) into o
  from profiles p join auth.users u on u.id = p.id where p.id = p_id;
  if o is null then raise exception 'Conta não encontrada.'; end if;
  return o;
end $$;

create function public.staff_vehicle(p_plate text) returns jsonb language plpgsql stable security definer set search_path = public, private as $$
declare o jsonb;
begin
  perform private.staff();
  select (to_jsonb(v) - 'lookup_raw') || jsonb_build_object(
    'owner', private.person(v.owner_id),
    'owners', (select coalesce(jsonb_agg(jsonb_build_object('owner_number', w.owner_number, 'owner_id', w.owner_id, 'name', w.owner_name, 'started_at', w.started_at, 'ended_at', w.ended_at) order by w.owner_number desc), '[]') from vehicle_ownerships w where w.plate = v.plate),
    'km', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select o.id, o.km, o.read_on, o.created_at, o.source, sh.trade_name shop, o.service_id, o.photo_path, o.note, o.flagged, o.reviewed_at, o.voided_at,
             (select jsonb_build_object('id', c.id, 'status', c.status, 'reason', c.reason, 'answer', c.answer) from km_corrections c where c.reading_id = o.id order by c.created_at desc limit 1) request
      from odometer_readings o left join services s on s.id = o.service_id left join shops sh on sh.id = s.shop_id
      where o.plate = v.plate order by o.created_at desc limit 200) x),
    'services', private.services_of(v.plate, null, null),
    'links', (select coalesce(jsonb_agg(jsonb_build_object('shop_id', l.shop_id, 'shop', sh.trade_name, 'city', sh.city, 'status', l.status, 'since', coalesce(l.decided_at, l.requested_at)) order by l.requested_at desc), '[]')
              from vehicle_links l join shops sh on sh.id = l.shop_id where l.plate = v.plate),
    'coverages', (select coalesce(jsonb_agg((to_jsonb(c) - 'provider_id') || jsonb_build_object('payments',
                 (select coalesce(jsonb_agg(to_jsonb(p) order by p.ref_month desc), '[]') from coverage_payments p where p.coverage_id = c.id)) order by c.created_at desc), '[]')
                 from vehicle_coverages c where c.plate = v.plate),
    'transfers', (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'to_contact', t.to_contact, 'status', t.status, 'reason', t.reason, 'transfer_date', t.transfer_date, 'created_at', t.created_at, 'crlv_path', t.crlv_path) order by t.created_at desc), '[]') from vehicle_transfers t where t.plate = v.plate),
    'report_open', exists (select 1 from share_links k where k.plate = v.plate and k.revoked_at is null),
    'tickets', private.tickets_of(null, v.plate), 'log', private.log_of(v.plate, null, null, null)) into o
  from vehicles v where v.plate = p_plate;
  if o is null then raise exception 'Carro não encontrado.'; end if;
  return o;
end $$;

create function public.staff_shop(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public, private as $$
declare o jsonb;
begin
  perform private.staff();
  select to_jsonb(s) || jsonb_build_object(
    'account', private.person(s.account_id),
    'photos', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'path', m.storage_path) order by m.position), '[]') from shop_media m where m.shop_id = s.id),
    'mechanics', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'specialty', m.specialty, 'active', m.active) order by m.name), '[]') from mechanics m where m.shop_id = s.id),
    'cars', (select count(*) from vehicle_links l where l.shop_id = s.id and l.status = 'ativo'),
    'services', private.services_of(null, null, s.id),
    'reviews', (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
      select r.service_id, v.plate, p.full_name author, r.rated_at, round((r.attendance + r.service + r.proactivity + r.punctuality) / 4.0, 1) stars, r.comment, r.shop_reply
      from ratings r join services v on v.id = r.service_id left join profiles p on p.id = v.owner_id where v.shop_id = s.id order by r.rated_at desc limit 50) x),
    'plan_request', (select jsonb_build_object('id', r.id, 'plan', r.plan) from plan_requests r where r.shop_id = s.id and r.handled_at is null order by r.created_at desc limit 1),
    'tickets', private.tickets_of(s.account_id, null), 'log', private.log_of(null, null, s.id, null)) into o
  from shops s where s.id = p_id;
  if o is null then raise exception 'Empresa não encontrada.'; end if;
  return o;
end $$;

create function public.staff_service(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public, private as $$
declare o jsonb;
begin
  perform private.staff();
  select to_jsonb(s) || jsonb_build_object(
    'car', jsonb_build_object('plate', v.plate, 'brand', v.brand, 'model', v.model, 'model_year', v.model_year, 'color', v.color, 'vehicle_type', v.vehicle_type),
    'owner', private.person(s.owner_id), 'current_owner', private.person(v.owner_id),
    'shop', (select jsonb_build_object('id', x.id, 'trade_name', x.trade_name, 'legal_name', x.legal_name, 'cnpj', x.cnpj, 'phone', x.phone, 'city', x.city, 'state', x.state, 'status', x.status) from shops x where x.id = s.shop_id),
    'parts', (select coalesce(jsonb_agg(jsonb_build_object('name', p.name, 'quantity', p.quantity, 'unit_value', p.unit_value) order by p.name), '[]') from service_parts p where p.service_id = s.id),
    'detailing', (select coalesce(jsonb_agg(d.name order by d.name), '[]') from service_detailing x join detailing_services d on d.id = x.detailing_id where x.service_id = s.id),
    'reading', (select jsonb_build_object('id', r.id, 'flagged', r.flagged, 'voided_at', r.voided_at, 'reviewed_at', r.reviewed_at) from odometer_readings r where r.service_id = s.id order by r.created_at desc limit 1),
    'previous_km', (select max(r.km) from odometer_readings r where r.plate = s.plate and r.voided_at is null and r.service_id is distinct from s.id and r.created_at < s.created_at),
    'rating', (select to_jsonb(r) from ratings r where r.service_id = s.id), 'log', private.log_of(null, null, null, s.id)) into o
  from services s join vehicles v on v.plate = s.plate where s.id = p_id;
  if o is null then raise exception 'Serviço não encontrado.'; end if;
  return o;
end $$;

-- ---------- answers to the queue ----------
create function public.staff_decide_invoice(p_service uuid, p_accept boolean, p_total numeric, p_note text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s services; t numeric; r text := nullif(left(trim(p_note), 500), '');
begin
  perform private.staff();
  select * into s from services where id = p_service for update;
  if s.id is null or s.invoice_status <> 'analise' then raise exception 'Esta nota já foi respondida.'; end if;
  t := s.labor_value + s.parts_value + s.detailing_value;
  if p_accept is null then raise exception 'Informe a decisão.'; end if;
  if not p_accept then r := private.reason(p_note); end if;
  if p_accept and (p_total is null or round(p_total, 2) <> round(t, 2)) then
    raise exception 'O total da nota precisa ser igual ao do serviço. Recuse a nota ou corrija o serviço.';
  end if;
  update services set invoice_status = case when p_accept then 'verificada' else 'recusada' end, invoice_total = p_total, invoice_note = r where id = p_service;
  perform private.log(case when p_accept then 'Verificou a nota fiscal' else 'Recusou a nota fiscal' end, 'servico', private.car(s.plate) || ' · ' || left(s.work_done, 60), r,
    jsonb_build_object('total da nota', jsonb_build_array(s.invoice_total, p_total)), s.plate, s.owner_id, s.shop_id, s.id);
end $$;

create function public.staff_decide_contest(p_service uuid, p_decision text, p_answer text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s services; r text := private.reason(p_answer); a text; v_shop uuid;
begin
  perform private.staff();
  select * into s from services where id = p_service for update;
  if s.id is null or s.status <> 'contestado' then raise exception 'Esta contestação já foi respondida.'; end if;
  if p_decision is null or p_decision not in ('manter', 'reconfirmar', 'anular') then raise exception 'Escolha a decisão.'; end if;
  update services set status = case p_decision when 'manter' then 'confirmado' when 'anular' then 'anulado' else 'aguardando' end,
         confirmed_at = case when p_decision = 'manter' then now() end, contest_answer = r, contest_decided_at = now() where id = p_service;
  if p_decision = 'anular' then
    update odometer_readings set voided_at = now() where service_id = p_service and voided_at is null;
    perform private.reflag(s.plate);
  end if;
  a := case p_decision when 'manter' then 'O serviço foi mantido.' when 'anular' then 'O serviço foi anulado e saiu do histórico de venda.' else 'O serviço foi corrigido e espera a confirmação do dono.' end || ' ' || r;
  select account_id into v_shop from shops where id = s.shop_id;
  perform private.tell(s.owner_id, s.id::text, 'Contestação respondida', a, '/servico/' || s.id);
  perform private.tell(v_shop, s.id::text, 'Contestação respondida', a, '/servicos');
  perform private.log(case p_decision when 'manter' then 'Manteve o serviço contestado' when 'anular' then 'Anulou o serviço contestado' else 'Devolveu o serviço para o dono confirmar' end,
    'servico', private.car(s.plate) || ' · ' || left(s.work_done, 60), r, null, s.plate, s.owner_id, s.shop_id, s.id);
end $$;

create or replace function public.decide_km_correction(p_id uuid, p_accept boolean, p_answer text)
returns void language plpgsql security definer set search_path = public, private as $$
declare c km_corrections; o odometer_readings; me uuid := (select auth.uid()); v_owner uuid;
begin
  if me is not null then perform private.staff(); end if;      -- the database console has no signed-in person
  if p_accept is null or coalesce(trim(p_answer), '') = '' then raise exception 'Informe a decisão e a resposta para o proprietário.'; end if;
  select * into c from km_corrections where id = p_id and status = 'pendente' for update;
  if c.id is null then raise exception 'Este pedido já foi respondido.'; end if;
  update km_corrections set status = case when p_accept then 'aceita' else 'recusada' end, answer = left(trim(p_answer), 500),
         decided_by = me, decided_at = now() where id = p_id;
  select * into o from odometer_readings where id = c.reading_id;
  if p_accept then
    update odometer_readings set voided_at = now() where id = o.id;
    perform private.reflag(o.plate);
  end if;
  select owner_id into v_owner from vehicles where plate = o.plate;
  perform private.notify(v_owner, case when p_accept then 'km_correcao_aceita' else 'km_correcao_recusada' end, o.id::text, now(),
    jsonb_build_object('plate', o.plate, 'km', o.km));
  perform private.log(case when p_accept then 'Anulou a km a pedido do dono' else 'Recusou a correção de km' end, 'carro', private.car(o.plate), left(trim(p_answer), 500),
    jsonb_build_object('km', jsonb_build_array(o.km, case when p_accept then null else o.km end)), o.plate, v_owner);
end $$;

create function public.staff_decide_coverage(p_id uuid, p_status text, p_note text)
returns void language plpgsql security definer set search_path = public, private as $$
declare c vehicle_coverages; r text := nullif(left(trim(p_note), 500), '');
begin
  perform private.staff();
  if p_status is null or p_status not in ('verificada', 'recusada', 'cancelada') then raise exception 'Informe a decisão.'; end if;
  if p_status <> 'verificada' then r := private.reason(p_note); end if;
  select * into c from vehicle_coverages where id = p_id for update;
  if c.id is null or c.status = p_status or c.status = 'cancelada' then raise exception 'Esta cobertura já foi respondida.'; end if;
  if p_status = 'verificada' and c.document_path is null then raise exception 'Não há documento para conferir.'; end if;
  update vehicle_coverages set status = p_status, review_note = r where id = p_id;
  perform private.tell(c.owner_id, c.id::text, case p_status when 'verificada' then 'Cobertura verificada' when 'recusada' then 'Documento recusado' else 'Cobertura encerrada' end,
    c.provider_name || ', ' || c.plate || '. ' || coalesce(r, 'O carro ganhou o selo.'), '/carro/' || c.plate || '?aba=documentos');
  perform private.log(case p_status when 'verificada' then 'Verificou a cobertura' when 'recusada' then 'Recusou o documento da cobertura' else 'Encerrou a cobertura' end,
    'carro', private.car(c.plate), r, jsonb_build_object(c.provider_name, jsonb_build_array(c.status, p_status)), c.plate, c.owner_id);
end $$;

create function public.staff_decide_payment(p_id uuid, p_accept boolean, p_note text)
returns void language plpgsql security definer set search_path = public, private as $$
declare p coverage_payments; c vehicle_coverages; r text := nullif(left(trim(p_note), 500), '');
begin
  perform private.staff();
  if p_accept is null then raise exception 'Informe a decisão.'; end if;
  if not p_accept then r := private.reason(p_note); end if;
  select * into p from coverage_payments where id = p_id for update;
  if p.id is null or p.status <> 'em_analise' then raise exception 'Este comprovante já foi respondido.'; end if;
  select * into c from vehicle_coverages where id = p.coverage_id;
  update coverage_payments set status = case when p_accept then 'verificada' else 'recusada' end, review_note = r where id = p_id;
  perform private.tell(c.owner_id, p.id::text, case when p_accept then 'Pagamento conferido' else 'Comprovante recusado' end,
    c.provider_name || ', ' || to_char(p.ref_month, 'MM/YYYY') || '. ' || coalesce(r, 'O selo do carro foi atualizado.'), '/carro/' || c.plate || '?aba=documentos');
  perform private.log(case when p_accept then 'Verificou o comprovante' else 'Recusou o comprovante' end || ' de ' || to_char(p.ref_month, 'MM/YYYY'), 'carro', private.car(c.plate), r, null, c.plate, c.owner_id);
end $$;

create function public.staff_close_request(p_kind text, p_id uuid, p_note text)
returns void language plpgsql security definer set search_path = public, private as $$
declare v_label text; v_shop uuid;
begin
  perform private.staff();
  if p_kind = 'indicacao' then
    update shop_suggestions set handled_at = now() where id = p_id and handled_at is null returning name into v_label;
  elsif p_kind = 'plano' then
    update plan_requests set handled_at = now() where id = p_id and handled_at is null returning shop_id into v_shop;
    select trade_name into v_label from shops where id = v_shop;
  end if;
  if v_label is null then raise exception 'Este pedido já foi respondido.'; end if;
  perform private.log(case p_kind when 'plano' then 'Encerrou o pedido de plano' else 'Encerrou a indicação' end, 'oficina', v_label, private.reason(p_note), null, null, null, v_shop);
end $$;

-- ---------- car ----------
create function public.staff_edit_vehicle(p_plate text, p_changes jsonb, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare v vehicles; n vehicles; r text := private.reason(p_reason); c jsonb; d jsonb;
begin
  perform private.staff();
  c := private.pick(p_changes, array['brand', 'model', 'version', 'model_year', 'manufacture_year', 'color', 'engine', 'power', 'fuel', 'transmission', 'usage', 'vehicle_type', 'previous_owners_declared']);
  select * into v from vehicles where plate = p_plate for update;
  if v.plate is null then raise exception 'Carro não encontrado.'; end if;
  n := jsonb_populate_record(v, c);
  if n.brand is null or n.model is null then raise exception 'Informe a marca e o modelo.'; end if;
  if n.model_year not between 1900 and extract(year from now())::int + 2 then raise exception 'Informe um ano válido.'; end if;
  d := private.diff(to_jsonb(v), to_jsonb(n));
  if d = '{}' then raise exception 'Informe o que mudou.'; end if;
  update vehicles set (brand, model, version, model_year, manufacture_year, color, engine, power, fuel, transmission, usage, vehicle_type, previous_owners_declared)
    = (n.brand, n.model, n.version, n.model_year, n.manufacture_year, n.color, n.engine, n.power, n.fuel, n.transmission, n.usage, n.vehicle_type, n.previous_owners_declared) where plate = p_plate;
  perform private.log('Corrigiu os dados do carro', 'carro', private.car(p_plate), r, d, p_plate, v.owner_id);
end $$;

create function public.staff_change_plate(p_plate text, p_new text, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare v vehicles; r text := private.reason(p_reason); n text := upper(regexp_replace(coalesce(p_new, ''), '[^A-Za-z0-9]', '', 'g'));
begin
  perform private.staff();
  if n !~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$' then raise exception 'Confira a placa nova.'; end if;
  select * into v from vehicles where plate = p_plate for update;
  if v.plate is null then raise exception 'Carro não encontrado.'; end if;
  if exists (select 1 from vehicles where plate = n) then raise exception 'Já existe outro carro com a placa %. Abra a ficha dele antes de continuar.', n; end if;
  update vehicles set plate = n where plate = p_plate;
  update notifications set data = data || jsonb_build_object('plate', n) where data->>'plate' = p_plate;
  update notifications set ref_id = n where kind like 'vinculo%' and ref_id = p_plate;
  update staff_log set plate = n where plate = p_plate;
  perform private.tell(v.owner_id, n, 'Placa corrigida', 'A placa do seu ' || v.brand || ' ' || v.model || ' mudou de ' || p_plate || ' para ' || n || '.', '/carro/' || n);
  perform private.log('Corrigiu a placa', 'carro', private.car(n), r, jsonb_build_object('plate', jsonb_build_array(p_plate, n)), n, v.owner_id);
end $$;

-- p_person null takes the car out of the account; the history stays with the plate.
create function public.staff_set_owner(p_plate text, p_person uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare v vehicles; r text := private.reason(p_reason); v_name text; n int; v_old text;
begin
  perform private.staff();
  select * into v from vehicles where plate = p_plate for update;
  if v.plate is null then raise exception 'Carro não encontrado.'; end if;
  if v.owner_id is not distinct from p_person then raise exception 'Este carro já está assim.'; end if;
  select full_name into v_old from profiles where id = v.owner_id;
  if p_person is not null then
    select full_name into v_name from profiles where id = p_person and kind = 'owner';
    if not found then raise exception 'Escolha uma conta de proprietário.'; end if;
  end if;
  update vehicle_transfers set status = 'cancelada', decided_at = now() where plate = p_plate and status = 'pendente';
  if p_person is not null and v.owner_id is not null then
    update vehicle_ownerships set ended_at = current_date, end_reason = 'outro' where plate = p_plate and ended_at is null;
    select coalesce(max(owner_number), 0) + 1 into n from vehicle_ownerships where plate = p_plate;
    insert into vehicle_ownerships (plate, owner_number, owner_id, owner_name) values (p_plate, n, p_person, v_name);
  end if;
  update vehicles set owner_id = p_person where plate = p_plate;
  -- the new owner decides again which shops may see the car
  update vehicle_links set status = case when p_person is null then 'removido' else 'pendente' end, decided_at = case when p_person is null then now() end
    where plate = p_plate and status = 'ativo';
  perform private.tell(v.owner_id, p_plate || '-saiu', 'Carro saiu da sua conta', 'A equipe tirou o ' || p_plate || ' da sua conta. ' || r, '/ajuda');
  perform private.tell(p_person, p_plate || '-entrou', 'Carro na sua conta', 'A equipe colocou o ' || p_plate || ' na sua conta.', '/carro/' || p_plate);
  perform private.log(case when p_person is null then 'Tirou o carro da conta' else 'Mudou o dono do carro' end, 'carro', private.car(p_plate), r,
    jsonb_build_object('owner', jsonb_build_array(v_old, v_name)), p_plate, coalesce(p_person, v.owner_id));
end $$;

create function public.staff_delete_vehicle(p_plate text, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare v vehicles; r text := private.reason(p_reason);
begin
  perform private.staff();
  select * into v from vehicles where plate = p_plate for update;
  if v.plate is null then raise exception 'Carro não encontrado.'; end if;
  if exists (select 1 from services where plate = p_plate and shop_id is not null) then
    raise exception 'Este carro tem serviço de oficina e não pode ser apagado. Tire o carro da conta.';
  end if;
  perform private.log('Apagou o carro', 'carro', private.car(p_plate), r, jsonb_build_object('carro', jsonb_build_array(to_jsonb(v) - 'lookup_raw', null)), p_plate, v.owner_id);
  perform private.tell(v.owner_id, p_plate || '-saiu', 'Carro apagado', 'A equipe apagou o cadastro do ' || p_plate || '. ' || r, '/ajuda');
  delete from vehicles where plate = p_plate;
end $$;

create function public.staff_void_km(p_reading uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare o odometer_readings; r text := private.reason(p_reason); v_owner uuid;
begin
  perform private.staff();
  select * into o from odometer_readings where id = p_reading for update;
  if o.id is null or o.voided_at is not null then raise exception 'Este registro já foi anulado.'; end if;
  if o.source <> 'proprietario' then raise exception 'A km da oficina é corrigida no serviço.'; end if;
  if exists (select 1 from km_corrections where reading_id = p_reading and status = 'pendente') then raise exception 'Há um pedido do dono sobre este registro. Responda ao pedido.'; end if;
  update odometer_readings set voided_at = now() where id = p_reading;
  perform private.reflag(o.plate);
  select owner_id into v_owner from vehicles where plate = o.plate;
  perform private.tell(v_owner, o.id::text, 'Km anulada pela equipe', 'O registro de ' || replace(to_char(o.km, 'FM999,999,999'), ',', '.') || ' km do ' || o.plate || ' foi anulado. ' || r, '/carro/' || o.plate || '/km');
  perform private.log('Anulou uma km do dono', 'carro', private.car(o.plate), r, jsonb_build_object('km', jsonb_build_array(o.km, null)), o.plate, v_owner);
end $$;

create function public.staff_review_km(p_reading uuid, p_note text)
returns void language plpgsql security definer set search_path = public, private as $$
declare o odometer_readings;
begin
  perform private.staff();
  update odometer_readings set reviewed_at = now() where id = p_reading and flagged and reviewed_at is null returning * into o;
  if o.id is null then raise exception 'Este registro já foi conferido.'; end if;
  perform private.log('Conferiu a km menor', 'carro', private.car(o.plate), private.reason(p_note), null, o.plate, null, (select shop_id from services where id = o.service_id), o.service_id);
end $$;

create function public.staff_end_link(p_plate text, p_shop uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare v_name text := (select trade_name from shops where id = p_shop); r text := private.reason(p_reason);
begin
  perform private.staff();
  update vehicle_links set status = 'removido', decided_at = now() where plate = p_plate and shop_id = p_shop and status in ('ativo', 'pendente', 'convite');
  if not found then raise exception 'Este acesso já foi removido.'; end if;
  perform private.log('Tirou o acesso da oficina ' || v_name, 'carro', private.car(p_plate), r, null, p_plate, (select owner_id from vehicles where plate = p_plate), p_shop);
end $$;

create function public.staff_cancel_transfer(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare t vehicle_transfers; r text := private.reason(p_reason);
begin
  perform private.staff();
  update vehicle_transfers set status = 'cancelada', decided_at = now() where id = p_id and status = 'pendente' returning * into t;
  if t.id is null then raise exception 'Esta transferência já foi respondida.'; end if;
  perform private.tell(t.from_owner, t.id::text, 'Transferência cancelada', 'A equipe cancelou a transferência do ' || t.plate || '. ' || r, '/carro/' || t.plate);
  perform private.log('Cancelou a transferência', 'carro', private.car(t.plate), r, null, t.plate, t.from_owner);
end $$;

-- ---------- service ----------
create function public.staff_edit_service(p_id uuid, p_changes jsonb, p_parts jsonb, p_reconfirm boolean, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s services; n services; r text := private.reason(p_reason); c jsonb; d jsonb; o odometer_readings; old_parts jsonb; v_shop uuid;
begin
  perform private.staff();
  c := private.pick(p_changes, array['category', 'service_date', 'odometer_km', 'problem', 'work_done', 'labor_hours', 'labor_value', 'detailing_value', 'mechanic_name']);
  select * into s from services where id = p_id for update;
  if s.id is null then raise exception 'Serviço não encontrado.'; end if;
  if s.status = 'anulado' then raise exception 'Este serviço foi anulado.'; end if;
  n := jsonb_populate_record(s, c);
  if n.problem is null or n.work_done is null or n.service_date is null or n.category is null then raise exception 'Preencha o serviço, a data e o tipo.'; end if;
  if n.service_date > current_date then raise exception 'A data do serviço não pode ser no futuro.'; end if;
  if n.odometer_km is null and n.category <> 'estetica' and not s.declared then raise exception 'Informe a quilometragem do painel.'; end if;
  if n.odometer_km is not null and (s.declared or n.odometer_km not between 1 and 2000000) then raise exception 'Informe uma quilometragem válida.'; end if;
  n.labor_hours := coalesce(n.labor_hours, 0); n.labor_value := coalesce(n.labor_value, 0); n.detailing_value := coalesce(n.detailing_value, 0);
  if least(n.labor_hours, n.labor_value, n.detailing_value) < 0 then raise exception 'Os valores não podem ser negativos.'; end if;
  if p_parts is not null then
    if jsonb_typeof(p_parts) <> 'array' or jsonb_array_length(p_parts) > 60 then raise exception 'Informe no máximo 60 peças.'; end if;
    select coalesce(jsonb_agg(jsonb_build_object('name', name, 'quantity', quantity, 'unit_value', unit_value) order by name), '[]') into old_parts from service_parts where service_id = p_id;
    delete from service_parts where service_id = p_id;
    insert into service_parts (service_id, name, quantity, unit_value)
      select p_id, trim(x->>'name'), (x->>'quantity')::int, round((x->>'unit_value')::numeric, 2) from jsonb_array_elements(p_parts) x;
    select coalesce(sum(quantity * unit_value), 0) into n.parts_value from service_parts where service_id = p_id;
  end if;
  d := private.diff(to_jsonb(s), to_jsonb(n));
  if p_parts is not null then
    c := (select coalesce(jsonb_agg(jsonb_build_object('name', name, 'quantity', quantity, 'unit_value', unit_value) order by name), '[]') from service_parts where service_id = p_id);
    if c is distinct from old_parts then d := d || jsonb_build_object('parts', jsonb_build_array(old_parts, c)); end if;
  end if;
  if d = '{}' then raise exception 'Informe o que mudou.'; end if;
  -- the invoice was checked against the old total
  if n.invoice_status = 'verificada' and n.labor_value + n.parts_value + n.detailing_value <> s.labor_value + s.parts_value + s.detailing_value then n.invoice_status := 'analise'; end if;
  if p_reconfirm and s.owner_id is not null and not s.declared then
    n.status := 'aguardando'; n.confirmed_at := null;
    if s.status = 'contestado' then n.contest_answer := r; n.contest_decided_at := now(); end if;
  end if;
  update services set (category, service_date, odometer_km, problem, work_done, labor_hours, labor_value, detailing_value, parts_value, mechanic_name, invoice_status, status, confirmed_at, contest_answer, contest_decided_at)
    = (n.category, n.service_date, n.odometer_km, n.problem, n.work_done, n.labor_hours, n.labor_value, n.detailing_value, n.parts_value, n.mechanic_name, n.invoice_status, n.status, n.confirmed_at, n.contest_answer, n.contest_decided_at)
    where id = p_id;
  -- the car's km follows the corrected service
  select * into o from odometer_readings where service_id = p_id order by created_at desc limit 1;
  if o.id is null and n.odometer_km is not null then
    insert into odometer_readings (plate, km, read_on, source, service_id, note) values (s.plate, n.odometer_km, n.service_date, 'oficina', p_id, 'Informada pela equipe: ' || r);
  elsif o.id is not null and (o.km is distinct from n.odometer_km or o.read_on <> n.service_date or (o.voided_at is not null) <> (n.odometer_km is null)) then
    update odometer_readings set km = coalesce(n.odometer_km, km), read_on = n.service_date, voided_at = case when n.odometer_km is null then now() end, reviewed_at = null where id = o.id;
  end if;
  perform private.reflag(s.plate);
  if n.status = 'aguardando' and s.status <> 'aguardando' then perform private.notify(s.owner_id, 'confirmar_servico', p_id::text);
  else perform private.tell(s.owner_id, p_id::text, 'Serviço corrigido pela equipe', 'O serviço do ' || s.plate || ' foi corrigido. ' || r, '/servico/' || p_id); end if;
  select account_id into v_shop from shops where id = s.shop_id;
  perform private.tell(v_shop, p_id::text, 'Serviço corrigido pela equipe', 'O serviço do ' || s.plate || ' foi corrigido. ' || r, '/servicos');
  perform private.log('Corrigiu o serviço', 'servico', private.car(s.plate) || ' · ' || left(n.work_done, 60), r, d, s.plate, s.owner_id, s.shop_id, s.id);
end $$;

create function public.staff_void_service(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s services; r text := private.reason(p_reason); v_shop uuid;
begin
  perform private.staff();
  select * into s from services where id = p_id for update;
  if s.id is null or s.status = 'anulado' then raise exception 'Este serviço já foi anulado.'; end if;
  if s.status = 'contestado' then raise exception 'Este serviço foi contestado. Responda à contestação.'; end if;
  update services set status = 'anulado' where id = p_id;
  update odometer_readings set voided_at = now() where service_id = p_id and voided_at is null;
  perform private.reflag(s.plate);
  select account_id into v_shop from shops where id = s.shop_id;
  perform private.tell(s.owner_id, p_id::text, 'Serviço anulado', 'A equipe anulou um serviço do ' || s.plate || '. ' || r, '/servico/' || p_id);
  perform private.tell(v_shop, p_id::text, 'Serviço anulado', 'A equipe anulou um serviço do ' || s.plate || '. ' || r, '/servicos');
  perform private.log('Anulou o serviço', 'servico', private.car(s.plate) || ' · ' || left(s.work_done, 60), r, jsonb_build_object('status', jsonb_build_array(s.status, 'anulado')), s.plate, s.owner_id, s.shop_id, s.id);
end $$;

create function public.staff_remove_review(p_service uuid, p_part text, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s services; t ratings; r text := private.reason(p_reason);
begin
  perform private.staff();
  select * into s from services where id = p_service;
  select * into t from ratings where service_id = p_service for update;
  if t.service_id is null then raise exception 'Esta avaliação já foi removida.'; end if;
  if p_part = 'comentario' then update ratings set comment = null, shop_reply = null where service_id = p_service;
  elsif p_part = 'resposta' then update ratings set shop_reply = null where service_id = p_service;
  elsif p_part = 'tudo' then delete from ratings where service_id = p_service;
  else raise exception 'Escolha o que remover.'; end if;
  perform private.log(case p_part when 'comentario' then 'Removeu o comentário da avaliação' when 'resposta' then 'Removeu a resposta da oficina' else 'Removeu a avaliação' end,
    'servico', private.car(s.plate), r, jsonb_build_object('avaliação', jsonb_build_array(to_jsonb(t), null)), s.plate, s.owner_id, s.shop_id, s.id);
end $$;

-- ---------- person ----------
create function public.staff_edit_person(p_id uuid, p_changes jsonb, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare p profiles; n profiles; r text := private.reason(p_reason); d jsonb;
begin
  perform private.staff();
  select * into p from profiles where id = p_id for update;
  if p.id is null then raise exception 'Conta não encontrada.'; end if;
  n := jsonb_populate_record(p, private.pick(p_changes, array['full_name', 'phone']));
  if n.full_name is null or length(n.full_name) < 3 then raise exception 'Informe o nome.'; end if;
  if n.phone is not null and n.phone !~ '^[0-9]{10,13}$' then raise exception 'Informe o celular com DDD.'; end if;
  d := private.diff(to_jsonb(p), to_jsonb(n));
  if d = '{}' then raise exception 'Informe o que mudou.'; end if;
  update profiles set full_name = n.full_name, phone = n.phone, whatsapp = case when whatsapp_opt_in then n.phone end where id = p_id;
  update vehicle_ownerships set owner_name = n.full_name where owner_id = p_id;
  perform private.log('Corrigiu os dados da pessoa', 'pessoa', n.full_name, r, d, null, p_id);
end $$;

-- The login stops at once; a phone that is already in leaves in up to one hour.
create function public.staff_block_person(p_id uuid, p_block boolean, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare p profiles; r text := private.reason(p_reason);
begin
  perform private.staff();
  select * into p from profiles where id = p_id;
  if p.id is null or p_block is null then raise exception 'Conta não encontrada.'; end if;
  if p.kind = 'staff' then raise exception 'Contas da equipe são tratadas na tela Equipe.'; end if;
  update auth.users set banned_until = case when p_block then timestamptz '2999-01-01' end where id = p_id;
  if p_block then delete from auth.sessions where user_id = p_id; end if;
  perform private.log(case when p_block then 'Bloqueou a conta' else 'Desbloqueou a conta' end, 'pessoa', coalesce(p.full_name, 'Sem nome'), r, null, null, p_id);
end $$;

create function public.staff_delete_person(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare p profiles; r text := private.reason(p_reason);
begin
  perform private.staff();
  select * into p from profiles where id = p_id;
  if p.id is null then raise exception 'Conta não encontrada.'; end if;
  if p.kind = 'staff' then raise exception 'Contas da equipe são tratadas na tela Equipe.'; end if;
  perform private.erase_account(p_id);
  perform private.log('Excluiu uma conta', 'pessoa', 'Conta excluída', r, null, null, p_id);
end $$;

-- ---------- shop ----------
create function public.staff_edit_shop(p_id uuid, p_changes jsonb, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s shops; n shops; r text := private.reason(p_reason); d jsonb;
begin
  perform private.staff();
  select * into s from shops where id = p_id for update;
  if s.id is null then raise exception 'Empresa não encontrada.'; end if;
  n := jsonb_populate_record(s, private.pick(p_changes, array['legal_name', 'trade_name', 'cnpj', 'state_registration', 'phone', 'email', 'cep', 'street', 'number', 'district', 'city', 'state', 'lat', 'lng', 'specialties', 'brands', 'about']));
  if n.legal_name is null or n.trade_name is null or n.phone is null or n.email is null or n.cep is null or n.street is null or n.number is null or n.district is null or n.city is null or n.state is null then
    raise exception 'Preencha todos os dados obrigatórios da empresa.';
  end if;
  if n.cnpj is distinct from s.cnpj then
    if n.cnpj is null or n.cnpj !~ '^[0-9]{14}$' then raise exception 'Confira o CNPJ.'; end if;
    if exists (select 1 from shops where cnpj = n.cnpj) then raise exception 'Já existe outra empresa com este CNPJ.'; end if;
  end if;
  n.specialties := coalesce(n.specialties, '{}'); n.brands := coalesce(n.brands, '{}');
  d := private.diff(to_jsonb(s), to_jsonb(n));
  if d = '{}' then raise exception 'Informe o que mudou.'; end if;
  update shops set (legal_name, trade_name, cnpj, state_registration, phone, email, cep, street, number, district, city, state, lat, lng, specialties, brands, about)
    = (n.legal_name, n.trade_name, n.cnpj, n.state_registration, n.phone, n.email, n.cep, n.street, n.number, n.district, n.city, n.state, n.lat, n.lng, n.specialties, n.brands, n.about) where id = p_id;
  perform private.log('Corrigiu os dados da empresa', 'oficina', n.trade_name, r, d, null, s.account_id, p_id);
end $$;

-- em_analise + note = asks the company to fix something; it leaves the queue until the data changes.
create function public.staff_set_shop_status(p_id uuid, p_status text, p_note text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s shops; r text := nullif(left(trim(p_note), 500), '');
begin
  perform private.staff();
  if p_status is null or p_status not in ('aprovada', 'em_analise', 'suspensa') then raise exception 'Informe a decisão.'; end if;
  if p_status <> 'aprovada' then r := private.reason(p_note); end if;
  select * into s from shops where id = p_id for update;
  if s.id is null or s.account_id is null then raise exception 'Empresa não encontrada.'; end if;
  if p_status = 'aprovada' and s.status = 'aprovada' then raise exception 'Esta empresa já está aprovada.'; end if;
  update shops set status = p_status, review_note = case when p_status <> 'aprovada' then r end where id = p_id;
  if p_status = 'em_analise' then perform private.tell(s.account_id, p_id::text, 'Corrija os dados da empresa', r, '/empresa/dados');
  elsif p_status = 'suspensa' then perform private.tell(s.account_id, p_id::text, 'Empresa suspensa', r, '/ajuda'); end if;
  perform private.log(case p_status when 'aprovada' then 'Aprovou a empresa' when 'suspensa' then 'Suspendeu a empresa' else 'Pediu correção do cadastro' end,
    'oficina', s.trade_name, r, private.diff(jsonb_build_object('status', s.status), jsonb_build_object('status', p_status)), null, s.account_id, p_id);
end $$;

create function public.staff_set_plan(p_id uuid, p_plan text, p_founder boolean, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare s shops; r text := private.reason(p_reason);
begin
  perform private.staff();
  if p_plan is null or p_plan not in ('gratis', 'pro', 'plus') then raise exception 'Escolha o plano.'; end if;
  select * into s from shops where id = p_id for update;
  if s.id is null then raise exception 'Empresa não encontrada.'; end if;
  if s.plan = p_plan and s.founder is not distinct from coalesce(p_founder, false) then raise exception 'Este já é o plano da empresa.'; end if;
  update shops set plan = p_plan, founder = coalesce(p_founder, false) where id = p_id;
  update plan_requests set handled_at = now() where shop_id = p_id and handled_at is null;
  if s.plan <> p_plan then perform private.tell(s.account_id, p_id::text || '-plano', 'Plano alterado', 'Sua empresa agora está no plano ' || case p_plan when 'gratis' then 'Grátis' else initcap(p_plan) end || '.', '/planos'); end if;
  perform private.log('Mudou o plano da empresa', 'oficina', s.trade_name, r,
    private.diff(jsonb_build_object('plan', s.plan, 'founder', s.founder), jsonb_build_object('plan', p_plan, 'founder', coalesce(p_founder, false))), null, s.account_id, p_id);
end $$;

create function public.staff_remove_shop_photo(p_media uuid, p_reason text)
returns text language plpgsql security definer set search_path = public, private as $$
declare m shop_media; r text := private.reason(p_reason); s shops;
begin
  perform private.staff();
  delete from shop_media where id = p_media returning * into m;
  if m.id is null then raise exception 'Esta foto já foi removida.'; end if;
  select * into s from shops where id = m.shop_id;
  perform private.tell(s.account_id, m.id::text, 'Foto removida', 'A equipe removeu uma foto do seu perfil. ' || r, '/empresa/perfil');
  perform private.log('Removeu uma foto da empresa', 'oficina', s.trade_name, r, null, null, s.account_id, s.id);
  return m.storage_path;       -- the app deletes the file
end $$;

-- ---------- support: the team's side ----------
create function public.staff_ticket(p_id uuid) returns jsonb language plpgsql stable security definer set search_path = public, private as $$
declare o jsonb;
begin
  perform private.staff();
  select to_jsonb(t) || jsonb_build_object('person', private.person(t.user_id),
    'shop', (select jsonb_build_object('id', s.id, 'trade_name', s.trade_name, 'status', s.status) from shops s where s.account_id = t.user_id),
    'cars', (select coalesce(jsonb_agg(jsonb_build_object('plate', v.plate, 'brand', v.brand, 'model', v.model) order by v.created_at), '[]') from vehicles v where v.owner_id = t.user_id),
    'messages', (select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'from_team', m.from_team, 'author', p.full_name, 'body', m.body, 'created_at', m.created_at) order by m.id), '[]')
                 from support_messages m left join profiles p on p.id = m.sender_id where m.ticket_id = t.id)) into o
  from support_tickets t where t.id = p_id;
  if o is null then raise exception 'Atendimento não encontrado.'; end if;
  return o;
end $$;
create function public.staff_tickets(p_status text) returns jsonb language plpgsql stable security definer set search_path = public, private as $$
begin
  perform private.staff();
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select t.id, t.number, t.subject, t.status, t.plate, t.updated_at, p.full_name person, p.kind, (select s.trade_name from shops s where s.account_id = p.id) shop,
           (select left(m.body, 140) from support_messages m where m.ticket_id = t.id order by m.id desc limit 1) last_body
    from support_tickets t join profiles p on p.id = t.user_id where p_status is null or t.status = p_status order by t.updated_at desc limit 200) x);
end $$;
create function public.staff_reply_ticket(p_id uuid, p_body text, p_done boolean)
returns void language plpgsql security definer set search_path = public, private as $$
declare t support_tickets; me uuid := private.staff();
begin
  select * into t from support_tickets where id = p_id for update;
  if t.id is null then raise exception 'Atendimento não encontrado.'; end if;
  if coalesce(trim(p_body), '') = '' and not coalesce(p_done, false) then raise exception 'Escreva a mensagem.'; end if;
  if coalesce(trim(p_body), '') <> '' then
    insert into support_messages (ticket_id, sender_id, from_team, body) values (p_id, me, true, left(trim(p_body), 4000));
    perform private.notify(t.user_id, 'suporte', p_id::text, now(), jsonb_build_object('subject', t.subject));
  end if;
  update support_tickets set status = case when p_done then 'resolvido' else 'respondido' end, updated_at = now() where id = p_id;
end $$;
create function public.staff_open_ticket(p_person uuid, p_subject text, p_body text, p_plate text)
returns uuid language plpgsql security definer set search_path = public, private as $$
declare me uuid := private.staff(); v_id uuid;
begin
  if not exists (select 1 from profiles where id = p_person and kind <> 'staff') then raise exception 'Conta não encontrada.'; end if;
  if coalesce(length(trim(p_subject)), 0) < 3 or coalesce(trim(p_body), '') = '' then raise exception 'Escreva o assunto e a mensagem.'; end if;
  insert into support_tickets (user_id, subject, plate, status) values (p_person, left(trim(p_subject), 120), p_plate, 'respondido') returning id into v_id;
  insert into support_messages (ticket_id, sender_id, from_team, body) values (v_id, me, true, left(trim(p_body), 4000));
  perform private.notify(p_person, 'suporte', v_id::text, now(), jsonb_build_object('subject', trim(p_subject)));
  return v_id;
end $$;

-- ---------- models and their pictures ----------
create function public.staff_models() returns jsonb language plpgsql stable security definer set search_path = public, private as $$
begin
  perform private.staff();
  return (select coalesce(jsonb_agg(to_jsonb(x)), '[]') from (
    select vehicle_type, brand, model, model_year, count(*) n from vehicles group by 1, 2, 3, 4 order by 5 desc, 2, 3 limit 1000) x);
end $$;
create function public.staff_save_car_photo(p_id uuid, p_data jsonb)
returns uuid language plpgsql security definer set search_path = public, private as $$
declare me uuid := private.staff(); o car_photos; n car_photos; c jsonb;
begin
  c := private.pick(p_data, array['vehicle_type', 'brand', 'model', 'year_from', 'year_to', 'body', 'path', 'credit', 'license', 'source_url']);
  if p_id is not null then
    select * into o from car_photos where id = p_id for update;
    if o.id is null then raise exception 'Esta imagem já foi removida.'; end if;
  end if;
  n := jsonb_populate_record(o, c);
  if n.brand is null or n.model is null or n.vehicle_type is null then raise exception 'Informe o tipo, a marca e o modelo.'; end if;
  if n.path is null and n.body is null then raise exception 'Envie a foto ou escolha o formato do carro.'; end if;
  if n.path is not null and n.credit is null then raise exception 'Informe de quem é a foto.'; end if;
  if n.source_url is not null and n.source_url !~ '^https://' then raise exception 'Confira o link da foto.'; end if;
  if n.year_to < n.year_from then raise exception 'Confira os anos.'; end if;
  if p_id is null then
    insert into car_photos (vehicle_type, brand, model, year_from, year_to, body, path, credit, license, source_url, created_by)
      values (n.vehicle_type, n.brand, n.model, n.year_from, n.year_to, n.body, n.path, n.credit, n.license, n.source_url, me) returning id into n.id;
  else
    update car_photos set (vehicle_type, brand, model, year_from, year_to, body, path, credit, license, source_url)
      = (n.vehicle_type, n.brand, n.model, n.year_from, n.year_to, n.body, n.path, n.credit, n.license, n.source_url) where id = p_id;
  end if;
  perform private.log(case when p_id is null then 'Adicionou a imagem do modelo' else 'Trocou a imagem do modelo' end, 'catalogo', n.brand || ' ' || n.model, null, case when p_id is not null then private.diff(to_jsonb(o), to_jsonb(n)) end);
  return n.id;
end $$;
create function public.staff_delete_car_photo(p_id uuid)
returns text language plpgsql security definer set search_path = public, private as $$
declare o car_photos;
begin
  perform private.staff();
  delete from car_photos where id = p_id returning * into o;
  if o.id is null then raise exception 'Esta imagem já foi removida.'; end if;
  perform private.log('Removeu a imagem do modelo', 'catalogo', o.brand || ' ' || o.model, null);
  return o.path;
end $$;

-- ---------- the team itself ----------
create function public.staff_team() returns jsonb language plpgsql stable security definer set search_path = public, private as $$
declare me uuid := private.staff();
begin
  return jsonb_build_object('can_manage', exists (select 1 from private.team_admins where user_id = me),
    'members', (select coalesce(jsonb_agg(private.person(p.id) || jsonb_build_object('admin', exists (select 1 from private.team_admins a where a.user_id = p.id)) order by p.created_at), '[]') from profiles p where p.kind = 'staff'));
end $$;
create function public.staff_set_member(p_email text, p_on boolean, p_reason text)
returns void language plpgsql security definer set search_path = public, private as $$
declare me uuid := private.staff(); r text := private.reason(p_reason); u uuid; p profiles;
begin
  if not exists (select 1 from private.team_admins where user_id = me) then raise exception 'Só a administração da equipe muda quem faz parte dela.'; end if;
  select id into u from auth.users where lower(email) = lower(trim(p_email)) and email_confirmed_at is not null;
  select * into p from profiles where id = u for update;
  if p.id is null then raise exception 'Não há conta confirmada com este e-mail. A pessoa precisa criar a conta e confirmar o e-mail antes.'; end if;
  if p_on then
    if p.kind = 'staff' then raise exception 'Esta pessoa já é da equipe.'; end if;
    if p.kind = 'shop' or exists (select 1 from vehicles where owner_id = u) then raise exception 'Use um e-mail só para a equipe: esta conta já tem carro ou empresa.'; end if;
    update profiles set kind = 'staff' where id = u;
  else
    if p.kind <> 'staff' then raise exception 'Esta pessoa não é da equipe.'; end if;
    if exists (select 1 from private.team_admins where user_id = u) then raise exception 'A administração não pode ser removida por aqui.'; end if;
    update profiles set kind = 'owner' where id = u;
    delete from auth.sessions where user_id = u;
  end if;
  perform private.log(case when p_on then 'Colocou na equipe' else 'Tirou da equipe' end, 'equipe', coalesce(p.full_name, p_email), r, null, null, u);
end $$;

-- ---------- permissions ----------
do $$ declare f regprocedure; begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and (p.proname like 'staff\_%' or p.proname in ('open_ticket', 'reply_ticket', 'decide_km_correction')) loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
revoke execute on function public.shop_review_guard(), public.vehicle_plate_guard() from public, anon, authenticated;
revoke all on all tables in schema private from public, anon, authenticated;
revoke execute on all functions in schema private from public, anon, authenticated;
