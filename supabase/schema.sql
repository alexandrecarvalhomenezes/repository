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

-- O Meu Mecânico — a car transfer can only be accepted by whoever holds its code.
-- Run once, after 005 (already included at the end of supabase/schema.sql).
--
-- Before this, a transfer sent to a phone number could be accepted by anyone who typed that number
-- in their own profile, because phones are not verified. Now every transfer has a random 12-character
-- code that travels in the WhatsApp message. An email transfer can also be accepted without the code
-- by the account that confirmed that same email address.

create or replace function public.new_code() returns text
language sql volatile set search_path = public as $$
  select upper(right(gen_random_uuid()::text, 12))   -- 48 random bits
$$;
revoke execute on function public.new_code() from public, anon, authenticated;

alter table vehicle_transfers add column code text;
update vehicle_transfers set code = new_code() where code is null;
alter table vehicle_transfers alter column code set default new_code(), alter column code set not null;
create unique index vehicle_transfers_code on vehicle_transfers (code);

create or replace function public.clean_code(c text) returns text
language sql immutable set search_path = public as $$
  select upper(regexp_replace(coalesce(c, ''), '[^0-9A-Za-z]', '', 'g'))
$$;
revoke execute on function public.clean_code(text) from public, anon;
grant execute on function public.clean_code(text) to authenticated;

