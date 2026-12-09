-- O Meu Mecânico — vehicle ownership history and transfers (sale, donation, trade, inheritance).
-- Run once in the Supabase SQL Editor (also appended to supabase/schema.sql).
--
-- Decisions approved by the product owner on 2026-12-09:
--   * The database keeps everything (full names, reasons, notes, dates).
--   * The current owner sees previous owners as first name + last initial ("Ana S.").
--   * The public sale report shows only the number of owners, the dates and the reason
--     category (venda / doação / troca / herança / outro), never names or the free-text note.
--   * After a transfer the previous owner loses all access to the car and its history.
--   * Shops that had access must be approved again by the new owner.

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
