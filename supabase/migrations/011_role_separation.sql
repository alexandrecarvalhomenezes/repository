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