-- Only a confirmed email proves who the person is. The phone typed in the profile does not count.
create or replace function public.is_transfer_recipient(p_contact text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_contact ~ '@' and exists (
    select 1 from auth.users u
    where u.id = (select auth.uid()) and u.email_confirmed_at is not null
      and lower(u.email) = normalize_contact(p_contact)
  )
$$;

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
  if exists (select 1 from auth.users u left join profiles p on p.id = u.id where u.id = (select auth.uid())
             and normalize_contact(p_contact) in (lower(u.email), normalize_contact(p.phone), normalize_contact(p.whatsapp))) then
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

-- Shared by "accept by confirmed email" and "accept by code". Callers check who may accept.
create or replace function public.complete_transfer(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare t vehicle_transfers; me uuid := (select auth.uid()); n int; v_name text;
begin
  select * into t from vehicle_transfers where id = p_id for update;
  if t.id is null or t.status <> 'pendente' then
    raise exception 'Transferência não encontrada ou já respondida.';
  end if;
  if t.from_owner = me then
    raise exception 'Você não pode aceitar a própria transferência.';
  end if;
  if (select kind from profiles where id = me) is distinct from 'owner' then
    raise exception 'Entre com uma conta de proprietário para receber o carro.';
  end if;
  if not exists (select 1 from vehicles where plate = t.plate and owner_id = t.from_owner) then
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
revoke execute on function public.complete_transfer(uuid) from public, anon, authenticated;

create or replace function public.accept_transfer(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from vehicle_transfers where id = p_id and status = 'pendente' and is_transfer_recipient(to_contact)) then
    raise exception 'Transferência não encontrada ou já respondida.';
  end if;
  perform complete_transfer(p_id);
end $$;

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

-- O Meu Mecânico — close three holes found in the security review.
-- Run after 007 (already appended to supabase/schema.sql).
--
--   1. A shop's row was world-readable once approved, exposing CNPJ, Pix key, e-mail,
--      phone and address. The public now reads only the columns a customer needs; the
--      shop reads its own full row through my_shop().
--   2 & 3. Ratings could be rewritten directly: a shop could inflate the stars on its own
--      services and an owner could overwrite the shop's public reply. Ratings are now
--      written only through functions: the owner writes the stars, the shop writes its reply.

-- ---------- 1. shop private columns ----------
revoke select on shops from anon, authenticated;
grant select (id, trade_name, city, state, district, lat, lng, specialties, opening_hours,
              status, plan, founder, created_at) on shops to anon, authenticated;

-- The shop reads its own full row (CNPJ, Pix, contact, settings) here.
create or replace function public.my_shop()
returns setof shops language sql stable security definer set search_path = public as $$
  select * from shops where account_id = (select auth.uid())
$$;
revoke execute on function public.my_shop() from public, anon;
grant execute on function public.my_shop() to authenticated;

-- ---------- 2 & 3. ratings write only through functions ----------
drop policy "owner rates" on ratings;
drop policy "owner updates rating" on ratings;
drop policy "shop replies" on ratings;

-- Owner of the car rates the service. Writes the stars and the comment, never the reply.
create or replace function public.rate_service(
  p_service_id uuid, p_attendance int, p_service_q int, p_proactivity int, p_punctuality int, p_comment text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from services s join vehicles v on v.plate = s.plate
                 where s.id = p_service_id and v.owner_id = (select auth.uid()) and s.status = 'confirmado') then
    raise exception 'Você só avalia um serviço confirmado de um carro seu.';
  end if;
  if least(p_attendance, p_service_q, p_proactivity, p_punctuality) < 1
     or greatest(p_attendance, p_service_q, p_proactivity, p_punctuality) > 5 then
    raise exception 'Cada nota vai de 1 a 5.';
  end if;
  insert into ratings (service_id, attendance, service, proactivity, punctuality, comment, rated_at)
    values (p_service_id, p_attendance, p_service_q, p_proactivity, p_punctuality, nullif(trim(p_comment), ''), now())
  on conflict (service_id) do update set
    attendance = excluded.attendance, service = excluded.service, proactivity = excluded.proactivity,
    punctuality = excluded.punctuality, comment = excluded.comment, rated_at = now();
end $$;

-- The shop that did the service answers the rating. Writes only its reply.
create or replace function public.reply_rating(p_service uuid, p_reply text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if coalesce(trim(p_reply), '') = '' then raise exception 'Escreva a resposta.'; end if;
  update ratings set shop_reply = trim(p_reply)
    where service_id = p_service
      and service_id in (select id from services where shop_id = (select my_shop_id()));
  if not found then raise exception 'Avaliação não encontrada para a sua empresa.'; end if;
end $$;

do $$ declare f text; begin
  foreach f in array array['my_shop()', 'rate_service(uuid, int, int, int, int, text)', 'reply_rating(uuid, text)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- O Meu Mecânico — vehicle type on each vehicle, plus a reference catalog of
-- brands and models (from the FIPE table) so the owner can pick their vehicle
-- instead of typing it. Year stays a plain number on the vehicle.

-- ---------- vehicle type on the vehicle ----------
alter table vehicles
  add column if not exists vehicle_type text not null default 'carro'
    check (vehicle_type in ('carro','moto','caminhao','van','onibus','outro'));

-- ---------- accent/case-insensitive normaliser (no extension needed) ----------
create or replace function public.vehref_norm(t text)
returns text language sql immutable set search_path = public as $$
  select lower(translate(coalesce(t,''),
    'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ',
    'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC'))
$$;

-- ---------- catalog tables ----------
create table if not exists vehicle_brands (
  id bigint generated always as identity primary key,
  vehicle_type text not null check (vehicle_type in ('carro','moto','caminhao')),
  fipe_code text,
  name text not null,
  name_norm text generated always as (public.vehref_norm(name)) stored,
  unique (vehicle_type, name)
);

create table if not exists vehicle_models (
  id bigint generated always as identity primary key,
  brand_id bigint not null references vehicle_brands on delete cascade,
  fipe_code text,
  name text not null,
  name_norm text generated always as (public.vehref_norm(name)) stored,
  unique (brand_id, name)
);

create index if not exists idx_vehicle_brands_type_name on vehicle_brands (vehicle_type, name);
create index if not exists idx_vehicle_brands_norm on vehicle_brands (name_norm text_pattern_ops);
create index if not exists idx_vehicle_models_brand on vehicle_models (brand_id, name);
create index if not exists idx_vehicle_models_norm on vehicle_models (name_norm text_pattern_ops);

-- public reference data: everyone reads, nobody writes (only migrations/service role)
alter table vehicle_brands enable row level security;
alter table vehicle_models enable row level security;
drop policy if exists "brands are public" on vehicle_brands;
drop policy if exists "models are public" on vehicle_models;
create policy "brands are public" on vehicle_brands for select using (true);
create policy "models are public" on vehicle_models for select using (true);
grant select on vehicle_brands, vehicle_models to anon, authenticated;

-- ---------- lookup functions for the app ----------
-- brands of a type (p_type null or 'all' = every type, for van/ônibus/outro)
create or replace function public.veh_brands(p_type text default null)
returns table (id bigint, name text) language sql stable security definer set search_path = public as $$
  select id, name from vehicle_brands
  where p_type is null or p_type = 'all' or vehicle_type = p_type
  order by name
$$;

-- models of a brand, optionally filtered by a search term (accent/case-insensitive)
create or replace function public.veh_models(p_brand bigint, p_q text default null)
returns table (id bigint, name text) language sql stable security definer set search_path = public as $$
  select id, name from vehicle_models
  where brand_id = p_brand
    and (p_q is null or name_norm like '%' || public.vehref_norm(p_q) || '%')
  order by name
  limit 100
$$;

revoke execute on function public.veh_brands(text), public.veh_models(bigint, text) from public;
grant execute on function public.veh_brands(text), public.veh_models(bigint, text) to anon, authenticated;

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

-- O Meu Mecânico — each side changes only what is its own.
-- Run after 010 (already appended to supabase/schema.sql).

-- ---------- chat: the recipient marks as read, nobody rewrites a message ----------
revoke update on messages from anon, authenticated;
grant update (read_at) on messages to authenticated;

-- ---------- quotes: the owner only answers ----------
revoke update on quotes, quote_items from anon, authenticated;
grant update (status, answered_at) on quotes to authenticated;
grant update (approved) on quote_items to authenticated;
drop policy "owner answers quote" on quotes;
create policy "owner answers quote" on quotes for update to authenticated
  using (owner_id = (select auth.uid()) and status = 'enviado')
  with check (owner_id = (select auth.uid()) and status = 'respondido');

-- ---------- check-in: the owner confirms once, the record itself never changes ----------
revoke update on checkins from anon, authenticated;
grant update (owner_confirmed_at) on checkins to authenticated;
drop policy "owner confirms checkin" on checkins;
create policy "owner confirms checkin" on checkins for update to authenticated
  using (owner_confirmed_at is null
         and appointment_id in (select id from appointments where owner_id = (select auth.uid())))
  with check (owner_confirmed_at is not null
              and appointment_id in (select id from appointments where owner_id = (select auth.uid())));

-- ---------- appointments: one guard for the shop, the mechanic and the owner ----------
drop trigger appointment_owner_guard on appointments;
drop trigger appointment_role_guard on appointments;
drop function owner_appointment_guard();
drop function appointment_role_guard();

create function public.appointment_guard() returns trigger
language plpgsql set search_path = public as $$
declare v_may text[];
begin
  -- Changes made in the Supabase dashboard or SQL Editor (not through the app) are always allowed.
  if current_user not in ('authenticated', 'anon') or is_staff() then return new; end if;

  if tg_op = 'INSERT' then
    if new.shop_id is not distinct from my_shop_id() then
      if new.owner_id is not null then new.presence_confirmed_at := null; end if;
    elsif new.status <> 'pedido' or new.mechanic_id is not null or new.os_status is not null
       or new.deposit_status is not null or new.deposit_value is not null
       or new.service_value is not null or new.presence_confirmed_at is not null then
      raise exception 'O pedido de horário começa sem mecânico, sinal ou valor.';
    end if;
    return new;
  end if;

  if old.shop_id is not distinct from my_shop_id() then
    if new.shop_id <> old.shop_id or new.owner_id is distinct from old.owner_id or new.created_by <> old.created_by then
      raise exception 'O cliente deste agendamento não pode ser trocado.';
    end if;
    if old.owner_id is not null and new.presence_confirmed_at is distinct from old.presence_confirmed_at then
      raise exception 'Só o cliente confirma a própria presença.';
    end if;
    return new;
  end if;

  if old.mechanic_id in (select my_mechanic_ids()) then
    v_may := array['os_status'];
  else
    v_may := array['status', 'presence_confirmed_at'];
    if new.status <> old.status and new.status <> 'cancelado' then
      raise exception 'O cliente só pode cancelar ou confirmar presença.';
    end if;
  end if;
  if to_jsonb(new) - v_may is distinct from to_jsonb(old) - v_may then
    raise exception 'Só a empresa altera os dados do agendamento.';
  end if;
  return new;
end $$;
revoke execute on function public.appointment_guard() from public, anon, authenticated;
create trigger appointment_guard before insert or update on appointments
  for each row execute function public.appointment_guard();

-- ---------- cars belong to owner accounts, whichever way they arrive ----------
-- Covers registering a car, accepting a transfer and claiming an invitation.
create function public.vehicle_owner_kind_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.owner_id is not null and (tg_op = 'INSERT' or new.owner_id is distinct from old.owner_id)
     and (select kind from profiles where id = new.owner_id) is distinct from 'owner' then
    raise exception 'Contas de empresa não podem ter carro. Para o seu carro pessoal, crie uma conta de dono com outro email.';
  end if;
  return new;
end $$;
revoke execute on function public.vehicle_owner_kind_guard() from public, anon, authenticated;
create trigger vehicle_owner_kind_guard before insert or update of owner_id on vehicles
  for each row execute function public.vehicle_owner_kind_guard();

-- O Meu Mecânico — everything the screens in "Funcionalidades do Aplicativo" need.
-- Run after 011 (already appended to supabase/schema.sql).
--
--   1. Security fixes found while building: report links for someone else's plate, values shown to
--      the next owner of a car, notifications written by the client.
--   2. Workshop search and public profile (map, hours, photos, reviews).
--   3. Booking by free slots, work order (OS), check-in, quotes.
--   4. Notifications with preferences, maintenance plan, sale report, CRLV on transfer.
--   5. Download my data and delete my account.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- ============================================================
-- 1. Columns
-- ============================================================
alter table shops
  add column brands text[] not null default '{}',              -- car brands served; empty = all
  add column hours jsonb not null default '{}',                -- {"1": [["08:00","12:00"],["13:30","18:00"]]}, 0 = Sunday
  add column slot_minutes int not null default 60 check (slot_minutes in (30, 60, 90, 120)),
  add column about text check (length(about) <= 600);
alter table profiles add column notify_prefs jsonb not null default '{}';     -- {"mensagens": false}
alter table notifications add column data jsonb not null default '{}';        -- names and dates shown in the notice
alter table mechanics add column specialty text;
alter table services add column mechanic_name text;            -- who did the job; kept even if the mechanic leaves
alter table vehicle_transfers add column crlv_path text;
alter table appointments
  add column os_number bigint generated always as identity,
  add column ready_at timestamptz,                             -- delivery forecast
  add column checklist jsonb not null default '[]'             -- [{"name": "Nível de óleo", "done": true}]
    check (jsonb_typeof(checklist) = 'array' and jsonb_array_length(checklist) <= 40);
create index notifications_user on notifications (user_id, due_at desc);

create or replace function private.valid_hours(h jsonb) returns boolean
language plpgsql immutable set search_path = public as $$
declare d record; r jsonb;
begin
  if jsonb_typeof(h) <> 'object' then return false; end if;
  for d in select * from jsonb_each(h) loop
    if d.key !~ '^[0-6]$' or jsonb_typeof(d.value) <> 'array' or jsonb_array_length(d.value) > 3 then return false; end if;
    for r in select * from jsonb_array_elements(d.value) loop
      if (r->>0) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' or (r->>1) !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
         or (r->>0) is null or (r->>1) is null or (r->>0) >= (r->>1) then return false; end if;
    end loop;
  end loop;
  return true;
end $$;
create or replace function public.shop_hours_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not private.valid_hours(new.hours) then raise exception 'Confira os horários de funcionamento.'; end if;
  return new;
end $$;
revoke execute on function public.shop_hours_guard() from public, anon, authenticated;
create trigger shop_hours_guard before insert or update of hours on shops
  for each row execute function public.shop_hours_guard();

create or replace function private.shop_tz(p_state text) returns text
language sql immutable set search_path = public as $$
  select case when p_state = 'AC' then 'America/Rio_Branco'
              when p_state in ('AM', 'RO', 'RR', 'MT', 'MS') then 'America/Manaus'
              else 'America/Sao_Paulo' end
$$;

create or replace function private.pro_shop() returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v shops;
begin
  select * into v from shops where account_id = (select auth.uid()) and status = 'aprovada';
  if v.id is null then raise exception 'Só empresas aprovadas usam este recurso. Aguarde a conferência do CNPJ.'; end if;
  if v.plan = 'gratis' then raise exception 'Este recurso faz parte do plano Pro.'; end if;
  return v.id;
end $$;

-- ============================================================
-- 2. Private files of a person (CRLV, photo of a suggested shop) and public photos of a shop
-- ============================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('user-docs', 'user-docs', false, 10485760, array['application/pdf', 'image/jpeg', 'image/png', 'image/webp', 'image/heic']),
  ('shop-photos', 'shop-photos', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "person uploads own docs" on storage.objects for insert to authenticated
  with check (bucket_id = 'user-docs' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "person reads own docs" on storage.objects for select to authenticated
  using (bucket_id = 'user-docs' and ((storage.foldername(name))[1] = (select auth.uid())::text or (select is_staff())));
create policy "person deletes own docs" on storage.objects for delete to authenticated
  using (bucket_id in ('user-docs', 'coverage-docs') and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "shop uploads photos" on storage.objects for insert to authenticated
  with check (bucket_id = 'shop-photos' and (storage.foldername(name))[1] = (select my_shop_id())::text);
create policy "shop lists own photos" on storage.objects for select to authenticated
  using (bucket_id = 'shop-photos' and (storage.foldername(name))[1] = (select my_shop_id())::text);
create policy "shop deletes photos" on storage.objects for delete to authenticated
  using (bucket_id = 'shop-photos' and (storage.foldername(name))[1] = (select my_shop_id())::text);

drop policy "shop manages its media" on shop_media;
create policy "shop manages its media" on shop_media for all to authenticated
  using (shop_id = (select my_shop_id()))
  with check (shop_id = (select my_shop_id()) and split_part(storage_path, '/', 1) = shop_id::text);

-- ============================================================
-- 3. Notifications: only the database writes them, with the names and dates to show
-- ============================================================
drop policy "own notifications" on notifications;
create policy "read own notifications" on notifications for select to authenticated using (user_id = (select auth.uid()));
create policy "mark own notifications" on notifications for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
revoke insert, update, delete on notifications from anon, authenticated;
grant update (read_at) on notifications to authenticated;

-- Which preference switch turns a notice off. Null = always on (access, confirmation, transfer).
create or replace function private.notify_group(p_kind text) returns text
language sql immutable set search_path = public as $$
  select case
    when p_kind = 'manutencao' then 'manutencao'
    when p_kind in ('orcamento', 'orcamento_respondido', 'pedido_orcamento') then 'orcamentos'
    when p_kind = 'os_etapa' then 'status'
    when p_kind = 'mensagem' then 'mensagens'
  end
$$;

create or replace function public.notification_fill() returns trigger
language plpgsql security definer set search_path = public as $$
declare g text := private.notify_group(new.kind); d jsonb;
begin
  if g is not null and exists (select 1 from profiles where id = new.user_id and notify_prefs->>g = 'false') then
    return null;
  end if;
  -- One unread notice per subject: a newer one takes its place.
  delete from notifications where user_id = new.user_id and kind = new.kind and ref_id is not distinct from new.ref_id and read_at is null;
  if new.kind in ('confirmar_servico', 'servico_confirmado', 'servico_contestado', 'avaliar_pos', 'avaliacao',
                  'avaliacao_resposta', 'nf_verificada', 'nf_recusada') then
    select jsonb_build_object('shop', sh.trade_name, 'plate', s.plate, 'service', s.work_done) into d
      from services s left join shops sh on sh.id = s.shop_id where s.id = new.ref_id::uuid;
  elsif new.kind = 'os_etapa' or new.kind like 'agendamento%' then
    select jsonb_build_object('shop', sh.trade_name, 'plate', a.plate, 'service', a.service, 'starts_at', a.starts_at,
                              'os_status', a.os_status, 'client', c.name) into d
      from appointments a join shops sh on sh.id = a.shop_id
      left join crm_contacts c on c.shop_id = a.shop_id and c.owner_id = a.owner_id where a.id = new.ref_id::uuid;
  elsif new.kind in ('orcamento', 'orcamento_respondido') then
    select jsonb_build_object('shop', sh.trade_name, 'plate', q.plate, 'service', q.title) into d
      from quotes q join shops sh on sh.id = q.shop_id where q.id = new.ref_id::uuid;
  elsif new.kind = 'mensagem' then
    select case when c.owner_id = new.user_id then jsonb_build_object('shop', sh.trade_name)
                else jsonb_build_object('client', coalesce(p.full_name, 'Cliente')) end into d
      from conversations c join shops sh on sh.id = c.shop_id join profiles p on p.id = c.owner_id where c.id = new.ref_id::uuid;
  elsif new.kind = 'vinculo' then
    select jsonb_build_object('shop', sh.trade_name, 'plate', l.plate) into d
      from vehicle_links l join shops sh on sh.id = l.shop_id where l.plate = new.ref_id and l.status = 'pendente' order by l.requested_at desc limit 1;
  elsif new.kind like 'vinculo%' then
    d := jsonb_build_object('plate', new.ref_id);
  elsif new.kind like 'transferencia%' then
    select jsonb_build_object('plate', t.plate) into d from vehicle_transfers t where t.id = new.ref_id::uuid;
  end if;
  new.data := new.data || jsonb_strip_nulls(coalesce(d, '{}'));
  return new;
end $$;
revoke execute on function public.notification_fill() from public, anon, authenticated;
create trigger notification_fill before insert on notifications for each row execute function public.notification_fill();

create or replace function private.notify(p_user uuid, p_kind text, p_ref text, p_due timestamptz default now(), p_data jsonb default '{}')
returns void language sql security definer set search_path = public as $$
  insert into notifications (user_id, kind, ref_id, due_at, data) select p_user, p_kind, p_ref, p_due, p_data where p_user is not null
$$;

-- messages
create or replace function public.message_notify() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform private.notify(case when c.owner_id = new.sender_id then s.account_id else c.owner_id end, 'mensagem', c.id::text)
    from conversations c join shops s on s.id = c.shop_id where c.id = new.conversation_id;
  return new;
end $$;
create trigger message_notify after insert on messages for each row execute function public.message_notify();

-- link answered, service confirmed, invoice decided, ratings
create or replace function public.link_notify() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status is distinct from old.status and new.status in ('ativo', 'recusado', 'removido') then
    perform private.notify((select account_id from shops where id = new.shop_id),
      case new.status when 'ativo' then 'vinculo_aceito' when 'recusado' then 'vinculo_recusado' else 'vinculo_removido' end, new.plate);
    if new.status = 'ativo' then
      perform crm_touch(new.shop_id, (select owner_id from vehicles where plate = new.plate), 'servico', 'conversa');
    end if;
  end if;
  return new;
end $$;
create trigger link_notify after update of status on vehicle_links for each row execute function public.link_notify();

create or replace function public.service_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := (select account_id from shops where id = new.shop_id);
begin
  if tg_op = 'INSERT' then
    if new.shop_id is not null then perform crm_touch(new.shop_id, new.owner_id, 'servico', 'cliente'); end if;
    return new;
  end if;
  if new.status is distinct from old.status and new.status = 'confirmado' then
    perform private.notify(v_shop, 'servico_confirmado', new.id::text);
    perform private.notify(new.owner_id, 'avaliar_pos', new.id::text, now() + interval '2 days');
  end if;
  if new.invoice_status is distinct from old.invoice_status and new.invoice_status in ('verificada', 'recusada') then
    perform private.notify(v_shop, 'nf_' || new.invoice_status, new.id::text);
    if new.invoice_status = 'verificada' then perform private.notify(new.owner_id, 'nf_verificada', new.id::text); end if;
  end if;
  return new;
end $$;
create trigger service_notify after insert or update of status, invoice_status on services
  for each row execute function public.service_notify();

create or replace function public.rating_notify() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform private.notify((select sh.account_id from services s join shops sh on sh.id = s.shop_id where s.id = new.service_id), 'avaliacao', new.service_id::text);
  elsif new.shop_reply is distinct from old.shop_reply then
    perform private.notify((select owner_id from services where id = new.service_id), 'avaliacao_resposta', new.service_id::text);
  end if;
  return new;
end $$;
create trigger rating_notify after insert or update on ratings for each row execute function public.rating_notify();

create or replace function public.shop_approved_notify() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'aprovada' and old.status <> 'aprovada' then perform private.notify(new.account_id, 'oficina_aprovada', new.id::text); end if;
  return new;
end $$;
create trigger shop_approved_notify after update of status on shops for each row execute function public.shop_approved_notify();

-- ============================================================
-- 4. Workshop search, profile and reviews
-- ============================================================
create or replace function public.shops_public(p_q text default null, p_id uuid default null)
returns table (id uuid, trade_name text, street text, number text, district text, city text, state text, lat double precision, lng double precision,
               specialties text[], brands text[], hours jsonb, opening_hours text, about text, photos text[], founder boolean,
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
         sh.specialties, sh.brands, sh.hours, sh.opening_hours, sh.about, coalesce(m.photos, '{}'), sh.founder,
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
  order by 23 desc, sh.trade_name
  limit 500
$$;

create or replace function public.shop_reviews(p_shop uuid)
returns table (service_id uuid, author text, rated_at timestamptz, stars numeric, comment text, shop_reply text, after_two_days int)
language sql stable security definer set search_path = public as $$
  select r.service_id, coalesce(short_name(p.full_name), 'Cliente'), r.rated_at,
         round((r.attendance + r.service + r.proactivity + r.punctuality) / 4.0, 1), r.comment, r.shop_reply, r.after_two_days::int
  from ratings r join services s on s.id = r.service_id left join profiles p on p.id = s.owner_id
  where s.shop_id = p_shop and s.status = 'confirmado'
  order by r.rated_at desc limit 200
$$;

-- The person who had the car at the time rates; not a later owner.
create or replace function public.rate_service(
  p_service_id uuid, p_attendance int, p_service_q int, p_proactivity int, p_punctuality int, p_comment text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from services s where s.id = p_service_id and s.owner_id = (select auth.uid()) and s.status = 'confirmado' and s.shop_id is not null) then
    raise exception 'Você só avalia um serviço confirmado de um carro seu.';
  end if;
  if p_attendance is null or p_service_q is null or p_proactivity is null or p_punctuality is null
     or least(p_attendance, p_service_q, p_proactivity, p_punctuality) < 1
     or greatest(p_attendance, p_service_q, p_proactivity, p_punctuality) > 5 then
    raise exception 'Dê uma nota de 1 a 5 para cada item.';
  end if;
  insert into ratings (service_id, attendance, service, proactivity, punctuality, comment, rated_at)
    values (p_service_id, p_attendance, p_service_q, p_proactivity, p_punctuality, left(nullif(trim(p_comment), ''), 1000), now())
  on conflict (service_id) do update set
    attendance = excluded.attendance, service = excluded.service, proactivity = excluded.proactivity,
    punctuality = excluded.punctuality, comment = excluded.comment, rated_at = now();
end $$;

create or replace function public.rate_after(p_service uuid, p_stars int)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_stars is null or p_stars not between 1 and 5 then raise exception 'A nota vai de 1 a 5.'; end if;
  update ratings r set after_two_days = p_stars, after_rated_at = now() from services s
    where r.service_id = p_service and s.id = r.service_id and s.owner_id = (select auth.uid())
      and s.status = 'confirmado' and s.confirmed_at <= now() - interval '2 days';
  if not found then raise exception 'Avalie primeiro o atendimento. A segunda nota abre dois dias depois da confirmação.'; end if;
end $$;

create table shop_suggestions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid default auth.uid() references profiles on delete set null,
  name text not null check (length(trim(name)) between 2 and 120),
  phone text not null check (length(phone) between 8 and 20),
  city text check (length(city) <= 120),
  photo_path text,
  created_at timestamptz not null default now()
);
alter table shop_suggestions enable row level security;
create policy "person suggests a shop" on shop_suggestions for insert to authenticated
  with check (user_id = (select auth.uid()) and (photo_path is null or split_part(photo_path, '/', 1) = user_id::text));
create policy "person and staff read suggestions" on shop_suggestions for select to authenticated
  using (user_id = (select auth.uid()) or (select is_staff()));

create table plan_requests (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references shops on delete cascade,
  plan text not null check (plan in ('gratis', 'pro', 'plus')),
  created_at timestamptz not null default now()
);
alter table plan_requests enable row level security;
create policy "shop asks for a plan" on plan_requests for insert to authenticated with check (shop_id = (select my_shop_id()));
create policy "shop and staff read plan requests" on plan_requests for select to authenticated using (shop_id = (select my_shop_id()) or (select is_staff()));

-- ============================================================
-- 5. Services: the values belong to who paid
-- ============================================================
-- Before this, the next owner of a car could read what the previous owner paid.
drop policy "owner reads services" on services;
create policy "payer, shop and staff read services" on services for select to authenticated
  using (owner_id = (select auth.uid()) or shop_id = (select my_shop_id()) or (select is_staff()));

create or replace function public.owns_km_photo(p_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from services s join vehicles v on v.plate = s.plate
                 where s.odometer_photo_path = p_path and v.owner_id = (select auth.uid()))
$$;
revoke execute on function public.owns_km_photo(text) from public, anon;
grant execute on function public.owns_km_photo(text) to authenticated;
drop policy "service docs readers" on storage.objects;
create policy "service docs readers" on storage.objects for select to authenticated
  using (bucket_id = 'service-docs' and (
    (storage.foldername(name))[1] = (select my_shop_id())::text
    or (select is_staff())
    or owns_km_photo(objects.name)
    or exists (select 1 from services s where s.invoice_path = objects.name and s.owner_id = (select auth.uid()))
    or exists (select 1 from checkins c where objects.name = any (c.photo_paths))   -- checkins RLS: the customer of that booking
  ));

-- Every service of the cars I own now. What I did not pay comes without values and invoice file.
create or replace function public.owner_services(p_plate text default null, p_id uuid default null)
returns setof jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', s.id, 'plate', s.plate, 'shop_id', s.shop_id, 'mine', s.owner_id is not distinct from me.id, 'category', s.category,
    'service_date', s.service_date, 'odometer_km', s.odometer_km, 'odometer_note', s.odometer_note,
    'odometer_flagged', exists (select 1 from odometer_readings o where o.service_id = s.id and o.flagged), 'odometer_photo_path', s.odometer_photo_path,
    'problem', s.problem, 'work_done', s.work_done, 'labor_hours', s.labor_hours, 'status', s.status, 'invoice_status', s.invoice_status,
    'mechanic', s.mechanic_name, 'declared', s.declared, 'declared_shop_name', s.declared_shop_name, 'confirmed_at', s.confirmed_at,
    'shop_name', sh.trade_name, 'brand', v.brand, 'model', v.model,
    'detailing', (select coalesce(jsonb_agg(d.emoji || ' ' || d.name order by d.name), '[]') from service_detailing x join detailing_services d on d.id = x.detailing_id where x.service_id = s.id),
    'parts', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'name', p.name, 'quantity', p.quantity,
                'unit_value', case when s.owner_id = me.id then p.unit_value end) order by p.name), '[]') from service_parts p where p.service_id = s.id))
    || case when s.owner_id = me.id then jsonb_build_object(
         'labor_value', s.labor_value, 'parts_value', s.parts_value, 'detailing_value', s.detailing_value,
         'invoice_path', s.invoice_path, 'contest_reason', s.contest_reason, 'contest_paid', s.contest_paid, 'contest_note', s.contest_note,
         'rating', (select to_jsonb(r) from ratings r where r.service_id = s.id)) else '{}' end
  from (select (select auth.uid()) id) me join vehicles v on v.owner_id = me.id join services s on s.plate = v.plate
  left join shops sh on sh.id = s.shop_id
  where (p_plate is null or v.plate = p_plate) and (p_id is null or s.id = p_id)
  order by s.service_date desc, s.created_at desc
$$;

create or replace function public.km_history(p_plate text)
returns table (id uuid, km int, read_on date, shop_name text, photo_path text, note text, flagged boolean)
language sql stable security definer set search_path = public as $$
  select o.id, o.km, o.read_on, sh.trade_name, o.photo_path, o.note, o.flagged
  from odometer_readings o join vehicles v on v.plate = o.plate left join services s on s.id = o.service_id left join shops sh on sh.id = s.shop_id
  where o.plate = p_plate and v.owner_id = (select auth.uid()) order by o.read_on desc, o.created_at desc
$$;

create or replace function public.set_service_mechanic(p_service uuid, p_mechanic uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  update services s set mechanic_name = m.name from mechanics m
    where s.id = p_service and s.shop_id = (select my_shop_id()) and m.id = p_mechanic and m.shop_id = s.shop_id and s.mechanic_name is null;
  if not found then raise exception 'Escolha um mecânico da sua equipe.'; end if;
end $$;

-- Shops that may see my cars, or asked to.
create or replace function public.my_links()
returns table (plate text, brand text, model text, shop_id uuid, shop_name text, city text, state text, status text, since timestamptz, stars numeric, n bigint)
language sql stable security definer set search_path = public as $$
  select l.plate, v.brand, v.model, l.shop_id, sh.trade_name, sh.city, sh.state::text, l.status,
         coalesce(l.decided_at, l.requested_at),
         (select round(avg((r.attendance + r.service + r.proactivity + r.punctuality) / 4.0), 1) from ratings r join services s on s.id = r.service_id where s.shop_id = sh.id and s.status = 'confirmado'),
         (select count(*) from ratings r join services s on s.id = r.service_id where s.shop_id = sh.id and s.status = 'confirmado')
  from vehicle_links l join vehicles v on v.plate = l.plate join shops sh on sh.id = l.shop_id
  where v.owner_id = (select auth.uid()) and l.status in ('pendente', 'ativo') order by l.status desc, l.requested_at desc
$$;

-- ============================================================
-- 6. Booking, work order and check-in
-- ============================================================
create or replace function public.shop_day_slots(p_shop uuid, p_day date)
returns table (starts_at timestamptz, free boolean)
language sql stable security definer set search_path = public, private as $$
  with sh as (select *, private.shop_tz(state::text) tz from shops where id = p_shop and status = 'aprovada'),
  cap as (select greatest(1, count(*)) n from mechanics where shop_id = p_shop and active),
  slot as (
    select g at time zone sh.tz as s, make_interval(mins => sh.slot_minutes) as len
    from sh, jsonb_array_elements(coalesce(sh.hours -> extract(dow from p_day)::int::text, '[]')) h,
         generate_series(p_day + (h->>0)::time, p_day + (h->>1)::time - make_interval(mins => sh.slot_minutes), make_interval(mins => sh.slot_minutes)) g
    where p_day between current_date - 1 and current_date + 90
  )
  select s, s > now() and (select count(*) from appointments a where a.shop_id = p_shop and a.status in ('pedido', 'confirmado')
                           and a.starts_at < s + len and a.ends_at > s) < cap.n
  from slot, cap order by s
$$;

-- Owners book only through this function, so nobody takes a busy or closed time.
drop policy "owner requests booking" on appointments;
create or replace function public.book_appointment(p_shop uuid, p_plate text, p_service text, p_starts timestamptz, p_note text default null)
returns uuid language plpgsql security definer set search_path = public, private as $$
declare v_id uuid; sh shops; me uuid := (select auth.uid());
begin
  select * into sh from shops where id = p_shop and status = 'aprovada' for update;   -- one booking at a time per shop
  if sh.id is null then raise exception 'Esta oficina não está recebendo agendamentos.'; end if;
  if not exists (select 1 from vehicles where plate = p_plate and owner_id = me) then raise exception 'Escolha um veículo seu.'; end if;
  if coalesce(trim(p_service), '') = '' or length(p_service) > 120 then raise exception 'Informe o serviço que você precisa.'; end if;
  if (select count(*) from appointments where owner_id = me and status = 'pedido') >= 10 then
    raise exception 'Você já tem 10 pedidos esperando resposta. Aguarde as oficinas responderem.';
  end if;
  if not exists (select 1 from shop_day_slots(p_shop, (p_starts at time zone private.shop_tz(sh.state::text))::date) d where d.starts_at = p_starts and d.free) then
    raise exception 'Este horário não está mais disponível. Escolha outro.';
  end if;
  insert into appointments (shop_id, owner_id, plate, service, starts_at, ends_at, note, created_by)
    values (p_shop, me, p_plate, trim(p_service), p_starts, p_starts + make_interval(mins => sh.slot_minutes), left(nullif(trim(p_note), ''), 500), me)
    returning id into v_id;
  return v_id;
end $$;

create or replace function public.appointment_guard() returns trigger
language plpgsql set search_path = public as $$
declare v_may text[];
begin
  -- Changes made by our own functions or in the Supabase dashboard are always allowed.
  if current_user not in ('authenticated', 'anon') or is_staff() then return new; end if;

  if tg_op = 'INSERT' then
    if new.shop_id is distinct from my_shop_id() then raise exception 'Escolha um horário livre na agenda da oficina.'; end if;
    if new.owner_id is not null then
      new.presence_confirmed_at := null;
      if not exists (select 1 from crm_contacts where shop_id = new.shop_id and owner_id = new.owner_id) then
        raise exception 'Este cliente ainda não falou com a sua empresa pelo app.';
      end if;
    end if;
    if new.contact_id is not null and not exists (select 1 from crm_contacts where id = new.contact_id and shop_id = new.shop_id) then
      raise exception 'Escolha um cliente da sua lista.';
    end if;
    if new.plate is not null and not exists (select 1 from vehicle_links where plate = new.plate and shop_id = new.shop_id and status in ('ativo', 'convite')) then
      raise exception 'O dono ainda não liberou este carro para a sua empresa.';
    end if;
    if new.os_status is not null and shop_plan(new.shop_id) = 'gratis' then raise exception 'A ordem de serviço faz parte do plano Pro.'; end if;
    return new;
  end if;

  if old.shop_id is not distinct from my_shop_id() then
    if new.shop_id <> old.shop_id or new.owner_id is distinct from old.owner_id or new.created_by is distinct from old.created_by
       or new.plate is distinct from old.plate and old.plate is not null then
      raise exception 'O cliente e o carro deste agendamento não podem ser trocados.';
    end if;
    if new.plate is distinct from old.plate and not exists (select 1 from vehicle_links where plate = new.plate and shop_id = new.shop_id and status in ('ativo', 'convite')) then
      raise exception 'O dono ainda não liberou este carro para a sua empresa.';
    end if;
    if old.owner_id is not null and new.presence_confirmed_at is distinct from old.presence_confirmed_at then
      raise exception 'Só o cliente confirma a própria presença.';
    end if;
    if new.os_status is distinct from old.os_status or new.service_value is distinct from old.service_value then
      if shop_plan(new.shop_id) = 'gratis' then raise exception 'A ordem de serviço faz parte do plano Pro.'; end if;
      raise exception 'Mude a etapa pela ordem de serviço.';
    end if;
    return new;
  end if;

  if old.mechanic_id in (select my_mechanic_ids()) then
    v_may := array['os_status'];
  else
    v_may := array['status', 'presence_confirmed_at'];
    if new.status <> old.status and (new.status <> 'cancelado' or old.status not in ('pedido', 'confirmado')) then
      raise exception 'O cliente só pode cancelar ou confirmar presença.';
    end if;
    if old.os_status is not null and new.status <> old.status then
      raise exception 'O carro já está na oficina. Fale com ela para cancelar.';
    end if;
  end if;
  if to_jsonb(new) - v_may is distinct from to_jsonb(old) - v_may then
    raise exception 'Só a empresa altera os dados do agendamento.';
  end if;
  return new;
end $$;

-- Work-order steps. The final value is what the customer approved in the quote.
create or replace function public.advance_os(p_id uuid, p_status os_status, p_value numeric default null)
returns void language plpgsql security definer set search_path = public, private as $$
declare v_shop uuid := private.pro_shop(); a appointments; v_total numeric;
begin
  select * into a from appointments where id = p_id and shop_id = v_shop for update;
  if a.id is null then raise exception 'Agendamento não encontrado.'; end if;
  if a.status not in ('confirmado', 'concluido') then raise exception 'Confirme o agendamento antes de abrir a ordem de serviço.'; end if;
  if a.os_status = 'entregue' then raise exception 'Este carro já foi entregue.'; end if;
  select sum(i.value) into v_total from quotes q join quote_items i on i.quote_id = q.id
    where q.appointment_id = p_id and q.status = 'respondido' and i.approved;
  if v_total is null and p_value < 0 then raise exception 'O valor não pode ser negativo.'; end if;
  update appointments set os_status = p_status,
         service_value = coalesce(v_total, p_value, service_value),
         status = case when p_status = 'entregue' then 'concluido'::appointment_status else 'confirmado'::appointment_status end
    where id = p_id;
end $$;

drop policy "shop or mechanic logs status" on appointment_events;
create or replace function public.appointment_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := (select account_id from shops where id = new.shop_id); me uuid := (select auth.uid()); v_other uuid;
        v_tz text := private.shop_tz((select state::text from shops where id = new.shop_id));
begin
  v_other := case when me is not distinct from new.owner_id then v_shop else new.owner_id end;
  if tg_op = 'INSERT' then
    perform private.notify(v_other, case when me is not distinct from new.owner_id then 'agendamento_pedido' else 'agendamento_novo' end, new.id::text);
  else
    if new.status is distinct from old.status and new.status in ('confirmado', 'recusado', 'cancelado') and old.status in ('pedido', 'confirmado') then
      perform private.notify(v_other, 'agendamento_' || new.status, new.id::text);
    elsif new.starts_at is distinct from old.starts_at then
      perform private.notify(v_other, 'agendamento_mudou', new.id::text);
    end if;
    if new.os_status is distinct from old.os_status and new.os_status is not null then
      insert into appointment_events (appointment_id, os_status, by_user) values (new.id, new.os_status, me);
      perform private.notify(new.owner_id, 'os_etapa', new.id::text);
    end if;
  end if;
  -- reminder at 7 in the morning of the day
  if tg_op = 'INSERT' or new.status is distinct from old.status or new.starts_at is distinct from old.starts_at then
    delete from notifications where kind = 'agendamento_hoje' and ref_id = new.id::text and read_at is null;
    if new.status = 'confirmado' and new.starts_at > now() then
      perform private.notify(new.owner_id, 'agendamento_hoje', new.id::text,
        greatest(now(), ((new.starts_at at time zone v_tz)::date + time '07:00') at time zone v_tz));
    end if;
  end if;
  return new;
end $$;
create trigger appointment_notify after insert or update on appointments for each row execute function public.appointment_notify();

drop policy "shop or mechanic checks in" on checkins;
create or replace function public.save_checkin(p_id uuid, p_damages text[], p_fuel text, p_objects text, p_notes text, p_photos text[])
returns void language plpgsql security definer set search_path = public, private as $$
declare v_shop uuid := private.pro_shop(); a appointments; f text;
begin
  select * into a from appointments where id = p_id and shop_id = v_shop for update;
  if a.id is null or a.status <> 'confirmado' then raise exception 'Confirme o agendamento antes do checklist.'; end if;
  if exists (select 1 from checkins where appointment_id = p_id) then raise exception 'O checklist de entrada já foi feito.'; end if;
  if coalesce(cardinality(p_photos), 0) not between 4 and 20 then raise exception 'Tire pelo menos 4 fotos do carro.'; end if;
  foreach f in array p_photos loop perform check_service_doc(v_shop, f); end loop;
  insert into checkins (appointment_id, damages, fuel, objects, notes, photo_paths)
    values (p_id, coalesce(p_damages, '{}'), p_fuel, left(nullif(trim(p_objects), ''), 500), left(nullif(trim(p_notes), ''), 1000), p_photos);
  if a.os_status is null then update appointments set os_status = 'recebido' where id = p_id; end if;
end $$;

-- Bookings for both sides, with everything the screens show.
create or replace function public.my_appointments(p_id uuid default null, p_from timestamptz default null)
returns setof jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', a.id, 'os_number', a.os_number, 'shop_id', a.shop_id, 'shop_name', sh.trade_name, 'address', concat_ws(', ', sh.street, sh.number, sh.district, sh.city),
    'plate', a.plate, 'brand', v.brand, 'model', v.model, 'service', a.service, 'starts_at', a.starts_at, 'ends_at', a.ends_at,
    'status', a.status, 'os_status', a.os_status, 'note', a.note, 'mechanic_id', a.mechanic_id, 'mechanic', m.name, 'ready_at', a.ready_at,
    'service_value', a.service_value, 'checklist', a.checklist, 'presence_confirmed_at', a.presence_confirmed_at,
    'client', case when a.shop_id = me.shop then coalesce(c.name, co.name, 'Cliente') end,
    'has_owner', a.owner_id is not null,
    'conversation_id', (select k.id from conversations k where k.shop_id = a.shop_id and k.owner_id = a.owner_id),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('os_status', e.os_status, 'at', e.at) order by e.id), '[]') from appointment_events e where e.appointment_id = a.id),
    'checkin', (select to_jsonb(k) from checkins k where k.appointment_id = a.id),
    'quotes', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'title', q.title, 'status', q.status, 'valid_until', q.valid_until) order by q.created_at), '[]') from quotes q where q.appointment_id = a.id))
  from (select (select auth.uid()) id, my_shop_id() shop) me
  join appointments a on a.owner_id = me.id or a.shop_id = me.shop
  join shops sh on sh.id = a.shop_id left join vehicles v on v.plate = a.plate left join mechanics m on m.id = a.mechanic_id
  left join crm_contacts c on c.id = a.contact_id left join crm_contacts co on co.shop_id = a.shop_id and co.owner_id = a.owner_id
  where (p_id is null or a.id = p_id) and (p_from is null or a.starts_at >= p_from or (a.os_status is not null and a.os_status <> 'entregue' and a.status = 'confirmado'))
  order by a.starts_at limit 1000
