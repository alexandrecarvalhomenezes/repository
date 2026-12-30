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
