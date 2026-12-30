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