$$;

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
    'no_invoice', (select count(*) from services v where v.shop_id = s.id and v.invoice_status in ('nenhuma', 'recusada') and v.status <> 'contestado' and v.service_date > current_date - 60),
    'done_month', (select count(*) from services v where v.shop_id = s.id and date_trunc('month', v.service_date) = date_trunc('month', current_date)),
    'value_month', case when s.plan <> 'gratis' then (select coalesce(sum(v.labor_value + v.parts_value + v.detailing_value), 0) from services v where v.shop_id = s.id and v.status <> 'contestado' and date_trunc('month', v.service_date) = date_trunc('month', current_date)) end,
    'unread', (select count(*) from messages m join conversations c on c.id = m.conversation_id where c.shop_id = s.id and m.read_at is null and m.sender_id = c.owner_id))
  from (select *, private.shop_tz(state::text) tz from shops where account_id = (select auth.uid())) s
$$;

-- Everything my shop recorded, newest first (Serviços tab).
create or replace function public.shop_services()
returns table (id uuid, plate text, brand text, model text, category text, service_date date, work_done text, odometer_km int, has_photo boolean,
               total numeric, status text, invoice_status text, contest_reason text, contest_paid numeric, contest_note text, stars numeric, comment text, shop_reply text)
language sql stable security definer set search_path = public as $$
  select s.id, s.plate, v.brand, v.model, s.category, s.service_date, s.work_done, s.odometer_km, s.odometer_photo_path is not null,
         s.labor_value + s.parts_value + s.detailing_value, s.status, s.invoice_status, s.contest_reason, s.contest_paid, s.contest_note,
         round((r.attendance + r.service + r.proactivity + r.punctuality) / 4.0, 1), r.comment, r.shop_reply
  from services s join vehicles v on v.plate = s.plate left join ratings r on r.service_id = s.id
  where s.shop_id = (select my_shop_id()) order by s.service_date desc, s.created_at desc limit 500
