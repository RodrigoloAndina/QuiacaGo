-- El viaje conserva únicamente el PIN de inicio visible. Al llegar al destino,
-- el conductor pasa directamente a la etapa de cobro, sin segundo código.
begin;

create or replace function public.finish_trip_for_payment(p_trip_id text)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_trip public.trips;
begin
 select * into v_trip from public.trips
 where id=p_trip_id and driver_id=auth.uid()::text for update;
 if v_trip.id is null then return false; end if;
 if v_trip.status='payment_pending' then return true; end if;
 if v_trip.status<>'in_progress' or v_trip.start_code_used_at is null then
  return false;
 end if;

 update public.trips set status='payment_pending',
  finish_code_used_at=coalesce(finish_code_used_at,now()),
  code_expires_at=null
 where id=p_trip_id;
 return true;
end $$;

revoke all on function public.finish_trip_for_payment(text) from public,anon;
grant execute on function public.finish_trip_for_payment(text) to authenticated;

commit;
