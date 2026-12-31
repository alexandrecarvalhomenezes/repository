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