$$;

-- More than one mechanic is a Plus feature, also when one is switched back on.
create or replace function public.mechanics_plan_limit() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.active and shop_plan(new.shop_id) <> 'plus'
     and (select count(*) from mechanics where shop_id = new.shop_id and active and id <> new.id) >= 1 then
    raise exception 'Vários mecânicos fazem parte do plano Plus.';
  end if;
  return new;
end $$;
drop trigger mechanics_limit on mechanics;
create trigger mechanics_limit before insert or update of active on mechanics for each row execute function mechanics_plan_limit();

-- ============================================================
-- 7. Quotes
-- ============================================================
drop policy "shop sends quotes" on quotes;
drop policy "shop writes items" on quote_items;
drop policy "owner answers quote" on quotes;
drop policy "owner approves items" on quote_items;
revoke insert, update, delete on quotes, quote_items from anon, authenticated;

-- p_items: [{"description": "Pastilhas", "kind": "peca", "value": 312, "need": "nec"}]
create or replace function public.send_quote(p_plate text, p_appointment uuid, p_title text, p_note text, p_lead text, p_valid date, p_items jsonb)
returns uuid language plpgsql security definer set search_path = public, private as $$
declare v_shop uuid := private.pro_shop(); a appointments; v_owner uuid; v_plate text := p_plate; v_id uuid;
begin
  if p_appointment is not null then
    select * into a from appointments where id = p_appointment and shop_id = v_shop;
    if a.id is null or a.status <> 'confirmado' then raise exception 'Confirme o agendamento antes do orçamento.'; end if;
    v_owner := a.owner_id; v_plate := a.plate;
    if exists (select 1 from quotes where appointment_id = p_appointment and status = 'enviado' and valid_until >= current_date) then
      raise exception 'Já existe um orçamento esperando a resposta do dono.';
    end if;
  else
    select v.owner_id into v_owner from vehicles v join vehicle_links l on l.plate = v.plate
      where v.plate = p_plate and l.shop_id = v_shop and l.status = 'ativo';
  end if;
  if v_owner is null then raise exception 'O dono precisa estar no app e ter liberado o carro para receber o orçamento.'; end if;
  if coalesce(trim(p_title), '') = '' then raise exception 'Dê um nome para o orçamento.'; end if;
  if p_valid is null or p_valid < current_date or p_valid > current_date + 90 then raise exception 'A validade vai de hoje até 90 dias.'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 60 then
    raise exception 'Inclua de 1 a 60 itens no orçamento.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) i where coalesce(trim(i->>'description'), '') = '' or length(i->>'description') > 200
             or coalesce((i->>'value')::numeric, 0) <= 0 or i->>'kind' not in ('peca', 'mao', 'svc') or i->>'need' not in ('nec', 'rec')) then
    raise exception 'Preencha o nome e o valor de cada item.';
  end if;
  insert into quotes (shop_id, owner_id, plate, appointment_id, title, note, lead_time, valid_until)
    values (v_shop, v_owner, v_plate, p_appointment, left(trim(p_title), 120), left(nullif(trim(p_note), ''), 1000), left(nullif(trim(p_lead), ''), 80), p_valid)
    returning id into v_id;
  insert into quote_items (quote_id, description, kind, value, need)
    select v_id, trim(i->>'description'), i->>'kind', round((i->>'value')::numeric, 2), i->>'need' from jsonb_array_elements(p_items) i;
  if p_appointment is not null then update appointments set os_status = 'orcamento' where id = p_appointment; end if;
  perform private.notify(v_owner, 'orcamento', v_id::text);
  return v_id;
