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
