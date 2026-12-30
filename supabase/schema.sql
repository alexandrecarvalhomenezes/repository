-- O Meu Mecânico — first database schema for Supabase (Postgres)
-- Apply in the Supabase SQL editor. Row Level Security enforces:
--   * a shop only sees a vehicle after the owner accepted the link
--   * shops never see other shops' names or prices for the same vehicle
--   * owners see everything about their own vehicles

create extension if not exists pgcrypto;

-- ---------- accounts ----------
create type account_kind as enum ('owner', 'shop', 'staff');

create table profiles (
  id uuid primary key references auth.users on delete cascade,
  kind account_kind not null default 'owner',
  full_name text,
  phone text,
  created_at timestamptz not null default now()
);

create table shops (
  id uuid primary key default gen_random_uuid(),
  account_id uuid not null unique references profiles on delete cascade,
  legal_name text not null,          -- razão social
  trade_name text not null,          -- nome fantasia
  cnpj text not null unique,
  state_registration text,           -- inscrição estadual
  phone text not null,
  email text not null,
  cep text not null,
  street text not null,
  number text not null,
  district text not null,
  city text not null,
  state char(2) not null,
  lat double precision,
  lng double precision,
  specialties text[] not null default '{}',
  opening_hours text,
  status text not null default 'em_analise' check (status in ('em_analise','aprovada','suspensa')),
  created_at timestamptz not null default now()
);

create table shop_media (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  kind text not null check (kind in ('foto','video')),
  storage_path text not null,
  position int not null default 0
);

-- ---------- vehicles ----------
create table vehicles (
  plate text primary key check (plate ~ '^[A-Z]{3}[0-9][A-Z0-9][0-9]{2}$'),
  owner_id uuid references profiles on delete set null,   -- null = invited, no owner yet
  brand text not null,
  model text not null,
  version text,
  model_year int,
  manufacture_year int,
  engine text,
  power text,
  fuel text,
  transmission text,
  color text,
  fipe_code text,
  odometer_km int,
  lookup_source text,                -- 'placa_api', 'fipe', 'manual'
  lookup_raw jsonb,                  -- cached plate lookup, avoids paying twice
  created_at timestamptz not null default now()
);

create table vehicle_links (
  shop_id uuid not null references shops on delete cascade,
  plate text not null references vehicles on delete cascade,
  status text not null default 'pendente' check (status in ('pendente','convite','ativo','recusado','removido')),
  requested_at timestamptz not null default now(),
  decided_at timestamptz,
  primary key (shop_id, plate)
);

-- ---------- parts catalog ----------
create table parts_catalog (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null check (category in ('mecanica','estetica','funilaria','vidros','eletrica','pneus','acessorios')),
  reference_price numeric(10,2),
  image_path text                    -- white background product image in Storage
);

-- ---------- services ----------
create table services (
  id uuid primary key default gen_random_uuid(),
  plate text not null references vehicles on delete cascade,
  shop_id uuid not null references shops,
  category text not null check (category in ('mecanica','estetica','funilaria','vidros','eletrica','pneus','acessorios')),
  service_date date not null default current_date,
  odometer_km int check (odometer_km > 0),   -- mandatory except on detailing-only services (see check below)
  odometer_note text,                -- required justification when lower than the last reading
  odometer_photo_path text,          -- optional dashboard photo taken with the in-app camera
  odometer_photo_taken_at timestamptz,
  odometer_photo_lat double precision,
  odometer_photo_lng double precision,
  odometer_photo_sha256 text unique, -- the same photo can never be reused
  problem text not null,
  work_done text not null,
  labor_hours numeric(5,2) not null default 0,
  labor_value numeric(10,2) not null default 0,
  parts_value numeric(10,2) not null default 0,
  status text not null default 'aguardando' check (status in ('aguardando','confirmado','contestado')),
  invoice_status text not null default 'nenhuma' check (invoice_status in ('nenhuma','analise','verificada','recusada')),
  invoice_path text,
  invoice_total numeric(10,2),       -- value read from the invoice by staff; must match the launched total
  detailing_value numeric(10,2) not null default 0,
  contest_reason text,               -- owner contest: not done, different value, incomplete, wrong km
  contest_paid numeric(10,2),        -- what the owner says they paid
  contest_note text,
  confirmed_at timestamptz,
  created_at timestamptz not null default now()
);

create table service_parts (
  service_id uuid not null references services on delete cascade,
  part_id uuid not null references parts_catalog,
  quantity int not null default 1 check (quantity > 0),
  primary key (service_id, part_id)
);

-- auto detailing (estética automotiva) services, with emoji for the app
create table detailing_services (
  id text primary key,               -- 'vitrificacao', 'ppf', 'higienizacao', ...
  emoji text not null,
  name text not null,
  reference_price numeric(10,2)
);

create table shop_detailing_offers (
  shop_id uuid not null references shops on delete cascade,
  service_id text not null references detailing_services,
  price_from numeric(10,2),
  primary key (shop_id, service_id)
);

create table service_detailing (
  service_id uuid not null references services on delete cascade,
  detailing_id text not null references detailing_services,
  primary key (service_id, detailing_id)
);

insert into detailing_services (id, emoji, name, reference_price) values
 ('lavagem_simples','🚿','Lavagem simples',60),('lavagem_detalhada','🧽','Lavagem detalhada',150),('lavagem_seco','💧','Lavagem a seco',80),
 ('limpeza_motor','⚙️','Limpeza do motor',120),('descontaminacao','🧪','Descontaminação da pintura',180),('enceramento','🫧','Enceramento',90),
 ('polimento','✨','Polimento técnico',450),('espelhamento','🪞','Espelhamento',650),('vitrificacao','💎','Vitrificação de pintura',1200),
 ('ppf','🛡️','Película de proteção (PPF)',3500),('envelopamento','🎨','Envelopamento',2800),('insulfilm','🕶️','Insulfilm',350),
 ('higienizacao','🪑','Higienização interna',280),('couro','🛋️','Hidratação de couro',220),('oxi','🌬️','Oxi-sanitização e odores',150),
 ('ar_condicionado','❄️','Higienização do ar-condicionado',140),('farois','🔦','Restauração de faróis',180),('cristalizacao_vidros','🌧️','Cristalização de vidros',160),
 ('plasticos','🧴','Revitalização de plásticos',120),('rodas','🛞','Limpeza e proteção de rodas',130),('martelinho','🔨','Martelinho de ouro',300),
 ('pelos_pet','🐾','Remoção de pelos de pet',90);

create table ratings (
  service_id uuid primary key references services on delete cascade,
  attendance smallint check (attendance between 1 and 5),     -- atendimento
  service smallint check (service between 1 and 5),           -- serviço prestado
  proactivity smallint check (proactivity between 1 and 5),   -- proatividade
  punctuality smallint check (punctuality between 1 and 5),   -- pontualidade
  after_two_days smallint check (after_two_days between 1 and 5),
  after_tags text[] not null default '{}',
  comment text,
  shop_reply text,
  rated_at timestamptz not null default now(),
  after_rated_at timestamptz
);

create table notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references profiles on delete cascade,
  kind text not null,                -- 'vinculo', 'confirmar_servico', 'avaliar_pos', 'enviar_nf', 'nf_decidida'
  ref_id text,
  due_at timestamptz not null default now(),   -- 'avaliar_pos' is due two days after confirmation
  read_at timestamptz,
  created_at timestamptz not null default now()
);

