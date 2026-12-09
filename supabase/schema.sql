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
  select id from shops where account_id = auth.uid()
$$;

create or replace function is_staff() returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and kind = 'staff')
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

-- Public ranking (bayesian average, prior 4.2 with weight 20, plus invoice and reply bonuses)
create or replace view shop_ranking as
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

create policy "own profile" on profiles for all using (id = auth.uid()) with check (id = auth.uid());

create policy "approved shops are public" on shops for select using (status = 'aprovada' or account_id = auth.uid() or is_staff());
create policy "shop edits itself" on shops for update using (account_id = auth.uid());
create policy "shop registers itself" on shops for insert with check (account_id = auth.uid());
create policy "staff manages shops" on shops for update using (is_staff());

create policy "media is public" on shop_media for select using (true);
create policy "shop manages its media" on shop_media for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

create policy "owner sees own vehicles" on vehicles for select using (owner_id = auth.uid() or shop_has_access(plate) or is_staff());
create policy "owner adds vehicles" on vehicles for insert with check (owner_id = auth.uid());
create policy "owner edits vehicles" on vehicles for update using (owner_id = auth.uid());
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
  using (plate in (select plate from vehicles where owner_id = auth.uid()) or shop_id = my_shop_id());
create policy "shop requests link" on vehicle_links for insert
  with check (shop_id = my_shop_id() and status in ('pendente','convite'));
create policy "owner decides link" on vehicle_links for update
  using (plate in (select plate from vehicles where owner_id = auth.uid()));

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
  using (plate in (select plate from vehicles where owner_id = auth.uid()) or shop_id = my_shop_id() or is_staff());
create policy "shop creates service on linked car" on services for insert
  with check (shop_id = my_shop_id() and shop_has_access(plate) and status = 'aguardando');
create policy "owner confirms or contests" on services for update
  using (plate in (select plate from vehicles where owner_id = auth.uid()));
create policy "shop uploads invoice" on services for update using (shop_id = my_shop_id());
create policy "staff decides invoice" on services for update using (is_staff());

create policy "parts follow service" on service_parts for select
  using (service_id in (select id from services) or service_id in (select id from shop_vehicle_history));
create policy "shop adds parts" on service_parts for insert
  with check (service_id in (select id from services where shop_id = my_shop_id() and status = 'aguardando'));

create policy "ratings are public" on ratings for select using (true);
create policy "owner rates" on ratings for insert
  with check (service_id in (select s.id from services s join vehicles v on v.plate = s.plate where v.owner_id = auth.uid()));
create policy "owner updates rating" on ratings for update
  using (service_id in (select s.id from services s join vehicles v on v.plate = s.plate where v.owner_id = auth.uid()));
create policy "shop replies" on ratings for update
  using (service_id in (select id from services where shop_id = my_shop_id()));

create policy "odometer follows vehicle" on odometer_readings for select
  using (plate in (select plate from vehicles where owner_id = auth.uid()) or shop_has_access(plate) or is_staff());
-- no insert policy: readings are only written by the service trigger

create policy "own notifications" on notifications for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- TODO before production: move status changes (confirm, invoice decision, link decision) into
-- security definer functions so each role can only change its own columns.

alter table services add constraint km_required_outside_detailing
  check (odometer_km is not null or category = 'estetica');

-- ============================================================
-- Chat, agenda e CRM
-- ============================================================
create extension if not exists btree_gist;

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
  select exists (select 1 from conversations where id = c and (owner_id = auth.uid() or shop_id = my_shop_id()))
$$;

alter table mechanics enable row level security;
alter table conversations enable row level security;
alter table messages enable row level security;
alter table crm_contacts enable row level security;
alter table appointments enable row level security;

create policy "mechanic names are public" on mechanics for select using (true);
create policy "shop manages mechanics" on mechanics for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

create policy "participants see conversation" on conversations for select using (owner_id = auth.uid() or shop_id = my_shop_id());
create policy "owner opens conversation" on conversations for insert with check (owner_id = auth.uid());

create policy "participants read messages" on messages for select using (in_conversation(conversation_id));
create policy "participants send messages" on messages for insert with check (sender_id = auth.uid() and in_conversation(conversation_id));
create policy "participants mark read" on messages for update using (in_conversation(conversation_id) and sender_id <> auth.uid());

create policy "crm is private to the shop" on crm_contacts for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

create policy "owner sees own bookings" on appointments for select using (owner_id = auth.uid());
create policy "owner requests booking" on appointments for insert with check (owner_id = auth.uid());
create policy "owner cancels booking" on appointments for update using (owner_id = auth.uid());
create policy "shop manages agenda" on appointments for all using (shop_id = my_shop_id()) with check (shop_id = my_shop_id());

-- Busy slots without names, so the owner's booking screen can grey out taken hours.
create or replace function shop_busy_slots(p_shop uuid, p_from timestamptz, p_to timestamptz)
returns table (starts_at timestamptz, ends_at timestamptz, mechanic_id uuid)
language sql stable security definer set search_path = public as $$
  select starts_at, ends_at, mechanic_id from appointments
  where shop_id = p_shop and status in ('pedido', 'confirmado') and starts_at < p_to and ends_at > p_from
$$;
