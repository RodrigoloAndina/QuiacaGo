-- Aplicar después de production_functionality.sql y registration_flow.sql.
begin;

-- current_date debe coincidir con el día civil de Jujuy también en sesiones UTC.
alter function public.refresh_driver_compliance(uuid,boolean)
  set timezone to 'America/Argentina/Jujuy';

create or replace function public.driver_is_operational(p_driver_id uuid)
returns boolean language sql stable security definer set search_path=public
set timezone='America/Argentina/Jujuy' as $$
  select exists(
    select 1 from public.profiles p
    where p.id=p_driver_id and p.role='driver' and p.is_approved
      and p.deletion_requested_at is null
      and p.approved_until>now()
      and (p.account_suspended_until is null or p.account_suspended_until<=now())
      and (p.licencia_expiration is null or p.licencia_expiration>=current_date)
      and (p.seguro_expiration is null or p.seguro_expiration>=current_date)
      and (p.vtv_expiration is null or p.vtv_expiration>=current_date)
      and 5=(select count(distinct d.document_type) from public.driver_documents d
        where d.driver_id=p.id and d.status='approved'
          and nullif(trim(d.storage_path),'') is not null
          and (d.document_type in ('dni_front','dni_back')
            or (d.document_type in ('license','insurance','vtv') and d.expires_at>=current_date)))
  )
$$;

create or replace function public.review_driver(
 p_driver_id uuid,p_approved boolean,p_days integer default 30)
returns void language plpgsql security definer set search_path=public
set timezone='America/Argentina/Jujuy' as $$
declare
  v_expiry date;
  v_profile public.profiles%rowtype;
begin
 if public.is_admin() is not true then raise exception 'Acceso administrativo requerido'; end if;
 select * into v_profile from public.profiles where id=p_driver_id and role='driver' for update;
 if not found then raise exception 'Conductor inexistente'; end if;
 if p_approved is false then
   update public.profiles set is_approved=false, approved_until=null,
     suspension_reason='Baja administrativa', updated_at=now() where id=p_driver_id;
   return;
 end if;
 if p_approved is null or p_days is null or p_days<1 then raise exception 'Revisión inválida'; end if;
 if v_profile.account_suspended_until>now() or v_profile.deletion_requested_at is not null then
   raise exception 'La cuenta está suspendida o en proceso de eliminación';
 end if;
 if v_profile.phone_verified_at is null and exists(select 1 from public.system_settings
   where key='require_driver_phone_verification' and boolean_value) then
   raise exception 'Falta verificar el teléfono';
 end if;
 perform 1 from public.driver_documents where driver_id=p_driver_id for update;
 if (select count(distinct document_type) from public.driver_documents
     where driver_id=p_driver_id and status in ('pending','approved')
       and nullif(trim(storage_path),'') is not null
       and (document_type in ('dni_front','dni_back')
         or (document_type in ('license','insurance','vtv') and expires_at>=current_date)))<>5
 then raise exception 'Revisá los cinco archivos, las observaciones y los vencimientos'; end if;

 select least(min(expires_at),v_profile.licencia_expiration,v_profile.seguro_expiration,
              v_profile.vtv_expiration) into v_expiry
 from public.driver_documents where driver_id=p_driver_id
 and document_type in ('license','insurance','vtv');
 if v_expiry<current_date then raise exception 'Hay fechas vencidas en el perfil'; end if;

 update public.driver_documents set status='approved'
 where driver_id=p_driver_id and status='pending'
 and document_type in ('dni_front','dni_back','license','insurance','vtv');
 update public.profiles set is_approved=true, suspension_reason=null, updated_at=now(),
   approved_until=least(now()+make_interval(days=>least(p_days,30)),(v_expiry+1)::timestamptz)
 where id=p_driver_id;
 if not public.driver_is_operational(p_driver_id) then raise exception 'Legajo no habilitado'; end if;
end $$;

-- El listado y la app usan exactamente el mismo control de acceso.
create or replace function public.admin_driver_directory()
returns setof jsonb language plpgsql stable security definer set search_path=public as $$
begin
 if public.is_admin() is not true then raise exception 'Acceso administrativo requerido'; end if;
 return query select to_jsonb(r) from (
   select p.id,p.full_name,p.name,p.email,p.phone,p.vehicle_info,p.plate,p.taxi_number,
     p.is_approved,p.approved_until,p.account_suspended_until,p.account_suspension_reason,
     p.suspension_reason,p.licencia_expiration,p.seguro_expiration,p.vtv_expiration,
     p.deletion_requested_at, public.driver_is_operational(p.id) operational,
     (select jsonb_agg(jsonb_build_object('document_type',d.document_type,
       'status',d.status,'expires_at',d.expires_at))
      from public.driver_documents d where d.driver_id=p.id) documents
   from public.profiles p where p.role='driver' order by p.full_name,p.id
 ) r;
end $$;

revoke all on function public.admin_driver_directory(),public.review_driver(uuid,boolean,integer)
 from public,anon;
grant execute on function public.admin_driver_directory(),public.review_driver(uuid,boolean,integer)
 to authenticated;
commit;