-- ---------- odometer ----------
-- Only a business performing a service records the odometer; owners never do.
-- A reading lower than the highest previous one is rejected unless it carries a
-- justification; then it is kept and flagged. A reading without a dashboard photo
-- is kept but shown as not verified.
create table odometer_readings (
  id uuid primary key default gen_random_uuid(),
  plate text not null references vehicles on delete cascade,
  km int not null check (km > 0),
  read_on date not null default current_date,
  source text not null default 'oficina' check (source = 'oficina'),
  photo_path text,
  photo_verified boolean not null default false,   -- staff/automated checks passed
  photo_checks jsonb,                -- capture time, distance to shop, OCR match, AI-image score
  service_id uuid references services on delete cascade,
  note text,
  flagged boolean not null default false,
  created_at timestamptz not null default now()
);

create or replace function check_odometer() returns trigger language plpgsql security definer set search_path = public as $$
declare top int;
begin
  select max(km) into top from odometer_readings where plate = new.plate;
  if top is not null and new.km < top then
    if coalesce(trim(new.note), '') = '' then
      raise exception 'Quilometragem % menor que o ultimo registro (% km)', new.km, top;
    end if;
    new.flagged := true;
  end if;
  update vehicles set odometer_km = greatest(coalesce(odometer_km, 0), new.km) where plate = new.plate;
  return new;
end $$;

create trigger odometer_guard before insert on odometer_readings
  for each row execute function check_odometer();

-- each service writes its reading automatically
create or replace function service_odometer() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.odometer_km is null then return new; end if;   -- detailing without km: no reading
  insert into odometer_readings (plate, km, read_on, source, service_id, note, photo_path)
  values (new.plate, new.odometer_km, new.service_date, 'oficina', new.id, new.odometer_note, new.odometer_photo_path);
  return new;
end $$;

create trigger service_writes_odometer after insert on services
  for each row execute function service_odometer();

-- ---------- helpers ----------
create or replace function my_shop_id() returns uuid language sql stable security definer set search_path = public as $$
  select id from shops where account_id = (select auth.uid())
$$;

create or replace function is_staff() returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = (select auth.uid()) and kind = 'staff')
$$;

create or replace function shop_has_access(p text) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from vehicle_links where plate = p and shop_id = my_shop_id() and status = 'ativo')
$$;

-- What a shop sees of a vehicle's history: no other shop's name or prices.
create or replace view shop_vehicle_history with (security_invoker = true) as
select s.id, s.plate, s.category, s.service_date, s.odometer_km, s.problem, s.work_done, s.status, s.invoice_status,
       case when s.shop_id = my_shop_id() then s.shop_id end as shop_id,
       case when s.shop_id = my_shop_id() then s.labor_value end as labor_value,
       case when s.shop_id = my_shop_id() then s.parts_value end as parts_value
from services s
where shop_has_access(s.plate);

-- Public ranking (bayesian average, prior 4.2 with weight 20, plus invoice and reply bonuses).
-- The ranking must count every rating, which RLS hides from any single user, so the view
-- lives in a private schema (not exposed by the Data API) and only aggregates are published
-- through the shop_ranking() function. The app calls supabase.rpc('shop_ranking').
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create or replace view private.shop_ranking as
with r as (
  select sv.shop_id,
         count(rt.*) as n,
         avg((rt.attendance + rt.service + rt.proactivity + rt.punctuality) / 4.0) as at_delivery,
         avg(rt.after_two_days) as after_two_days,
         avg(case when sv.invoice_status = 'verificada' then 1.0 else 0 end) as invoice_share,
         bool_or(rt.shop_reply is not null) as replies
  from services sv join ratings rt on rt.service_id = sv.id
  where sv.status = 'confirmado'
  group by sv.shop_id
)
select sh.id, sh.trade_name, sh.district, sh.city, sh.specialties, r.n, r.at_delivery, r.after_two_days, r.invoice_share,
       ((coalesce((r.at_delivery + coalesce(r.after_two_days, r.at_delivery)) / 2, 0) * r.n + 4.2 * 20) / (r.n + 20))
       + 0.15 * coalesce(r.invoice_share, 0) + case when r.replies then 0.05 else 0 end as score
from shops sh join r on r.shop_id = sh.id
where sh.status = 'aprovada';

create or replace function public.shop_ranking()
returns table (id uuid, trade_name text, district text, city text, specialties text[], n bigint,
               at_delivery numeric, after_two_days numeric, invoice_share numeric, score numeric)
language sql stable security definer set search_path = public, private as $$
  select * from private.shop_ranking order by score desc;
$$;
grant execute on function public.shop_ranking() to anon, authenticated;

-- ---------- row level security ----------
alter table profiles enable row level security;
alter table shops enable row level security;
alter table shop_media enable row level security;
alter table vehicles enable row level security;
alter table vehicle_links enable row level security;
alter table parts_catalog enable row level security;
alter table services enable row level security;
alter table service_parts enable row level security;
alter table ratings enable row level security;
alter table notifications enable row level security;
alter table odometer_readings enable row level security;
alter table detailing_services enable row level security;
alter table shop_detailing_offers enable row level security;
alter table service_detailing enable row level security;

create policy "own profile" on profiles for all using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy "approved shops are public" on shops for select using (status = 'aprovada' or account_id = (select auth.uid()) or is_staff());
create policy "shop edits itself" on shops for update using (account_id = (select auth.uid()));
create policy "shop registers itself" on shops for insert with check (account_id = (select auth.uid()));
create policy "staff manages shops" on shops for update using (is_staff());

create policy "media is public" on shop_media for select using (true);
create policy "shop manages its media" on shop_media for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

create policy "owner sees own vehicles" on vehicles for select using (owner_id = (select auth.uid()) or shop_has_access(plate) or is_staff());
create policy "owner adds vehicles" on vehicles for insert with check (owner_id = (select auth.uid()));
create policy "owner edits vehicles" on vehicles for update using (owner_id = (select auth.uid()));
-- owners may edit vehicle details but never the odometer
create or replace function lock_odometer() returns trigger language plpgsql as $$
begin
  if new.odometer_km is distinct from old.odometer_km and current_setting('role', true) <> 'postgres'
     and pg_trigger_depth() < 2 then
    raise exception 'A quilometragem so e atualizada por uma empresa ao lancar um servico';
  end if;
  return new;
end $$;
create trigger vehicle_odometer_locked before update on vehicles for each row execute function lock_odometer();

create policy "owner sees links to own cars" on vehicle_links for select
  using (plate in (select plate from vehicles where owner_id = (select auth.uid())) or shop_id = my_shop_id());
create policy "shop requests link" on vehicle_links for insert
  with check (shop_id = my_shop_id() and status in ('pendente','convite'));
create policy "owner decides link" on vehicle_links for update
  using (plate in (select plate from vehicles where owner_id = (select auth.uid())));

create policy "catalog is public" on parts_catalog for select using (true);
create policy "detailing catalog is public" on detailing_services for select using (true);
create policy "offers are public" on shop_detailing_offers for select using (true);
create policy "shop manages offers" on shop_detailing_offers for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());
create policy "detailing follows service" on service_detailing for select
  using (service_id in (select id from services) or service_id in (select id from shop_vehicle_history));
create policy "shop adds detailing" on service_detailing for insert
  with check (service_id in (select id from services where shop_id = my_shop_id() and status = 'aguardando'));

-- Owners read their services directly; shops read their own rows here and others through shop_vehicle_history.
create policy "owner reads services" on services for select
  using (plate in (select plate from vehicles where owner_id = (select auth.uid())) or shop_id = my_shop_id() or is_staff());
create policy "shop creates service on linked car" on services for insert
  with check (shop_id = my_shop_id() and shop_has_access(plate) and status = 'aguardando');
