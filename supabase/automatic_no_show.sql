-- Cancela automáticamente un viaje si el pasajero no inicia el recorrido
-- dentro de los 10 minutos posteriores a la llegada del conductor.
begin;

create or replace function public.cancel_arrived_trip_after_wait(p_trip_id text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_trip public.trips%rowtype;
begin
 if auth.uid() is null then raise exception 'Sesión vencida'; end if;
 select * into v_trip from public.trips where id::text=p_trip_id for update;
 if v_trip.id is null or v_trip.driver_id::text<>auth.uid()::text then
  raise exception 'El viaje no pertenece al conductor';
 end if;
 if v_trip.status::text<>'arrived' then
  return jsonb_build_object('success',false,'outcome','unchanged',
   'message','El viaje ya cambió de estado.');
 end if;
 if now()<coalesce(v_trip.arrived_at,v_trip.accepted_at,now())+interval '10 minutes' then
  return jsonb_build_object('success',false,'outcome','waiting',
   'message','Todavía no transcurrieron 10 minutos.');
 end if;

 update public.trips set status='cancelled',
  cancellation_reason='passenger_no_show_automatic',cancelled_at=now(),
  cancelled_by=auth.uid(),offered_driver_id=null,
  offer_started_at=null,offer_expires_at=null
 where id=v_trip.id;

 insert into public.trip_cancellation_events(
  trip_id,actor_id,actor_role,affected_user_id,previous_status,outcome,
  reason_code,reason_detail)
 values(v_trip.id::text,auth.uid(),'driver',v_trip.passenger_id,'arrived',
  'no_show','passenger_no_show','Cancelación automática tras 10 minutos');

 return jsonb_build_object('success',true,'outcome','no_show',
  'message','El viaje fue cancelado automáticamente por pasajero ausente.');
end $$;

revoke all on function public.cancel_arrived_trip_after_wait(text)
 from public,anon;
grant execute on function public.cancel_arrived_trip_after_wait(text)
 to authenticated;

commit;
