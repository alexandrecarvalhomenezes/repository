-- O Meu Mecânico — vehicle coverage: insurance (seguro) and vehicle-protection associations
-- and cooperatives (proteção veicular). Step 1: the owner registers the coverage and uploads the
-- document; the staff verifies it in the Supabase dashboard (no staff screens yet).
-- Run once in the Supabase SQL Editor (also appended to supabase/schema.sql).
--
-- Decisions approved by the product owner on 2026-12-09:
--   * Seals: "Segurado" (insurance) and "Protegido por associação" (protection association).
--   * Insurance has an end date. An association covers while the monthly fee is paid, so it is
--     shown as "confirmed in <month>" from the monthly payment proofs.
--   * The public sale report shows the insurer/association name and the dates (never the policy
--     number, the documents or the price).
--   * Coverage belongs to the car's history: after a transfer the new owner sees past coverage
--     (name and dates only), but not the previous owner's documents or policy numbers.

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

-- ---------- fix: let the Supabase dashboard (staff work) bypass the account guards from 002 ----------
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
