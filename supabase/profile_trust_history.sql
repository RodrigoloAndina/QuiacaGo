-- Mejoras de perfiles, privacidad, reseñas e historial. Idempotente.
begin;

alter table public.profiles
  add column if not exists vehicle_make text,
  add column if not exists vehicle_model text,
  add column if not exists vehicle_color text,
  add column if not exists vehicle_year integer,
  add column if not exists vehicle_photo_path text,
  add column if not exists whatsapp_contact_enabled boolean not null default false,
  add column if not exists share_phone_with_trip_partner boolean not null default false;
alter table public.profiles alter column share_phone_with_trip_partner set default false;

alter table public.trip_ratings add column if not exists comment_hidden boolean not null default false;

create table if not exists public.passenger_saved_places (
  id uuid primary key default gen_random_uuid(),
  passenger_id uuid not null references public.profiles(id) on delete cascade,
  label text not null check (char_length(label) between 1 and 40),
  address text not null check (char_length(address) between 1 and 300),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  created_at timestamptz not null default now()
);
alter table public.passenger_saved_places enable row level security;
drop policy if exists passenger_saved_places_self on public.passenger_saved_places;
create policy passenger_saved_places_self on public.passenger_saved_places for all to authenticated
  using (passenger_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='passenger'))
  with check (passenger_id=auth.uid() and exists(select 1 from public.profiles p where p.id=auth.uid() and p.role='passenger'));
grant select,insert,update,delete on public.passenger_saved_places to authenticated;

create table if not exists public.trip_rating_reports (
  id uuid primary key default gen_random_uuid(),
  rating_id uuid not null references public.trip_ratings(id) on delete cascade,
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (reason in ('personal_data','abuse','spam','other')),
  details text check (char_length(details)<=500),
  status text not null default 'open' check (status in ('open','reviewed','dismissed')),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  unique(rating_id,reporter_id)
);
alter table public.trip_rating_reports enable row level security;
drop policy if exists trip_rating_reports_admin_read on public.trip_rating_reports;
create policy trip_rating_reports_admin_read on public.trip_rating_reports for select to authenticated using(public.is_admin());
revoke all on public.trip_rating_reports from anon,authenticated;

-- Las solicitudes abiertas no revelan teléfonos a todos los choferes que reciben oferta.
create or replace function public.protect_trip_contact_sharing() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if tg_op='INSERT' then new.passenger_phone := ''; end if;
  if tg_op='UPDATE' and new.status='accepted' and old.status is distinct from 'accepted' then
    select case when p.share_phone_with_trip_partner then p.phone else null end
      into new.passenger_phone from public.profiles p where p.id=new.passenger_id;
  end if;
  return new;
end $$;
drop trigger if exists protect_trip_contact_sharing on public.trips;
create trigger protect_trip_contact_sharing before insert or update of status on public.trips
  for each row execute function public.protect_trip_contact_sharing();
update public.trips set passenger_phone='' where status='requested' and coalesce(passenger_phone,'')<>'';

create or replace function public.get_trip_contact_preferences(p_trip_id text)
returns jsonb language sql stable security definer set search_path=public as $$
  select case
    when t.passenger_id=auth.uid() and t.driver_id is not null then jsonb_build_object(
      'phone',case when d.share_phone_with_trip_partner then d.phone else null end,
      'whatsapp_enabled',d.whatsapp_contact_enabled)
    when t.driver_id=auth.uid()::text and t.status in ('accepted','arrived','in_progress','awaiting_finish_code','payment_pending') then jsonb_build_object(
      'phone',case when p.share_phone_with_trip_partner then p.phone else null end,
      'whatsapp_enabled',p.whatsapp_contact_enabled)
    else null end
  from public.trips t
  join public.profiles p on p.id=t.passenger_id
  left join public.profiles d on d.id::text=t.driver_id
  where t.id=p_trip_id and t.status in ('accepted','arrived','in_progress','awaiting_finish_code','payment_pending')
$$;