create policy "owner confirms or contests" on services for update
  using (plate in (select plate from vehicles where owner_id = (select auth.uid())));
create policy "shop uploads invoice" on services for update using (shop_id = my_shop_id());
create policy "staff decides invoice" on services for update using (is_staff());

create policy "parts follow service" on service_parts for select
  using (service_id in (select id from services) or service_id in (select id from shop_vehicle_history));
create policy "shop adds parts" on service_parts for insert
  with check (service_id in (select id from services where shop_id = my_shop_id() and status = 'aguardando'));

create policy "ratings are public" on ratings for select using (true);
create policy "owner rates" on ratings for insert
  with check (service_id in (select s.id from services s join vehicles v on v.plate = s.plate where v.owner_id = (select auth.uid())));
create policy "owner updates rating" on ratings for update
  using (service_id in (select s.id from services s join vehicles v on v.plate = s.plate where v.owner_id = (select auth.uid())));
create policy "shop replies" on ratings for update
  using (service_id in (select id from services where shop_id = my_shop_id()));

create policy "odometer follows vehicle" on odometer_readings for select
  using (plate in (select plate from vehicles where owner_id = (select auth.uid())) or shop_has_access(plate) or is_staff());
-- no insert policy: readings are only written by the service trigger

create policy "own notifications" on notifications for all using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- TODO before production: move status changes (confirm, invoice decision, link decision) into
-- security definer functions so each role can only change its own columns.

alter table services add constraint km_required_outside_detailing
  check (odometer_km is not null or category = 'estetica');

-- ============================================================
-- Chat, agenda e CRM
-- ============================================================
create schema if not exists extensions;
create extension if not exists btree_gist with schema extensions;

create type appointment_status as enum ('pedido', 'confirmado', 'concluido', 'cancelado', 'recusado');
create type crm_stage as enum ('lead', 'conversa', 'agendado', 'cliente');

create table mechanics (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  name text not null,
  color text not null default '#0b3fd1',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- One conversation per owner and shop, like a WhatsApp chat inside the app.
create table conversations (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  owner_id uuid not null references profiles on delete cascade,
  plate text references vehicles on delete set null,     -- car the chat started about, if any
  last_message_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  unique (shop_id, owner_id)
);

create table messages (
  id bigint generated always as identity primary key,
  conversation_id uuid not null references conversations on delete cascade,
  sender_id uuid not null references profiles on delete cascade,
  body text not null check (length(body) between 1 and 2000),
  created_at timestamptz not null default now(),
  read_at timestamptz
);
create index messages_conv_idx on messages (conversation_id, created_at);

-- CRM: private to the shop. The owner never sees tags, stage or notes.
create table crm_contacts (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  owner_id uuid references profiles on delete set null,   -- null = contact typed in by the shop (walk-in)
  name text not null,
  phone text,                                              -- only if the owner shared it or the shop typed it
  stage crm_stage not null default 'lead',
  tags text[] not null default '{}',
  notes text,
  source text not null default 'chat',                     -- 'chat', 'agendamento', 'servico', 'manual'
  created_at timestamptz not null default now(),
  unique (shop_id, owner_id)
);
create index crm_tags_idx on crm_contacts using gin (tags);

create table appointments (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  owner_id uuid references profiles on delete set null,
  contact_id uuid references crm_contacts on delete set null,
  plate text references vehicles on delete set null,
  mechanic_id uuid references mechanics on delete set null,
  service text not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status appointment_status not null default 'pedido',
  note text,
  created_by uuid not null default auth.uid() references profiles,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at),
  check (owner_id is not null or contact_id is not null),
  -- a mechanic cannot hold two active bookings at the same time
  exclude using gist (mechanic_id with =, tstzrange(starts_at, ends_at) with &&)
    where (mechanic_id is not null and status in ('pedido', 'confirmado'))
);
create index appointments_shop_day_idx on appointments (shop_id, starts_at);

-- A new conversation or booking makes the owner a lead in the shop's CRM.
create or replace function crm_touch(p_shop uuid, p_owner uuid, p_source text, p_stage crm_stage)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_owner is null then return; end if;
  insert into crm_contacts (shop_id, owner_id, name, source, stage)
  select p_shop, p_owner, coalesce(full_name, 'Cliente'), p_source, p_stage from profiles where id = p_owner
  on conflict (shop_id, owner_id) do update
    set stage = greatest(crm_contacts.stage, excluded.stage);
end $$;

create or replace function conversation_to_crm() returns trigger language plpgsql security definer set search_path = public as $$
begin perform crm_touch(new.shop_id, new.owner_id, 'chat', 'conversa'); return new; end $$;
create trigger conversation_crm after insert on conversations for each row execute function conversation_to_crm();

create or replace function appointment_to_crm() returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform crm_touch(new.shop_id, new.owner_id, 'agendamento',
    case when new.status = 'concluido' then 'cliente'::crm_stage else 'agendado'::crm_stage end);
  return new;
end $$;
create trigger appointment_crm after insert or update of status on appointments for each row execute function appointment_to_crm();

create or replace function message_bump() returns trigger language plpgsql security definer set search_path = public as $$
begin update conversations set last_message_at = new.created_at where id = new.conversation_id; return new; end $$;
create trigger message_bump after insert on messages for each row execute function message_bump();

-- Owners may only ask for a slot; the shop confirms, moves, concludes or refuses.
create or replace function owner_appointment_guard() returns trigger language plpgsql as $$
begin
  if new.shop_id = my_shop_id() or is_staff() then return new; end if;
  if tg_op = 'INSERT' then
    if new.status <> 'pedido' or new.mechanic_id is not null then
      raise exception 'Owner bookings start as pedido without a mechanic';
    end if;
  elsif new.status <> 'cancelado' or new.starts_at <> old.starts_at or new.mechanic_id is distinct from old.mechanic_id then
    raise exception 'Owners can only cancel their bookings';
  end if;
  return new;
end $$;
create trigger appointment_owner_guard before insert or update on appointments for each row execute function owner_appointment_guard();

create or replace function in_conversation(c uuid) returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from conversations where id = c and (owner_id = (select auth.uid()) or shop_id = my_shop_id()))
$$;

alter table mechanics enable row level security;
alter table conversations enable row level security;
alter table messages enable row level security;
alter table crm_contacts enable row level security;
alter table appointments enable row level security;

create policy "mechanic names are public" on mechanics for select using (true);
create policy "shop manages mechanics" on mechanics for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

create policy "participants see conversation" on conversations for select using (owner_id = (select auth.uid()) or shop_id = my_shop_id());
create policy "owner opens conversation" on conversations for insert with check (owner_id = (select auth.uid()));

create policy "participants read messages" on messages for select using (in_conversation(conversation_id));
create policy "participants send messages" on messages for insert with check (sender_id = (select auth.uid()) and in_conversation(conversation_id));
create policy "participants mark read" on messages for update using (in_conversation(conversation_id) and sender_id <> (select auth.uid()));

create policy "crm is private to the shop" on crm_contacts for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

create policy "owner sees own bookings" on appointments for select using (owner_id = (select auth.uid()));
create policy "owner requests booking" on appointments for insert with check (owner_id = (select auth.uid()));
create policy "owner cancels booking" on appointments for update using (owner_id = (select auth.uid()));
create policy "shop manages agenda" on appointments for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

