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