create or replace function public.update_my_passenger_profile(
  p_full_name text,p_phone text,p_share_phone boolean,p_whatsapp_enabled boolean
) returns jsonb language plpgsql security definer set search_path=public as $$
declare result public.profiles;
begin
  if auth.uid() is null then raise exception 'Iniciá sesión nuevamente'; end if;
  if length(btrim(coalesce(p_full_name,''))) not between 3 and 120 then raise exception 'Nombre inválido'; end if;
  if length(regexp_replace(coalesce(p_phone,''),'[^0-9]','','g')) not between 8 and 15 then raise exception 'Teléfono inválido'; end if;
  update public.profiles set full_name=btrim(p_full_name),name=btrim(p_full_name),phone=btrim(p_phone),
    share_phone_with_trip_partner=coalesce(p_share_phone,false),
    whatsapp_contact_enabled=coalesce(p_whatsapp_enabled,false)
    where id=auth.uid() and role='passenger' returning * into result;
  if result.id is null then raise exception 'No se encontró el perfil de pasajero'; end if;
  return jsonb_build_object('id',result.id,'full_name',result.full_name,'phone',result.phone,
    'share_phone_with_trip_partner',result.share_phone_with_trip_partner,
    'whatsapp_contact_enabled',result.whatsapp_contact_enabled);
end $$;

create or replace function public.update_my_driver_vehicle(
 p_make text,p_model text,p_color text,p_year integer,p_plate text,p_taxi_number text,p_photo_path text,p_share_phone boolean,p_whatsapp_enabled boolean
) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_id uuid:=auth.uid(); v_row public.profiles;
begin
 if v_id is null or not exists(select 1 from public.profiles where id=v_id and role='driver') then raise exception 'Perfil de chofer no válido'; end if;
 if length(btrim(coalesce(p_make,''))) not between 2 and 40 or length(btrim(coalesce(p_model,''))) not between 1 and 50 then raise exception 'Completá marca y modelo'; end if;
 if p_year is not null and p_year not between 1980 and extract(year from now())::int+1 then raise exception 'Año inválido'; end if;
 if p_photo_path is not null and (split_part(p_photo_path,'/',1)<>v_id::text or p_photo_path like '%..%') then raise exception 'Foto no autorizada'; end if;
 update public.profiles set vehicle_make=btrim(p_make),vehicle_model=btrim(p_model),vehicle_color=nullif(btrim(p_color),''),vehicle_year=p_year,
   vehicle_info=concat_ws(' ',btrim(p_make),btrim(p_model),nullif(btrim(p_color),''),p_year::text),plate=upper(btrim(p_plate)),
   taxi_number=btrim(p_taxi_number),vehicle_photo_path=coalesce(p_photo_path,vehicle_photo_path),
   share_phone_with_trip_partner=coalesce(p_share_phone,false),whatsapp_contact_enabled=coalesce(p_whatsapp_enabled,false)
   where id=v_id returning * into v_row;
 return jsonb_build_object('vehicle_make',v_row.vehicle_make,'vehicle_model',v_row.vehicle_model,'vehicle_color',v_row.vehicle_color,'vehicle_year',v_row.vehicle_year,'vehicle_photo_path',v_row.vehicle_photo_path,'vehicle_info',v_row.vehicle_info,'plate',v_row.plate,'taxi_number',v_row.taxi_number,'is_approved',v_row.is_approved);
end $$;

create or replace function public.get_my_driver_rating_summary()
returns jsonb language sql stable security definer set search_path=public as $$
 select jsonb_build_object('average_rating',round(avg(r.rating),1),'rating_count',count(r.id))
 from public.trip_ratings r join public.trips t on t.id=r.trip_id and t.status='completed'
 where r.driver_id=auth.uid()::text
$$;

create or replace function public.report_trip_rating_comment(p_rating_id uuid,p_reason text,p_details text default null)
returns void language plpgsql security definer set search_path=public as $$
declare v_rating public.trip_ratings;
begin
 select r.* into v_rating from public.trip_ratings r join public.trips t on t.id=r.trip_id
 where r.id=p_rating_id and r.passenger_id<>auth.uid() and t.status='completed' and exists(
   select 1 from public.trips own where own.passenger_id=auth.uid() and own.driver_id=t.driver_id
     and own.status in ('accepted','arrived','in_progress','awaiting_finish_code','payment_pending','completed')
 );
 if v_rating.id is null then raise exception 'La reseña no está disponible'; end if;
 if p_reason not in ('personal_data','abuse','spam','other') then raise exception 'Motivo inválido'; end if;
 insert into public.trip_rating_reports(rating_id,reporter_id,reason,details)
 values(p_rating_id,auth.uid(),p_reason,left(nullif(btrim(p_details),''),500)) on conflict(rating_id,reporter_id) do nothing;
end $$;