end $$;

-- The owner picks the items; an empty list refuses the whole quote.
create or replace function public.answer_quote(p_quote uuid, p_items uuid[])
returns numeric language plpgsql security definer set search_path = public, private as $$
declare q quotes; v_total numeric;
begin
  select * into q from quotes where id = p_quote and owner_id = (select auth.uid()) for update;
  if q.id is null or q.status <> 'enviado' then raise exception 'Este orçamento já foi respondido.'; end if;
  if q.valid_until < current_date then raise exception 'Este orçamento venceu. Peça um novo à oficina.'; end if;
  update quote_items set approved = id = any (coalesce(p_items, '{}')) where quote_id = p_quote;
  update quotes set status = 'respondido', answered_at = now() where id = p_quote;
  select coalesce(sum(value), 0) into v_total from quote_items where quote_id = p_quote and approved;
  perform private.notify((select account_id from shops where id = q.shop_id), 'orcamento_respondido', p_quote::text, now(), jsonb_build_object('total', v_total));
  return v_total;
end $$;

create or replace function public.my_quotes(p_id uuid default null)
returns setof jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(q) - 'owner_id' - 'contact_id' || jsonb_build_object('shop_name', sh.trade_name, 'brand', v.brand, 'model', v.model,
    'client', case when q.shop_id = me.shop then (select name from crm_contacts c where c.shop_id = q.shop_id and c.owner_id = q.owner_id) end,
    'items', (select coalesce(jsonb_agg(jsonb_build_object('id', i.id, 'description', i.description, 'kind', i.kind, 'value', i.value, 'need', i.need, 'approved', i.approved) order by i.need, i.description), '[]') from quote_items i where i.quote_id = q.id))
  from (select (select auth.uid()) id, my_shop_id() shop) me join quotes q on q.owner_id = me.id or q.shop_id = me.shop
  join shops sh on sh.id = q.shop_id left join vehicles v on v.plate = q.plate
  where p_id is null or q.id = p_id order by q.created_at desc limit 300