-- Busy slots without names, so the owner's booking screen can grey out taken hours.
create or replace function shop_busy_slots(p_shop uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz, mechanic_id uuid)
language sql stable security definer set search_path = public as $$
  select starts_at, ends_at, mechanic_id from appointments
  where shop_id = p_shop and status in ('pedido', 'confirmado') and starts_at < p_to and ends_at > p_from
$$;

-- ============================================================
-- Orçamentos, ordem de serviço, lembretes, planos e motos
-- ============================================================

-- Plans: gratis, pro (orçamento, OS, retornos, CRM, resultados, sinal) and plus (+ vários mecânicos e login do mecânico).
alter table shops add column plan text not null default 'gratis' check (plan in ('gratis', 'pro', 'plus'));
alter table shops add column founder boolean not null default false;          -- "Parceiro fundador"
alter table shops add column confirm_day_before boolean not null default true;
alter table shops add column auto_return_reminders boolean not null default true;
alter table shops add column deposit_enabled boolean not null default false;
alter table shops add column deposit_value numeric(10,2) not null default 0 check (deposit_value >= 0);
alter table shops add column pix_key text;

create or replace function shop_plan(p_shop uuid) returns text language sql stable security definer set search_path = public as $$
  select plan from shops where id = p_shop
$$;

-- WhatsApp notifications
alter table profiles add column whatsapp text;
alter table profiles add column whatsapp_opt_in boolean not null default false;

-- Motorcycles and vehicle use (changes reminder intervals)
alter table vehicles add column kind text not null default 'carro' check (kind in ('carro', 'moto'));
alter table vehicles add column usage text not null default 'particular' check (usage in ('particular', 'app', 'frota'));

-- Services declared by the owner (before using the app): no shop, no km, no seal
alter table services alter column shop_id drop not null;
alter table services add column declared boolean not null default false;
alter table services add column declared_shop_name text;
alter table services add column declared_receipt_path text;
alter table services drop constraint services_status_check;
alter table services add constraint services_status_check check (status in ('aguardando', 'confirmado', 'contestado', 'declarado'));
alter table services drop constraint km_required_outside_detailing;
alter table services add constraint km_required_outside_detailing check (odometer_km is not null or category = 'estetica' or declared);
alter table services add constraint declared_shape check (
  (declared and shop_id is null and odometer_km is null and status = 'declarado' and declared_shop_name is not null)
  or (not declared and shop_id is not null and status <> 'declarado'));

create policy "owner declares past service" on services for insert
  with check (declared and plate in (select plate from vehicles where owner_id = (select auth.uid())));

create or replace view shop_vehicle_history with (security_invoker = true) as
select s.id, s.plate, s.category, s.service_date, s.odometer_km, s.problem, s.work_done, s.status, s.invoice_status,
       case when s.shop_id = my_shop_id() then s.shop_id end as shop_id,
       case when s.shop_id = my_shop_id() then s.labor_value end as labor_value,
       case when s.shop_id = my_shop_id() then s.parts_value end as parts_value,
       s.declared
from services s
where shop_has_access(s.plate);

-- Selling the car: the history follows the plate; personal data stays with the seller
create table vehicle_transfers (
  id uuid primary key default gen_random_uuid(),
  plate text not null references vehicles on delete cascade,
  from_owner uuid not null references profiles,
  to_contact text not null,                 -- buyer's WhatsApp or e-mail
  to_owner uuid references profiles,        -- set when the buyer accepts
  status text not null default 'pendente' check (status in ('pendente', 'aceita', 'cancelada')),
  created_at timestamptz not null default now()
);
create unique index one_open_transfer on vehicle_transfers (plate) where status = 'pendente';

-- Public sale report link (no personal data)
create table share_links (
  token text primary key,
  plate text not null references vehicles on delete cascade,
  owner_id uuid not null references profiles on delete cascade,
  show_values boolean not null default false,
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);

-- Owner consent for reminders and offers, per shop (LGPD)
create table shop_consents (
  owner_id uuid not null references profiles on delete cascade,
  shop_id uuid not null references shops on delete cascade,
  reminders boolean not null default false,
  offers boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (owner_id, shop_id)
);

-- Quotes: requests to up to 3 shops, item-by-item approval
create table quote_requests (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references profiles on delete cascade,
  plate text not null references vehicles on delete cascade,
  category text not null,
  description text not null,
  created_at timestamptz not null default now()
);
create table quote_request_shops (
  request_id uuid not null references quote_requests on delete cascade,
  shop_id uuid not null references shops on delete cascade,
  primary key (request_id, shop_id)
);
create or replace function quote_request_max_three() returns trigger language plpgsql as $$
begin
  if (select count(*) from quote_request_shops where request_id = new.request_id) >= 3 then
    raise exception 'A quote request goes to at most 3 shops';
  end if;
  return new;
end $$;
create trigger quote_request_limit before insert on quote_request_shops for each row execute function quote_request_max_three();

create table quotes (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  owner_id uuid references profiles on delete set null,
  contact_id uuid references crm_contacts on delete set null,
  plate text references vehicles on delete set null,
  request_id uuid references quote_requests on delete set null,
  appointment_id uuid references appointments on delete set null,
  title text not null,
  note text,
  lead_time text,
  valid_until date not null,
  status text not null default 'enviado' check (status in ('enviado', 'respondido', 'expirado')),
  created_at timestamptz not null default now(),
  answered_at timestamptz
);
create table quote_items (
  id uuid primary key default gen_random_uuid(),
  quote_id uuid not null references quotes on delete cascade,
  description text not null,
  kind text not null check (kind in ('peca', 'mao', 'svc')),
  value numeric(10,2) not null check (value >= 0),
  need text not null default 'nec' check (need in ('nec', 'rec')),   -- necessário / recomendado
  part_id uuid references parts_catalog,
  photo_path text,                          -- photo of the worn part
  approved boolean                          -- null until the owner answers
);

-- Work order (OS) on the appointment: check-in and status the owner follows
create type os_status as enum ('recebido', 'diagnostico', 'orcamento', 'peca', 'execucao', 'pronto', 'entregue');
alter table appointments add column os_status os_status;
alter table appointments add column presence_confirmed_at timestamptz;
alter table appointments add column deposit_status text check (deposit_status in ('pendente', 'pago', 'devolvido'));
alter table appointments add column deposit_value numeric(10,2);
alter table appointments add column channel text not null default 'app' check (channel in ('app', 'balcao', 'telefone'));
alter table appointments add column service_value numeric(10,2);   -- for the shop's results panel

create table appointment_events (
  id bigint generated always as identity primary key,
  appointment_id uuid not null references appointments on delete cascade,
  os_status os_status not null,
  by_user uuid references profiles,
  at timestamptz not null default now()
);
create table checkins (
  appointment_id uuid primary key references appointments on delete cascade,
  damages text[] not null default '{}',
  fuel text,
  objects text,
  notes text,
  photo_paths text[] not null check (cardinality(photo_paths) >= 4),
  owner_confirmed_at timestamptz,
  created_at timestamptz not null default now()
);

-- Mechanic login (Plus): sees own agenda, updates status, never sees values
alter table mechanics add column account_id uuid unique references profiles on delete set null;
create or replace function my_mechanic_ids() returns setof uuid language sql stable security definer set search_path = public as $$
  select id from mechanics where account_id = (select auth.uid())
$$;

-- Retention: reminders sent and promotions (only to consenting owners)
create table return_reminders (
  id bigint generated always as identity primary key,
  shop_id uuid not null references shops on delete cascade,
  plate text not null references vehicles on delete cascade,
  kind text not null default 'oleo',
  sent_at timestamptz not null default now()
);
create table promotions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  tag text,
  body text not null check (length(body) between 1 and 500),
  recipients int not null default 0,
  created_at timestamptz not null default now()
);
create or replace function promotion_weekly_limit() returns trigger language plpgsql as $$
begin
  if exists (select 1 from promotions where shop_id = new.shop_id and created_at > now() - interval '7 days') then
    raise exception 'One promotion per week';
  end if;
  return new;
