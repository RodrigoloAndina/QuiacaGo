-- Permite que el pasajero comparta su posición únicamente mientras el taxi
-- todavía está yendo al punto de recogida. El conductor asignado recibe los
-- cambios mediante el stream Realtime existente de trips.
begin;

create or replace function public.update_passenger_pickup_location(
  p_trip_id text,
  p_latitude double precision,
  p_longitude double precision
) returns boolean
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    return false;
  end if;
  if p_latitude is null or p_longitude is null
     or not (p_latitude between -90 and 90)
     or not (p_longitude between -180 and 180) then
    raise exception 'Ubicación inválida';
  end if;

  update public.trips
     set pickup_lat = p_latitude,
         pickup_lng = p_longitude,
         pickup_address = 'Ubicación actual'
   where id = p_trip_id
     and passenger_id = auth.uid()
     and status in ('requested', 'accepted');

  return found;
end;
$$;

revoke all on function public.update_passenger_pickup_location(
  text, double precision, double precision
) from public;
grant execute on function public.update_passenger_pickup_location(
  text, double precision, double precision
) to authenticated;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'trips'
  ) then
    alter publication supabase_realtime add table public.trips;
  end if;
end $$;

commit;