$$;

-- ============================================================
-- 8. Chat and clients
-- ============================================================
-- A person may only mention a car of their own in a conversation or quote request.
drop policy "owner opens conversation" on conversations;
create or replace function public.open_conversation(p_shop uuid, p_plate text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; me uuid := (select auth.uid());
begin
  if (select kind from profiles where id = me) is distinct from 'owner' then raise exception 'Entre com uma conta de proprietário para falar com a oficina.'; end if;
  if not exists (select 1 from shops where id = p_shop and status = 'aprovada') then raise exception 'Esta oficina não está disponível.'; end if;
  if p_plate is not null and not exists (select 1 from vehicles where plate = p_plate and owner_id = me) then raise exception 'Escolha um veículo seu.'; end if;
  insert into conversations (shop_id, owner_id, plate) values (p_shop, me, p_plate)
    on conflict (shop_id, owner_id) do update set plate = coalesce(excluded.plate, conversations.plate) returning id into v_id;
  return v_id;
end $$;
drop policy "owner manages requests" on quote_requests;
create policy "owner manages requests" on quote_requests for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()) and plate in (select plate from vehicles where owner_id = (select auth.uid())));

create or replace function public.my_conversations()
returns table (id uuid, shop_id uuid, title text, plate text, last_body text, last_message_at timestamptz, unread bigint)
language sql stable security definer set search_path = public as $$
  select c.id, c.shop_id, case when c.owner_id = me.id then sh.trade_name else coalesce(k.name, 'Cliente') end, c.plate,
         (select m.body from messages m where m.conversation_id = c.id order by m.created_at desc, m.id desc limit 1), c.last_message_at,
         (select count(*) from messages m where m.conversation_id = c.id and m.read_at is null and m.sender_id <> me.id)
  from (select (select auth.uid()) id, my_shop_id() shop) me
  join conversations c on c.owner_id = me.id or c.shop_id = me.shop join shops sh on sh.id = c.shop_id
  left join crm_contacts k on k.shop_id = c.shop_id and k.owner_id = c.owner_id
  order by c.last_message_at desc limit 300
$$;

create or replace function public.my_badges() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'notifications', (select count(*) from notifications where user_id = me.id and read_at is null and due_at <= now() and kind <> 'mensagem'),
    'messages', (select count(*) from messages m join conversations c on c.id = m.conversation_id
                 where (c.owner_id = me.id or c.shop_id = me.shop) and m.read_at is null and m.sender_id <> me.id))
  from (select (select auth.uid()) id, my_shop_id() shop) me
$$;

-- The shop never links a contact to an app account by itself; notes, tags and typed contacts are Pro.
create or replace function public.crm_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if new.owner_id is distinct from (case when tg_op = 'UPDATE' then old.owner_id end) then raise exception 'Este contato não pode ser ligado a uma conta.'; end if;
  if shop_plan(new.shop_id) = 'gratis' and (tg_op = 'INSERT' or new.notes is distinct from old.notes or new.tags is distinct from old.tags) then
    raise exception 'Anotações e contatos próprios fazem parte do plano Pro.';
  end if;
  return new;
end $$;
create trigger crm_guard before insert or update on crm_contacts for each row execute function public.crm_guard();

create or replace function public.shop_clients()
returns table (id uuid, name text, phone text, stage crm_stage, notes text, has_account boolean, conversation_id uuid, plate text, car text, last_service date)
language sql stable security definer set search_path = public as $$
  select c.id, c.name, c.phone, c.stage, c.notes, c.owner_id is not null,
         (select k.id from conversations k where k.shop_id = c.shop_id and k.owner_id = c.owner_id), v.plate, v.brand || ' ' || v.model,
         (select max(s.service_date) from services s where s.shop_id = c.shop_id and s.owner_id = c.owner_id)
  from crm_contacts c
  left join lateral (   -- only a car the owner released to this shop
    select v.plate, v.brand, v.model from vehicles v join vehicle_links l on l.plate = v.plate and l.shop_id = c.shop_id and l.status = 'ativo'
    where v.owner_id = c.owner_id order by l.decided_at desc nulls last limit 1) v on true
  where c.shop_id = (select my_shop_id()) order by c.created_at desc limit 1000
$$;

-- ============================================================
-- 9. Maintenance plan
-- ============================================================
create table maintenance_items (
  id uuid primary key default gen_random_uuid(),
  plate text not null references vehicles on delete cascade,
  name text not null check (length(trim(name)) between 2 and 80),
  every_km int check (every_km between 500 and 300000),
  every_months int check (every_months between 1 and 120),
  match text,                          -- words that mark the item as done when a service is confirmed; set only by us
  last_km int,
  last_on date check (last_on <= current_date + 1),
  created_at timestamptz not null default now(),
  check (every_km is not null or every_months is not null)
);
create index maintenance_items_plate on maintenance_items (plate);
alter table maintenance_items enable row level security;
create policy "owner manages plan" on maintenance_items for all to authenticated
  using (plate in (select plate from vehicles where owner_id = (select auth.uid())))
  with check (plate in (select plate from vehicles where owner_id = (select auth.uid())));
revoke insert, update on maintenance_items from anon, authenticated;
grant insert (plate, name, every_km, every_months, last_on), update (name, every_km, every_months, last_on) on maintenance_items to authenticated;

create or replace function private.mark_maintenance(p_plate text, p_text text, p_km int, p_on date) returns void
language sql security definer set search_path = public as $$
  update maintenance_items set last_on = p_on, last_km = coalesce(p_km, last_km)
    where plate = p_plate and match is not null and vehref_norm(p_text) ~ match and (last_on is null or last_on <= p_on)
$$;

create or replace function public.service_maintenance() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status in ('confirmado', 'declarado') and (tg_op = 'INSERT' or new.status is distinct from old.status) then
    perform private.mark_maintenance(new.plate, concat_ws(' ', new.problem, new.work_done,
      (select string_agg(name, ' ') from service_parts where service_id = new.id)), new.odometer_km, new.service_date);
  end if;
  return new;
end $$;
create trigger service_maintenance after insert or update of status on services for each row execute function public.service_maintenance();

create or replace function public.start_maintenance(p_plate text) returns void
language plpgsql security definer set search_path = public, private as $$
declare v vehicles; s record;
begin
  select * into v from vehicles where plate = p_plate and owner_id = (select auth.uid()) for update;
  if v.plate is null then raise exception 'Veículo não encontrado.'; end if;
  if exists (select 1 from maintenance_items where plate = p_plate) then return; end if;
  if v.vehicle_type = 'moto' then
    insert into maintenance_items (plate, name, every_km, every_months, match) values
      (p_plate, 'Troca de óleo e filtro', 3000, 6, '\moleo'), (p_plate, 'Revisão periódica', 6000, 6, 'revis(ao|oes)'),
      (p_plate, 'Relação (corrente, coroa e pinhão)', 15000, null, 'relacao|corrente|coroa|pinhao'),
      (p_plate, 'Pastilhas e lonas de freio', 10000, null, 'pastilha|lona'), (p_plate, 'Pneus', 12000, 48, 'pneu'),
      (p_plate, 'Bateria', null, 24, 'bateria');
  else
    insert into maintenance_items (plate, name, every_km, every_months, match) values
      (p_plate, 'Troca de óleo e filtro', case when v.usage = 'particular' then 10000 else 5000 end, 6, '\moleo'),
      (p_plate, 'Revisão periódica', 10000, 12, 'revis(ao|oes)'), (p_plate, 'Pastilhas de freio', 30000, null, 'pastilha'),
      (p_plate, 'Alinhamento e balanceamento', 10000, null, 'alinhamento|balanceamento'), (p_plate, 'Filtros de ar e de cabine', 15000, 12, 'filtro.*(ar|cabine)'),
      (p_plate, 'Fluido de freio', null, 24, 'fluido.*freio'), (p_plate, 'Líquido de arrefecimento', 40000, 24, 'arrefecimento|radiador|aditivo'),
      (p_plate, 'Bateria', null, 24, 'bateria');
  end if;
  for s in select x.*, (select string_agg(name, ' ') from service_parts where service_id = x.id) parts from services x
           where x.plate = p_plate and x.status in ('confirmado', 'declarado') order by service_date loop
    perform private.mark_maintenance(p_plate, concat_ws(' ', s.problem, s.work_done, s.parts), s.odometer_km, s.service_date);
  end loop;