end $$;
create trigger promotion_limit before insert on promotions for each row execute function promotion_weekly_limit();

alter table vehicle_transfers enable row level security;
alter table share_links enable row level security;
alter table shop_consents enable row level security;
alter table quote_requests enable row level security;
alter table quote_request_shops enable row level security;
alter table quotes enable row level security;
alter table quote_items enable row level security;
alter table appointment_events enable row level security;
alter table checkins enable row level security;
alter table return_reminders enable row level security;
alter table promotions enable row level security;

create policy "seller manages transfer" on vehicle_transfers for all using (from_owner = (select auth.uid())) with check (from_owner = (select auth.uid()));
create policy "owner manages share links" on share_links for all using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "owner manages consent" on shop_consents for all using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "shop reads consent" on shop_consents for select using (shop_id = my_shop_id());

create policy "owner manages requests" on quote_requests for all using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "shop sees requests sent to it" on quote_requests for select
  using (id in (select request_id from quote_request_shops where shop_id = my_shop_id()));
create policy "owner picks shops" on quote_request_shops for insert
  with check (request_id in (select id from quote_requests where owner_id = (select auth.uid())));
create policy "request shops visible" on quote_request_shops for select
  using (shop_id = my_shop_id() or request_id in (select id from quote_requests where owner_id = (select auth.uid())));

-- quotes are a Pro feature
create policy "shop sends quotes" on quotes for insert with check (shop_id = my_shop_id() and shop_plan(shop_id) in ('pro', 'plus'));
create policy "shop reads own quotes" on quotes for select using (shop_id = my_shop_id());
create policy "owner reads own quotes" on quotes for select using (owner_id = (select auth.uid()));
create policy "owner answers quote" on quotes for update using (owner_id = (select auth.uid()));
create policy "items follow quote" on quote_items for select using (quote_id in (select id from quotes));
create policy "shop writes items" on quote_items for insert
  with check (quote_id in (select id from quotes where shop_id = my_shop_id() and status = 'enviado'));
create policy "owner approves items" on quote_items for update
  using (quote_id in (select id from quotes where owner_id = (select auth.uid()) and status = 'enviado'));

create or replace function quote_item_owner_guard() returns trigger language plpgsql as $$
begin
  if exists (select 1 from quotes where id = new.quote_id and owner_id = (select auth.uid()))
     and (new.value <> old.value or new.description <> old.description or new.kind <> old.kind or new.need <> old.need) then
    raise exception 'Owners only approve or refuse items';
  end if;
  return new;
end $$;
create trigger quote_item_guard before update on quote_items for each row execute function quote_item_owner_guard();

create policy "events follow appointment" on appointment_events for select using (appointment_id in (select id from appointments));
create policy "shop or mechanic logs status" on appointment_events for insert
  with check (appointment_id in (select id from appointments where shop_id = my_shop_id() or mechanic_id in (select my_mechanic_ids())));
create policy "checkin follows appointment" on checkins for select using (appointment_id in (select id from appointments));
create policy "shop or mechanic checks in" on checkins for insert
  with check (appointment_id in (select id from appointments where shop_id = my_shop_id() or mechanic_id in (select my_mechanic_ids())));
create policy "owner confirms checkin" on checkins for update
  using (appointment_id in (select id from appointments where owner_id = (select auth.uid())));

create policy "mechanic sees own agenda" on appointments for select using (mechanic_id in (select my_mechanic_ids()));
create policy "mechanic updates status" on appointments for update using (mechanic_id in (select my_mechanic_ids()));
-- mechanics change only the work-order status; owners only cancel or confirm presence
create or replace function appointment_role_guard() returns trigger language plpgsql as $$
begin
  if new.shop_id = my_shop_id() or is_staff() then return new; end if;
  if old.mechanic_id in (select my_mechanic_ids()) then
    if (new.status, new.starts_at, new.ends_at, new.mechanic_id, new.deposit_status, new.service_value)
       is distinct from (old.status, old.starts_at, old.ends_at, old.mechanic_id, old.deposit_status, old.service_value) then
      raise exception 'Mechanics only update the work-order status';
    end if;
  end if;
  return new;
end $$;
create trigger appointment_role_guard before update on appointments for each row execute function appointment_role_guard();
-- the owner may also confirm presence and pay the deposit: allow those columns in the owner guard
create or replace function owner_appointment_guard() returns trigger language plpgsql as $$
begin
  if new.shop_id = my_shop_id() or is_staff() or old.mechanic_id in (select my_mechanic_ids()) then return new; end if;
  if tg_op = 'INSERT' then
    if new.status <> 'pedido' or new.mechanic_id is not null or new.os_status is not null then
      raise exception 'Owner bookings start as pedido without a mechanic';
    end if;
  elsif new.starts_at <> old.starts_at or new.mechanic_id is distinct from old.mechanic_id
     or new.os_status is distinct from old.os_status or new.service_value is distinct from old.service_value
     or (new.status <> old.status and new.status <> 'cancelado') then
    raise exception 'Owners can only cancel, confirm presence or pay the deposit';
  end if;
  return new;
end $$;

create policy "shop logs reminders" on return_reminders for all using (shop_id = my_shop_id() and shop_plan(shop_id) in ('pro', 'plus'))
  with check (shop_id = my_shop_id() and shop_plan(shop_id) in ('pro', 'plus'));
create policy "shop sends promotions" on promotions for all using (shop_id = my_shop_id() and shop_plan(shop_id) in ('pro', 'plus'))
  with check (shop_id = my_shop_id() and shop_plan(shop_id) in ('pro', 'plus'));

-- More than one mechanic is a Plus feature
create or replace function mechanics_plan_limit() returns trigger language plpgsql as $$
begin
  if shop_plan(new.shop_id) <> 'plus' and (select count(*) from mechanics where shop_id = new.shop_id and active) >= 1 then
    raise exception 'Several mechanics need the Plus plan';
  end if;
  return new;
end $$;
create trigger mechanics_limit before insert on mechanics for each row execute function mechanics_plan_limit();

-- What the mechanic's app reads: the agenda without any value
create or replace view mechanic_agenda with (security_invoker = true) as
select a.id, a.shop_id, a.plate, a.mechanic_id, a.service, a.starts_at, a.ends_at, a.status, a.os_status, a.note
from appointments a
where a.mechanic_id in (select my_mechanic_ids());

-- ---------- hardening (Supabase Security Advisor) ----------
-- 1) Fixed search_path on every function
alter function public.lock_odometer() set search_path = public;
alter function public.owner_appointment_guard() set search_path = public;
alter function public.quote_request_max_three() set search_path = public;
alter function public.promotion_weekly_limit() set search_path = public;
alter function public.quote_item_owner_guard() set search_path = public;
alter function public.appointment_role_guard() set search_path = public;
alter function public.mechanics_plan_limit() set search_path = public;

-- 2) Extensions out of the public schema
create schema if not exists extensions;
-- (btree_gist is already created in the extensions schema above)

-- 3) Trigger functions are never called directly (triggers still fire without EXECUTE)
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prorettype = 'trigger'::regtype
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;

-- 4) Internal helper used only inside triggers
revoke execute on function public.crm_touch(uuid, uuid, text, crm_stage) from public, anon, authenticated;

