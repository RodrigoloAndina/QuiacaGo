-- Catálogo compartido de puntos PUBLICOS para reducir consultas a Google.
-- No cargar domicilios particulares ni datos derivados de viajes privados.
begin;

create table if not exists public.public_location_catalog (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 2 and 120),
  address text not null check (char_length(btrim(address)) between 3 and 300),
  aliases text[] not null default '{}',
  category text not null default 'public_place' check (category in (
    'public_place','health','education','transport','commerce','neighborhood',
    'tourism','government','other'
  )),
  latitude double precision not null check (latitude between -24.8 and -21.6),
  longitude double precision not null check (longitude between -67.5 and -63.7),
  priority integer not null default 0 check (priority between 0 and 1000),
  enabled boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (name, latitude, longitude)
);

create index if not exists public_location_catalog_enabled_priority_idx
  on public.public_location_catalog(enabled, priority desc);

alter table public.public_location_catalog enable row level security;
drop policy if exists public_location_catalog_read on public.public_location_catalog;
create policy public_location_catalog_read on public.public_location_catalog
  for select to authenticated using (enabled=true);
drop policy if exists public_location_catalog_admin_write on public.public_location_catalog;
create policy public_location_catalog_admin_write on public.public_location_catalog
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

grant select on public.public_location_catalog to authenticated;
grant insert,update,delete on public.public_location_catalog to authenticated;

insert into public.public_location_catalog
  (name,address,aliases,category,latitude,longitude,priority)
values
  ('Hospital Dr. Jorge Uro','La Quiaca, Jujuy',
   array['hospital','jorge uro','hospital la quiaca'],'health',
   -22.1103984,-65.5977078,200)
on conflict (name,latitude,longitude) do update set
  address=excluded.address,
  aliases=excluded.aliases,
  category=excluded.category,
  priority=excluded.priority,
  enabled=true,
  updated_at=now();

commit;

-- Ejemplo para cargar desde el SQL Editor después de verificar coordenadas:
-- insert into public.public_location_catalog
--   (name,address,aliases,category,latitude,longitude,priority)
-- values
--   ('NOMBRE PUBLICO','DIRECCION VERIFICADA',array['alias'],
--    'public_place',-22.000000,-65.000000,100);