end $$;

-- Due by date or km, whichever comes first; warning 15 days or 500 km before.
create or replace function public.maintenance_status(p_plate text default null)
returns table (id uuid, plate text, name text, every_km int, every_months int, last_on date, last_km int, due_on date, due_km int, status text)
language sql stable security definer set search_path = public as $$
  select x.id, x.plate, x.name, x.every_km, x.every_months, x.last_on, x.last_km, x.due_on, x.due_km,
         case when x.last_on is null then 'sem_registro'
              when x.due_on < current_date or x.odometer_km >= x.due_km then 'atrasado'
              when x.due_on - 15 <= current_date or x.odometer_km >= x.due_km - 500 then 'atencao'
              else 'em_dia' end
  from (select m.*, v.odometer_km, (m.last_on + make_interval(months => m.every_months))::date due_on, m.last_km + m.every_km due_km
        from maintenance_items m join vehicles v on v.plate = m.plate
        where v.owner_id = (select auth.uid()) and (p_plate is null or m.plate = p_plate)) x
  order by array_position(array['atrasado', 'atencao', 'em_dia', 'sem_registro'],
    case when x.last_on is null then 'sem_registro' when x.due_on < current_date or x.odometer_km >= x.due_km then 'atrasado'
         when x.due_on - 15 <= current_date or x.odometer_km >= x.due_km - 500 then 'atencao' else 'em_dia' end), x.due_on nulls last, x.name
$$;

-- Called when the owner opens the app: one reminder per item a month, never at night.
create or replace function public.sync_reminders() returns void
language sql security definer set search_path = public, private as $$
  select private.notify((select auth.uid()), 'manutencao', m.id::text,
           case when extract(hour from now() at time zone 'America/Sao_Paulo') between 7 and 21 then now()
                else ((now() at time zone 'America/Sao_Paulo' + interval '2 hours')::date + time '07:00') at time zone 'America/Sao_Paulo' end,
           jsonb_build_object('plate', m.plate, 'service', m.name, 'status', m.status, 'due_on', m.due_on, 'due_km', m.due_km))
  from maintenance_status() m
  where m.status in ('atencao', 'atrasado')
    and not exists (select 1 from notifications n where n.user_id = (select auth.uid()) and n.kind = 'manutencao' and n.ref_id = m.id::text
                    and n.created_at > now() - interval '30 days' and n.data->>'status' = m.status)
$$;

-- ============================================================
-- 10. Sale report and transfer
-- ============================================================
-- Before this, a signed-in person could create a report link for any plate.
drop policy "owner manages share links" on share_links;
create policy "owner reads share links" on share_links for select to authenticated using (owner_id = (select auth.uid()));
update share_links s set revoked_at = now()
  where revoked_at is null and not exists (select 1 from vehicles v where v.plate = s.plate and v.owner_id = s.owner_id);

-- A new owner starts without the old public links.
create or replace function public.revoke_links_on_transfer() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.owner_id is distinct from old.owner_id then
    update share_links set revoked_at = now() where plate = new.plate and revoked_at is null;
  end if;
  return new;
end $$;
create trigger revoke_links_on_transfer after update of owner_id on vehicles
  for each row execute function public.revoke_links_on_transfer();

create or replace function public.share_report(p_plate text, p_show_values boolean default false)
returns text language plpgsql security definer set search_path = public as $$
declare v_token text; me uuid := (select auth.uid());
begin
  if not exists (select 1 from vehicles where plate = p_plate and owner_id = me) then raise exception 'Só o dono do carro compartilha o relatório.'; end if;
  select token into v_token from share_links where plate = p_plate and owner_id = me and revoked_at is null order by created_at desc limit 1;
  if v_token is null then
    v_token := replace(gen_random_uuid()::text, '-', '');
    insert into share_links (token, plate, owner_id, show_values) values (v_token, p_plate, me, coalesce(p_show_values, false));
  else
    update share_links set show_values = coalesce(p_show_values, false) where token = v_token;
  end if;
  return v_token;
end $$;
create or replace function public.revoke_report(p_plate text)
returns void language sql security definer set search_path = public as $$
  update share_links set revoked_at = now() where plate = p_plate and owner_id = (select auth.uid()) and revoked_at is null
$$;

create or replace function public.report_public(p_token text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'plate', v.plate, 'brand', v.brand, 'model', v.model, 'version', v.version, 'model_year', v.model_year, 'color', v.color,
    'odometer_km', v.odometer_km, 'show_values', l.show_values,
    'services', (select coalesce(jsonb_agg(jsonb_build_object('date', s.service_date, 'category', s.category, 'work_done', s.work_done, 'km', s.odometer_km,
        'photo', s.odometer_photo_path is not null, 'km_lower', s.odometer_note is not null, 'status', s.status, 'verified', s.invoice_status = 'verificada',
        'shop', coalesce(sh.trade_name, s.declared_shop_name),
        'value', case when l.show_values and s.owner_id = l.owner_id then s.labor_value + s.parts_value + s.detailing_value end) order by s.service_date desc, s.created_at desc), '[]')
      from services s left join shops sh on sh.id = s.shop_id where s.plate = v.plate and s.status <> 'contestado'))
  from share_links l join vehicles v on v.plate = l.plate and v.owner_id = l.owner_id
  where l.token = p_token and l.revoked_at is null
$$;

drop function public.request_transfer(text, text, transfer_reason, date, text);
create or replace function public.request_transfer(p_plate text, p_contact text, p_reason transfer_reason, p_date date, p_note text default null, p_crlv text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_start date; me uuid := (select auth.uid());
begin
  if not exists (select 1 from vehicles where plate = p_plate and owner_id = me) then
    raise exception 'Só o dono atual pode transferir este carro.';
  end if;
  if normalize_contact(coalesce(p_contact, '')) = '' or (p_contact !~ '@' and length(normalize_contact(p_contact)) < 10) then
    raise exception 'Informe o WhatsApp com DDD ou o email do novo dono.';
  end if;
  if exists (select 1 from auth.users u left join profiles p on p.id = u.id where u.id = me
             and normalize_contact(p_contact) in (lower(u.email), normalize_contact(p.phone), normalize_contact(p.whatsapp))) then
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
  if p_crlv is null or split_part(p_crlv, '/', 1) <> me::text
     or not exists (select 1 from storage.objects o where o.bucket_id = 'user-docs' and o.name = p_crlv) then
    raise exception 'Anexe o CRLV atualizado do carro.';
  end if;
  if exists (select 1 from vehicle_transfers where plate = p_plate and status = 'pendente') then
    raise exception 'Já existe uma transferência aguardando resposta para este carro.';
  end if;
  insert into vehicle_transfers (plate, from_owner, to_contact, reason, reason_note, transfer_date, crlv_path)
    values (p_plate, me, trim(p_contact), p_reason, nullif(trim(p_note), ''), p_date, p_crlv)
    returning id into v_id;
  return v_id;
end $$;

-- ============================================================
-- 11. My account: download and delete
-- ============================================================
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
    'mensagens_enviadas', (select coalesce(jsonb_agg(jsonb_build_object('texto', m.body, 'em', m.created_at)), '[]') from messages m where m.sender_id = me.id))
  from (select (select auth.uid()) id, my_shop_id() shop) me where me.id is not null
$$;

-- The plate keeps its history; the person's data leaves.
alter table shops alter column account_id drop not null;
alter table shops drop constraint shops_account_id_fkey;
alter table shops add constraint shops_account_id_fkey foreign key (account_id) references profiles on delete set null;
alter table appointments alter column created_by drop not null;
alter table appointments drop constraint appointments_created_by_fkey;
alter table appointments add constraint appointments_created_by_fkey foreign key (created_by) references profiles on delete set null;
alter table appointments drop constraint appointments_check1;      -- "owner or contact": the owner may have left
alter table appointment_events drop constraint appointment_events_by_user_fkey;
alter table appointment_events add constraint appointment_events_by_user_fkey foreign key (by_user) references profiles on delete set null;
alter table vehicle_transfers alter column from_owner drop not null;
alter table vehicle_transfers drop constraint vehicle_transfers_from_owner_fkey;
alter table vehicle_transfers add constraint vehicle_transfers_from_owner_fkey foreign key (from_owner) references profiles on delete set null;
alter table vehicle_transfers drop constraint vehicle_transfers_to_owner_fkey;
alter table vehicle_transfers add constraint vehicle_transfers_to_owner_fkey foreign key (to_owner) references profiles on delete set null;

create or replace function public.delete_my_account(p_confirm text)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := (select auth.uid()); v_shop uuid := my_shop_id();
begin
  if me is null then raise exception 'Entre na conta para continuar.'; end if;
  if p_confirm is distinct from 'EXCLUIR' then raise exception 'Digite EXCLUIR para confirmar.'; end if;
  if is_staff() then raise exception 'Contas da equipe são removidas pela administração.'; end if;
  update appointments set status = 'cancelado' where status in ('pedido', 'confirmado') and os_status is null and (owner_id = me or shop_id = v_shop);
  update vehicle_transfers set status = 'cancelada', decided_at = now() where from_owner = me and status = 'pendente';
  update vehicle_transfers set to_contact = '', reason_note = null, crlv_path = null where from_owner = me;
  update vehicle_ownerships set owner_name = null where owner_id = me;
  delete from crm_contacts where owner_id = me;
  if v_shop is not null then
    delete from vehicle_invites where shop_id = v_shop;
    update vehicle_links set status = 'removido', decided_at = now() where shop_id = v_shop and status in ('ativo', 'pendente', 'convite');
    delete from crm_contacts where shop_id = v_shop;
    delete from shop_media where shop_id = v_shop;
    update shops set status = 'suspensa', cnpj = 'excluida-' || id, legal_name = trade_name, state_registration = null, phone = '', email = '',
           cep = '', street = '', number = '', lat = null, lng = null, pix_key = null, about = null where id = v_shop;
  end if;
  delete from auth.users where id = me;    -- profile, messages, notifications and links go with it
