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
 if v_trip.status not in ('in_progress', 'awaiting_finish_code')
    or v_trip.start_code_used_at is null then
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

create or replace function public.get_my_trip_codes(p_trip_id text) returns jsonb
language sql stable security definer set search_path=public as $$
 select jsonb_build_object('pin_code',c.pin_code,'code_expires_at',t.code_expires_at)
 from public.trip_codes c join public.trips t on t.id=c.trip_id
 where t.id=p_trip_id and t.passenger_id=auth.uid()
  and t.status in ('requested','accepted','arrived')
$$;

-- Las versiones anteriores también pasan al cobro cuando marcan el fin.
create or replace function public.request_finish_code(p_trip_id text)
returns boolean language sql security definer set search_path=public as $$
 select public.finish_trip_for_payment(p_trip_id)
$$;

update public.trips set status='payment_pending',
 finish_code_used_at=coalesce(finish_code_used_at,now()),
 code_expires_at=null
where status='awaiting_finish_code' and start_code_used_at is not null;

commit;