create or replace function public.admin_list_trip_rating_reports()
returns table(id uuid,rating_id uuid,reason text,details text,status text,created_at timestamptz,comment text,rating integer,driver_id text)
language sql stable security definer set search_path=public as $$
 select q.id,q.rating_id,q.reason,q.details,q.status,q.created_at,r.comment,r.rating,r.driver_id
 from public.trip_rating_reports q join public.trip_ratings r on r.id=q.rating_id
 where public.is_admin() order by q.created_at asc limit 200
$$;
create or replace function public.admin_review_trip_rating_report(p_report_id uuid,p_action text)
returns void language plpgsql security definer set search_path=public as $$
declare v_rating uuid;
begin
 if not public.is_admin() then raise exception 'Acceso administrativo requerido'; end if;
 if p_action not in ('hide','dismiss') then raise exception 'Acción inválida'; end if;
 update public.trip_rating_reports set status=case when p_action='hide' then 'reviewed' else 'dismissed' end,
   reviewed_by=auth.uid(),reviewed_at=now() where id=p_report_id returning rating_id into v_rating;
 if p_action='hide' and v_rating is not null then update public.trip_ratings set comment_hidden=true where id=v_rating; end if;
end $$;

-- Bucket privado. Las fotos se sirven firmadas desde el perfil de un viaje aceptado.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('driver-vehicle-photos','driver-vehicle-photos',false,5242880,array['image/jpeg','image/png','image/webp'])
 on conflict(id) do update set public=false,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp'];
drop policy if exists vehicle_photo_owner_insert on storage.objects;
create policy vehicle_photo_owner_insert on storage.objects for insert to authenticated
 with check(bucket_id='driver-vehicle-photos' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists vehicle_photo_owner_update on storage.objects;
create policy vehicle_photo_owner_update on storage.objects for update to authenticated
 using(bucket_id='driver-vehicle-photos' and (storage.foldername(name))[1]=auth.uid()::text)
 with check(bucket_id='driver-vehicle-photos' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists vehicle_photo_owner_delete on storage.objects;
create policy vehicle_photo_owner_delete on storage.objects for delete to authenticated
 using(bucket_id='driver-vehicle-photos' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists vehicle_photo_trip_read on storage.objects;
create policy vehicle_photo_trip_read on storage.objects for select to authenticated using(
 bucket_id='driver-vehicle-photos' and (
  (storage.foldername(name))[1]=auth.uid()::text or public.is_admin() or exists(
   select 1 from public.trips t join public.profiles p on p.id::text=t.driver_id
   where t.passenger_id=auth.uid() and p.vehicle_photo_path=storage.objects.name
     and t.status in ('accepted','arrived','in_progress','awaiting_finish_code','payment_pending','completed')
  )
 ));

-- El cambio de cualquier dato del taxi vuelve a enviar el perfil a revisión.
create or replace function public.mark_driver_pending_on_vehicle_change() returns trigger
language plpgsql security definer set search_path=public as $$
begin
 if new.role='driver' and not public.is_admin() and (
  new.vehicle_info is distinct from old.vehicle_info or new.plate is distinct from old.plate or new.taxi_number is distinct from old.taxi_number or
  new.vehicle_make is distinct from old.vehicle_make or new.vehicle_model is distinct from old.vehicle_model or
  new.vehicle_color is distinct from old.vehicle_color or new.vehicle_year is distinct from old.vehicle_year or new.vehicle_photo_path is distinct from old.vehicle_photo_path
 ) then
  new.is_approved:=false; new.approved_until:=null; new.suspension_reason:='Datos del vehículo pendientes de revisión';
 end if;
 return new;
end $$;
drop trigger if exists driver_vehicle_changed on public.profiles;
drop trigger if exists driver_vehicle_profile_changed on public.profiles;
create trigger driver_vehicle_changed before update on public.profiles for each row execute function public.mark_driver_pending_on_vehicle_change();

revoke all on function public.update_my_passenger_profile(text,text,boolean,boolean),public.update_my_driver_vehicle(text,text,text,integer,text,text,text,boolean,boolean),public.get_trip_contact_preferences(text),public.get_my_driver_rating_summary(),public.report_trip_rating_comment(uuid,text,text),public.admin_list_trip_rating_reports(),public.admin_review_trip_rating_report(uuid,text) from public,anon;
grant execute on function public.update_my_passenger_profile(text,text,boolean,boolean),public.update_my_driver_vehicle(text,text,text,integer,text,text,text,boolean,boolean),public.get_trip_contact_preferences(text),public.get_my_driver_rating_summary(),public.report_trip_rating_comment(uuid,text,text),public.admin_list_trip_rating_reports(),public.admin_review_trip_rating_report(uuid,text) to authenticated;

commit;