end $$;

-- ============================================================
-- 12. Who may call what
-- ============================================================
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prorettype = 'trigger'::regtype loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
  end loop;
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.proname in ('shops_public', 'shop_reviews', 'rate_service', 'rate_after', 'owner_services', 'km_history', 'my_links', 'set_service_mechanic',
             'shop_day_slots', 'book_appointment', 'advance_os', 'save_checkin', 'my_appointments', 'shop_dashboard', 'shop_services', 'send_quote', 'answer_quote',
             'my_quotes', 'open_conversation', 'my_conversations', 'my_badges', 'shop_clients', 'start_maintenance', 'maintenance_status', 'sync_reminders', 'share_report',
             'revoke_report', 'request_transfer', 'export_my_data', 'delete_my_account') loop
    execute format('revoke execute on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.report_public(text) from public;
grant execute on function public.report_public(text) to anon, authenticated;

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

-- 016: what the customer wants from the shops, answered when the account is created and changed at any time.
--   wants_quote    -> receives the quote in the app, before the service. No: approves in person and the shop only records the service.
--   wants_tracking -> follows each step of the service. No: is told only when the car is ready.
-- null = not answered yet (older accounts and Google sign-in): works as "yes" until the person answers.

alter table profiles add column wants_quote boolean;
alter table profiles add column wants_tracking boolean;

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, kind, full_name, phone, wants_quote, wants_tracking)
  values (
    new.id,
    case when new.raw_user_meta_data->>'kind' = 'shop' then 'shop'::account_kind else 'owner'::account_kind end,
    nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
    nullif(trim(new.raw_user_meta_data->>'phone'), ''),
    -- anything other than a plain yes or no counts as not answered
    case new.raw_user_meta_data->>'wants_quote' when 'true' then true when 'false' then false end,
    case new.raw_user_meta_data->>'wants_tracking' when 'true' then true when 'false' then false end
  )
  on conflict (id) do nothing;
  return new;
end $$;

create or replace function public.appointment_notify() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_shop uuid := (select account_id from shops where id = new.shop_id); me uuid := (select auth.uid()); v_other uuid;
        v_tz text := private.shop_tz((select state::text from shops where id = new.shop_id));
begin
  v_other := case when me is not distinct from new.owner_id then v_shop else new.owner_id end;
  if tg_op = 'INSERT' then
    perform private.notify(v_other, case when me is not distinct from new.owner_id then 'agendamento_pedido' else 'agendamento_novo' end, new.id::text);
  else
    if new.status is distinct from old.status and new.status in ('confirmado', 'recusado', 'cancelado') and old.status in ('pedido', 'confirmado') then
      perform private.notify(v_other, 'agendamento_' || new.status, new.id::text);
    elsif new.starts_at is distinct from old.starts_at then
      perform private.notify(v_other, 'agendamento_mudou', new.id::text);
    end if;
    if new.os_status is distinct from old.os_status and new.os_status is not null then
      insert into appointment_events (appointment_id, os_status, by_user) values (new.id, new.os_status, me);
      -- a customer who does not follow the steps is told only that the car is ready
      if new.os_status = 'pronto' or coalesce((select wants_tracking from profiles where id = new.owner_id), true) then
        perform private.notify(new.owner_id, 'os_etapa', new.id::text);
      end if;
    end if;
  end if;
  -- reminder at 7 in the morning of the day
  if tg_op = 'INSERT' or new.status is distinct from old.status or new.starts_at is distinct from old.starts_at then
    delete from notifications where kind = 'agendamento_hoje' and ref_id = new.id::text and read_at is null;
    if new.status = 'confirmado' and new.starts_at > now() then
      perform private.notify(new.owner_id, 'agendamento_hoje', new.id::text,
        greatest(now(), ((new.starts_at at time zone v_tz)::date + time '07:00') at time zone v_tz));
    end if;
  end if;
  return new;
end $$;

create or replace function public.my_appointments(p_id uuid default null, p_from timestamptz default null)
returns setof jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', a.id, 'os_number', a.os_number, 'shop_id', a.shop_id, 'shop_name', sh.trade_name, 'address', concat_ws(', ', sh.street, sh.number, sh.district, sh.city),
    'plate', a.plate, 'brand', v.brand, 'model', v.model, 'service', a.service, 'starts_at', a.starts_at, 'ends_at', a.ends_at,
    'status', a.status, 'os_status', a.os_status, 'note', a.note, 'mechanic_id', a.mechanic_id, 'mechanic', m.name, 'ready_at', a.ready_at,
    'service_value', a.service_value, 'checklist', a.checklist, 'presence_confirmed_at', a.presence_confirmed_at,
    'client', case when a.shop_id = me.shop then coalesce(c.name, co.name, 'Cliente') end,
    'has_owner', a.owner_id is not null,
    'wants_quote', coalesce(p.wants_quote, true), 'wants_tracking', coalesce(p.wants_tracking, true),
    'conversation_id', (select k.id from conversations k where k.shop_id = a.shop_id and k.owner_id = a.owner_id),
    'events', (select coalesce(jsonb_agg(jsonb_build_object('os_status', e.os_status, 'at', e.at) order by e.id), '[]') from appointment_events e where e.appointment_id = a.id),
    'checkin', (select to_jsonb(k) from checkins k where k.appointment_id = a.id),
    'quotes', (select coalesce(jsonb_agg(jsonb_build_object('id', q.id, 'title', q.title, 'status', q.status, 'valid_until', q.valid_until) order by q.created_at), '[]') from quotes q where q.appointment_id = a.id))
  from (select (select auth.uid()) id, my_shop_id() shop) me
  join appointments a on a.owner_id = me.id or a.shop_id = me.shop
  join shops sh on sh.id = a.shop_id left join vehicles v on v.plate = a.plate left join mechanics m on m.id = a.mechanic_id
  left join profiles p on p.id = a.owner_id
  left join crm_contacts c on c.id = a.contact_id left join crm_contacts co on co.shop_id = a.shop_id and co.owner_id = a.owner_id
  where (p_id is null or a.id = p_id) and (p_from is null or a.starts_at >= p_from or (a.os_status is not null and a.os_status <> 'entregue' and a.status = 'confirmado'))
  order by a.starts_at limit 1000
$$;

create or replace function public.send_quote(p_plate text, p_appointment uuid, p_title text, p_note text, p_lead text, p_valid date, p_items jsonb)
returns uuid language plpgsql security definer set search_path = public, private as $$
declare v_shop uuid := private.pro_shop(); a appointments; v_owner uuid; v_plate text := p_plate; v_id uuid;
begin
  if p_appointment is not null then
    select * into a from appointments where id = p_appointment and shop_id = v_shop;
    if a.id is null or a.status <> 'confirmado' then raise exception 'Confirme o agendamento antes do orçamento.'; end if;
    v_owner := a.owner_id; v_plate := a.plate;
    if exists (select 1 from quotes where appointment_id = p_appointment and status = 'enviado' and valid_until >= current_date) then
      raise exception 'Já existe um orçamento esperando a resposta do dono.';
    end if;
  else
    select v.owner_id into v_owner from vehicles v join vehicle_links l on l.plate = v.plate
      where v.plate = p_plate and l.shop_id = v_shop and l.status = 'ativo';
  end if;
  if v_owner is null then raise exception 'O dono precisa estar no app e ter liberado o carro para receber o orçamento.'; end if;
  if exists (select 1 from profiles where id = v_owner and not wants_quote) then
    raise exception 'Este cliente prefere aprovar o orçamento pessoalmente. Combine com ele e registre o serviço.';
  end if;
  if coalesce(trim(p_title), '') = '' then raise exception 'Dê um nome para o orçamento.'; end if;
  if p_valid is null or p_valid < current_date or p_valid > current_date + 90 then raise exception 'A validade vai de hoje até 90 dias.'; end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) not between 1 and 60 then
    raise exception 'Inclua de 1 a 60 itens no orçamento.';
  end if;
  if exists (select 1 from jsonb_array_elements(p_items) i where coalesce(trim(i->>'description'), '') = '' or length(i->>'description') > 200
             or coalesce((i->>'value')::numeric, 0) <= 0 or i->>'kind' not in ('peca', 'mao', 'svc') or i->>'need' not in ('nec', 'rec')) then
    raise exception 'Preencha o nome e o valor de cada item.';
  end if;
  insert into quotes (shop_id, owner_id, plate, appointment_id, title, note, lead_time, valid_until)
    values (v_shop, v_owner, v_plate, p_appointment, left(trim(p_title), 120), left(nullif(trim(p_note), ''), 1000), left(nullif(trim(p_lead), ''), 80), p_valid)
    returning id into v_id;
  insert into quote_items (quote_id, description, kind, value, need)
    select v_id, trim(i->>'description'), i->>'kind', round((i->>'value')::numeric, 2), i->>'need' from jsonb_array_elements(p_items) i;
  if p_appointment is not null then update appointments set os_status = 'orcamento' where id = p_appointment; end if;
  perform private.notify(v_owner, 'orcamento', v_id::text);
  return v_id;
end $$;

-- The shop knows what the customer prefers before it writes a quote from the car's page.
create function public.car_wants_quote(p_plate text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(p.wants_quote, true) from vehicles v join vehicle_links l on l.plate = v.plate and l.shop_id = (select approved_shop_id()) and l.status = 'ativo'
    join profiles p on p.id = v.owner_id where v.plate = p_plate
$$;
revoke execute on function public.car_wants_quote(text) from public, anon;
grant execute on function public.car_wants_quote(text) to authenticated;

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