-- 5) Booking slots only for signed-in users
revoke execute on function public.shop_busy_slots(uuid, timestamptz, timestamptz) from public, anon;
grant execute on function public.shop_busy_slots(uuid, timestamptz, timestamptz) to authenticated;

-- Kept on purpose (Advisor will still list them): my_shop_id, is_staff, shop_has_access,
-- in_conversation, shop_plan and my_mechanic_ids are used inside RLS policies that anonymous
-- visitors also evaluate (e.g. the public list of shops); they return nothing useful without a
-- login. shop_ranking() is the public ranking.

-- rls_auto_enable() is created by Supabase when "Enable RLS on new tables automatically" is on.
-- It runs from an event trigger, so nobody needs to call it through the API.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;

-- ============================================================
-- Signup and account guards (also in supabase/migrations/002_signup_and_guards.sql)
-- ============================================================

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

-- ============================================================
-- Vehicle ownership history and transfers (also in supabase/migrations/003_vehicle_ownership.sql)
-- ============================================================

create type transfer_reason as enum ('venda', 'doacao', 'troca', 'heranca', 'outro');

-- ---------- transfers ----------
alter table vehicle_transfers
  add column reason transfer_reason not null default 'venda',
  add column reason_note text,
  add column transfer_date date not null default current_date,
  add column decided_at timestamptz;
alter table vehicle_transfers drop constraint if exists vehicle_transfers_status_check;
alter table vehicle_transfers add constraint vehicle_transfers_status_check
  check (status in ('pendente', 'aceita', 'recusada', 'cancelada'));

-- ---------- ownership periods ----------
create table vehicle_ownerships (
  id uuid primary key default gen_random_uuid(),
  plate text not null references vehicles on delete cascade,
  owner_number int not null,                            -- 1st, 2nd, 3rd owner since the car joined the app
  owner_id uuid references profiles on delete set null,
  owner_name text,                                      -- full name kept as it was at the time
  started_at date not null default current_date,
  ended_at date,
  end_reason transfer_reason,
  transfer_id uuid references vehicle_transfers on delete set null,
  created_at timestamptz not null default now(),
  unique (plate, owner_number)
);
create unique index one_current_owner on vehicle_ownerships (plate) where ended_at is null;
create index vehicle_ownerships_owner on vehicle_ownerships (owner_id);
alter table vehicle_ownerships enable row level security;
create policy "staff reads ownerships" on vehicle_ownerships for select to authenticated using ((select is_staff()));
-- no insert/update policies: rows are written only by the functions below

-- Owners declared before the car joined the app (shown as "informado pelo dono")
alter table vehicles add column previous_owners_declared smallint check (previous_owners_declared between 0 and 30);

-- Open the first ownership when a car gets an owner (new car, or an invited car being claimed),
-- and close it if the owner's account is deleted.
create or replace function public.vehicle_ownership_sync() returns trigger
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if tg_op = 'UPDATE' and old.owner_id is not null and new.owner_id is null then
    update vehicle_ownerships set ended_at = current_date, end_reason = 'outro'
      where plate = new.plate and ended_at is null;
  end if;
  if (tg_op = 'INSERT' and new.owner_id is not null)
     or (tg_op = 'UPDATE' and old.owner_id is null and new.owner_id is not null) then
    select coalesce(max(owner_number), 0) + 1 into n from vehicle_ownerships where plate = new.plate;
    insert into vehicle_ownerships (plate, owner_number, owner_id, owner_name)
      select new.plate, n, new.owner_id, p.full_name from profiles p where p.id = new.owner_id;
  end if;
  return new;
end $$;
revoke execute on function public.vehicle_ownership_sync() from public, anon, authenticated;
create trigger vehicle_ownership_sync after insert or update of owner_id on vehicles
  for each row execute function public.vehicle_ownership_sync();

-- Only the transfer functions may move a car between two owners.
create or replace function public.vehicle_owner_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if old.owner_id is not null and new.owner_id is not null and new.owner_id <> old.owner_id
     and current_user in ('authenticated', 'anon') then
    raise exception 'Para mudar o dono do carro, use a transferência.';
  end if;
  return new;
end $$;
revoke execute on function public.vehicle_owner_guard() from public, anon, authenticated;
create trigger vehicle_owner_guard before update of owner_id on vehicles
  for each row execute function public.vehicle_owner_guard();

-- Cars that already had an owner before this migration get their first ownership period.
insert into vehicle_ownerships (plate, owner_number, owner_id, owner_name, started_at)
select v.plate, 1, v.owner_id, p.full_name, v.created_at::date
from vehicles v join profiles p on p.id = v.owner_id
where not exists (select 1 from vehicle_ownerships o where o.plate = v.plate);

-- ---------- helpers ----------
create or replace function public.normalize_contact(c text) returns text
language sql immutable set search_path = public as $$
  select case
    when c ~ '@' then lower(trim(c))
    else (select case when length(d) in (12, 13) and d like '55%' then substr(d, 3) else d end
          from (select regexp_replace(c, '\D', '', 'g') as d) x)
  end
$$;

-- Is the signed-in user the person a transfer was sent to?
create or replace function public.is_transfer_recipient(p_contact text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from auth.users u left join profiles p on p.id = u.id
    where u.id = (select auth.uid())
      and normalize_contact(p_contact) in (
        lower(u.email), normalize_contact(coalesce(p.phone, '')), normalize_contact(coalesce(p.whatsapp, ''))
      )
      and normalize_contact(p_contact) <> ''
  )
$$;
grant execute on function public.is_transfer_recipient(text) to authenticated;
revoke execute on function public.is_transfer_recipient(text) from public, anon;

-- "Ana Maria Souza" -> "Ana S."
create or replace function public.short_name(n text) returns text
language sql immutable set search_path = public as $$
  select case
    when n is null or trim(n) = '' then null
    when array_length(regexp_split_to_array(trim(n), '\s+'), 1) = 1 then trim(n)
    else split_part(trim(n), ' ', 1) || ' ' ||
         upper(left((regexp_split_to_array(trim(n), '\s+'))[array_length(regexp_split_to_array(trim(n), '\s+'), 1)], 1)) || '.'
  end
$$;

-- ---------- transfer policies ----------
drop policy if exists "seller manages transfer" on vehicle_transfers;
create policy "seller and buyer see transfer" on vehicle_transfers for select to authenticated
  using (from_owner = (select auth.uid()) or to_owner = (select auth.uid()) or (status = 'pendente' and is_transfer_recipient(to_contact)) or (select is_staff()));
-- inserts, accepts, refusals and cancellations go through the functions below

-- ---------- transfer functions ----------
create or replace function public.request_transfer(p_plate text, p_contact text, p_reason transfer_reason, p_date date, p_note text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_start date;
begin
  if not exists (select 1 from vehicles where plate = p_plate and owner_id = (select auth.uid())) then
    raise exception 'Só o dono atual pode transferir este carro.';
  end if;
  if normalize_contact(coalesce(p_contact, '')) = '' or (p_contact !~ '@' and length(normalize_contact(p_contact)) < 10) then
    raise exception 'Informe o WhatsApp com DDD ou o email do novo dono.';
  end if;
  if is_transfer_recipient(p_contact) then
    raise exception 'O contato informado é o seu. Informe o contato do novo dono.';
  end if;
  if p_date is null or p_date > current_date then
    raise exception 'A data da transferência não pode ser no futuro.';
  end if;
  select started_at into v_start from vehicle_ownerships where plate = p_plate and ended_at is null;
  if v_start is not null and p_date < v_start then
    raise exception 'A data da transferência não pode ser anterior ao início da sua posse (%).', to_char(v_start, 'DD/MM/YYYY');
  end if;
  if p_reason = 'outro' and coalesce(trim(p_note), '') = '' then
    raise exception 'Explique o motivo da transferência.';
  end if;
  if exists (select 1 from vehicle_transfers where plate = p_plate and status = 'pendente') then
    raise exception 'Já existe uma transferência aguardando resposta para este carro.';
  end if;
  insert into vehicle_transfers (plate, from_owner, to_contact, reason, reason_note, transfer_date)
    values (p_plate, (select auth.uid()), trim(p_contact), p_reason, nullif(trim(p_note), ''), p_date)
    returning id into v_id;
  return v_id;
end $$;

create or replace function public.accept_transfer(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare t vehicle_transfers; me uuid := (select auth.uid()); n int; v_name text;
begin
  select * into t from vehicle_transfers where id = p_id for update;
  if t.id is null or t.status <> 'pendente' or not is_transfer_recipient(t.to_contact) then
    raise exception 'Transferência não encontrada ou já respondida.';
  end if;
  if t.from_owner = me then
    raise exception 'Você não pode aceitar a própria transferência.';
  end if;
  if (select kind from profiles where id = me) <> 'owner' then
    raise exception 'Entre com uma conta de proprietário para receber o carro.';
  end if;
  if not exists (select 1 from vehicles where plate = t.plate and owner_id = t.from_owner) then
    update vehicle_transfers set status = 'cancelada', decided_at = now() where id = p_id;
    raise exception 'Este carro não pertence mais a quem fez a transferência.';
  end if;

  select full_name into v_name from profiles where id = me;
  update vehicle_ownerships set ended_at = t.transfer_date, end_reason = t.reason, transfer_id = t.id
    where plate = t.plate and ended_at is null;
  select coalesce(max(owner_number), 0) + 1 into n from vehicle_ownerships where plate = t.plate;
  insert into vehicle_ownerships (plate, owner_number, owner_id, owner_name, started_at, transfer_id)
    values (t.plate, n, me, v_name, t.transfer_date, t.id);

  update vehicles set owner_id = me where plate = t.plate;   -- allowed: this function runs as the table owner

  -- the new owner decides again which shops may see the car
  update vehicle_links set status = 'pendente', decided_at = null where plate = t.plate and status = 'ativo';
  -- the seller's public report links stop working
  update share_links set revoked_at = now() where plate = t.plate and revoked_at is null;
  update vehicle_transfers set status = 'aceita', to_owner = me, decided_at = now() where id = p_id;
  insert into notifications (user_id, kind, ref_id) values (t.from_owner, 'transferencia_aceita', t.id::text);
end $$;

create or replace function public.decline_transfer(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare t vehicle_transfers;
begin
  select * into t from vehicle_transfers where id = p_id for update;
  if t.id is null or t.status <> 'pendente' or not is_transfer_recipient(t.to_contact) then
    raise exception 'Transferência não encontrada ou já respondida.';
  end if;
  update vehicle_transfers set status = 'recusada', decided_at = now() where id = p_id;
  insert into notifications (user_id, kind, ref_id) values (t.from_owner, 'transferencia_recusada', t.id::text);
end $$;

create or replace function public.cancel_transfer(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update vehicle_transfers set status = 'cancelada', decided_at = now()
    where id = p_id and status = 'pendente' and from_owner = (select auth.uid());
  if not found then raise exception 'Transferência não encontrada ou já respondida.'; end if;
end $$;

-- Ownership history for the current owner: previous owners as "Ana S."
create or replace function public.vehicle_owners(p_plate text)
returns table (owner_number int, display_name text, started_at date, ended_at date, end_reason transfer_reason, is_you boolean)
language sql stable security definer set search_path = public as $$
  select o.owner_number,
         case when (select is_staff()) then o.owner_name else short_name(o.owner_name) end,
         o.started_at, o.ended_at, o.end_reason, o.owner_id = (select auth.uid())
  from vehicle_ownerships o
  where o.plate = p_plate
    and (exists (select 1 from vehicles v where v.plate = p_plate and v.owner_id = (select auth.uid())) or (select is_staff()))
  order by o.owner_number
$$;

-- Public sale report: number of owners, dates and reason category only (no names, no notes)
create or replace function public.vehicle_owners_public(p_token text)
returns table (owner_number int, started_at date, ended_at date, end_reason transfer_reason, previous_owners_declared smallint)
language sql stable security definer set search_path = public as $$
  select o.owner_number, o.started_at, o.ended_at, o.end_reason, v.previous_owners_declared
  from share_links s
  join vehicles v on v.plate = s.plate
  join vehicle_ownerships o on o.plate = s.plate
  where s.token = p_token and s.revoked_at is null
  order by o.owner_number
$$;

revoke execute on function public.request_transfer(text, text, transfer_reason, date, text) from public, anon;
revoke execute on function public.accept_transfer(uuid) from public, anon;
revoke execute on function public.decline_transfer(uuid) from public, anon;
revoke execute on function public.cancel_transfer(uuid) from public, anon;
revoke execute on function public.vehicle_owners(text) from public, anon;
grant execute on function public.request_transfer(text, text, transfer_reason, date, text) to authenticated;
grant execute on function public.accept_transfer(uuid) to authenticated;
grant execute on function public.decline_transfer(uuid) to authenticated;
grant execute on function public.cancel_transfer(uuid) to authenticated;
grant execute on function public.vehicle_owners(text) to authenticated;
grant execute on function public.vehicle_owners_public(text) to anon, authenticated;

-- What the person receiving a car sees before accepting: the car and who is sending it ("Ana S.")
create or replace function public.my_incoming_transfers()
returns table (id uuid, plate text, brand text, model text, model_year int, color text, reason transfer_reason, transfer_date date, from_name text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select t.id, t.plate, v.brand, v.model, v.model_year, v.color, t.reason, t.transfer_date, short_name(p.full_name), t.created_at
  from vehicle_transfers t
  join vehicles v on v.plate = t.plate
  left join profiles p on p.id = t.from_owner
  where t.status = 'pendente' and t.from_owner <> (select auth.uid()) and is_transfer_recipient(t.to_contact)
  order by t.created_at
$$;
revoke execute on function public.my_incoming_transfers() from public, anon;
grant execute on function public.my_incoming_transfers() to authenticated;

-- ============================================================
-- Vehicle coverage: insurance and protection associations (also in supabase/migrations/004_vehicle_coverage.sql)
-- ============================================================
create type coverage_kind as enum ('seguro', 'protecao_veicular');

-- Names offered in the form. Owners may also type a name that is not in the list.
create table coverage_providers (
  id uuid primary key default gen_random_uuid(),
  kind coverage_kind not null,
  name text not null,
  cnpj text,
  susep_status text check (susep_status in ('registrada', 'em_regularizacao', 'nao_registrada')),
  active boolean not null default true,
  unique (kind, name)
);
alter table coverage_providers enable row level security;
create policy "providers are public" on coverage_providers for select using (true);

insert into coverage_providers (kind, name) values
  ('seguro', 'Allianz'), ('seguro', 'Azul Seguros'), ('seguro', 'Bradesco Seguros'), ('seguro', 'HDI Seguros'),
  ('seguro', 'Itaú Seguros'), ('seguro', 'Mapfre'), ('seguro', 'Mitsui Sumitomo'), ('seguro', 'Pier'),
  ('seguro', 'Porto Seguro'), ('seguro', 'Sompo'), ('seguro', 'Suhai'), ('seguro', 'Tokio Marine'),
  ('seguro', 'Yelum (antiga Liberty)'), ('seguro', 'Youse'), ('seguro', 'Zurich');

create table vehicle_coverages (
  id uuid primary key default gen_random_uuid(),
  plate text not null references vehicles on delete cascade,
  owner_id uuid references profiles on delete set null,     -- who registered it
  kind coverage_kind not null,
  provider_id uuid references coverage_providers,
  provider_name text not null,
  policy_number text,                                         -- apólice or membership number
  starts_on date not null,
  ends_on date,                                               -- required for insurance
  document_path text,                                         -- private Storage path
  status text not null default 'informada'
    check (status in ('informada', 'em_analise', 'verificada', 'recusada', 'cancelada')),
  review_note text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check (ends_on is null or ends_on >= starts_on),
  check (kind = 'protecao_veicular' or ends_on is not null)
);
create index vehicle_coverages_plate on vehicle_coverages (plate);
create index vehicle_coverages_owner on vehicle_coverages (owner_id);

-- Monthly payment proofs for associations (coverage depends on the fee being paid)
create table coverage_payments (
  id uuid primary key default gen_random_uuid(),
  coverage_id uuid not null references vehicle_coverages on delete cascade,
  ref_month date not null check (extract(day from ref_month) = 1),
  document_path text not null,
  status text not null default 'em_analise' check (status in ('em_analise', 'verificada', 'recusada')),
  review_note text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique (coverage_id, ref_month)
);

alter table vehicle_coverages enable row level security;
alter table coverage_payments enable row level security;

-- The current owner manages the coverage they registered for a car they own.
create policy "owner reads own coverage" on vehicle_coverages for select to authenticated
  using ((owner_id = (select auth.uid()) and plate in (select plate from vehicles where owner_id = (select auth.uid()))) or (select is_staff()));
create policy "owner adds coverage" on vehicle_coverages for insert to authenticated
  with check (owner_id = (select auth.uid())
              and plate in (select plate from vehicles where owner_id = (select auth.uid())));
create policy "owner edits coverage" on vehicle_coverages for update to authenticated
  using ((owner_id = (select auth.uid()) and plate in (select plate from vehicles where owner_id = (select auth.uid()))) or (select is_staff()));

create policy "owner reads own payments" on coverage_payments for select to authenticated
  using (coverage_id in (select id from vehicle_coverages where owner_id = (select auth.uid())) or (select is_staff()));
create policy "owner sends payment proof" on coverage_payments for insert to authenticated
  with check (coverage_id in (select c.id from vehicle_coverages c join vehicles v on v.plate = c.plate
                               where c.owner_id = (select auth.uid()) and v.owner_id = (select auth.uid())
                                 and c.kind = 'protecao_veicular'));
create policy "staff reviews payments" on coverage_payments for update to authenticated using ((select is_staff()));

-- Only staff decides "verificada" / "recusada". The owner may cancel, and editing the dates,
-- name or document sends it back to review.
create or replace function public.coverage_status_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') or is_staff() then
    if new.status is distinct from old.status and new.status in ('verificada', 'recusada') then new.reviewed_at := now(); end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.status := case when new.document_path is not null then 'em_analise' else 'informada' end;
    new.review_note := null; new.reviewed_at := null;
    return new;
  end if;
  if new.owner_id is distinct from old.owner_id or new.plate is distinct from old.plate then
    raise exception 'A cobertura não pode mudar de carro ou de dono.';
  end if;
  if new.status = 'cancelada' and old.status <> 'cancelada' then
    return new;
  end if;
  if new.status is distinct from old.status then
    raise exception 'Só a equipe O Meu Mecânico verifica a cobertura.';
  end if;
  if (new.provider_name, new.policy_number, new.starts_on, new.ends_on, new.document_path, new.kind)
     is distinct from (old.provider_name, old.policy_number, old.starts_on, old.ends_on, old.document_path, old.kind) then
    new.status := case when new.document_path is not null then 'em_analise' else 'informada' end;
    new.review_note := null; new.reviewed_at := null;
  end if;
  return new;
end $$;
revoke execute on function public.coverage_status_guard() from public, anon, authenticated;
create trigger coverage_status_guard before insert or update on vehicle_coverages
  for each row execute function public.coverage_status_guard();

create or replace function public.coverage_payment_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') or is_staff() then
    if new.status is distinct from old.status then new.reviewed_at := now(); end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.status := 'em_analise'; new.review_note := null; new.reviewed_at := null;
    if new.ref_month > date_trunc('month', current_date)::date then
      raise exception 'O comprovante não pode ser de um mês futuro.';
    end if;
  end if;
  return new;
end $$;
revoke execute on function public.coverage_payment_guard() from public, anon, authenticated;
create trigger coverage_payment_guard before insert or update on coverage_payments
  for each row execute function public.coverage_payment_guard();

-- Car history for the current owner: every coverage of the car (also from previous owners),
-- with documents and policy numbers only for the coverage the viewer registered.
create or replace function public.vehicle_coverage(p_plate text)
returns table (id uuid, kind coverage_kind, provider_name text, policy_number text, starts_on date, ends_on date,
               status text, review_note text, document_path text, confirmed_month date, last_proof_status text, is_mine boolean)
language sql stable security definer set search_path = public as $$
  select c.id, c.kind, c.provider_name,
         case when c.owner_id = (select auth.uid()) then c.policy_number end,
         c.starts_on, c.ends_on, c.status,
         case when c.owner_id = (select auth.uid()) then c.review_note end,
         case when c.owner_id = (select auth.uid()) then c.document_path end,
         (select max(p.ref_month) from coverage_payments p where p.coverage_id = c.id and p.status = 'verificada'),
         case when c.owner_id = (select auth.uid()) then
           (select p.status from coverage_payments p where p.coverage_id = c.id order by p.ref_month desc limit 1) end,
         c.owner_id = (select auth.uid())
  from vehicle_coverages c
  where c.plate = p_plate and c.status <> 'cancelada'
    and (exists (select 1 from vehicles v where v.plate = p_plate and v.owner_id = (select auth.uid())) or (select is_staff()))
  order by c.starts_on desc
$$;
revoke execute on function public.vehicle_coverage(text) from public, anon;
grant execute on function public.vehicle_coverage(text) to authenticated;

-- Public sale report: name, kind, dates and whether it was verified. Nothing else.
create or replace function public.vehicle_coverage_public(p_token text)
returns table (kind coverage_kind, provider_name text, starts_on date, ends_on date, verified boolean, confirmed_month date)
language sql stable security definer set search_path = public as $$
  select c.kind, c.provider_name, c.starts_on, c.ends_on, c.status = 'verificada',
         (select max(p.ref_month) from coverage_payments p where p.coverage_id = c.id and p.status = 'verificada')
  from share_links s join vehicle_coverages c on c.plate = s.plate
  where s.token = p_token and s.revoked_at is null and c.status not in ('cancelada', 'recusada')
  order by c.starts_on desc
$$;
grant execute on function public.vehicle_coverage_public(text) to anon, authenticated;

-- ---------- private Storage for policies, membership terms and payment proofs ----------
-- Path: <user id>/<plate>/<file>. Each user reads and writes only their own folder; staff reads all.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('coverage-docs', 'coverage-docs', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic'])
on conflict (id) do nothing;

create policy "owner uploads coverage docs" on storage.objects for insert to authenticated
  with check (bucket_id = 'coverage-docs' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "owner reads coverage docs" on storage.objects for select to authenticated
  using (bucket_id = 'coverage-docs' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select is_staff())));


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
