-- Aplica esta actualización en instalaciones existentes.
-- El alta administrativa dura como máximo 30 días y nunca supera el primer
-- vencimiento de licencia, seguro o VTV/RTO.
begin;

create or replace function public.review_driver(
 p_driver_id uuid,p_approved boolean,p_days integer default 30)
returns void language plpgsql security definer set search_path=public as $$
begin
 if not public.is_admin() then raise exception 'Acceso administrativo requerido'; end if;
 if not exists(select 1 from public.profiles where id=p_driver_id and role='driver') then
  raise exception 'El perfil no pertenece a un conductor';
 end if;
 if p_approved and (
   (select count(distinct document_type) from public.driver_documents
    where driver_id=p_driver_id and document_type in
      ('dni_front','dni_back','license','insurance','vtv')) < 5
   or exists(select 1 from public.driver_documents where driver_id=p_driver_id
     and document_type in ('license','insurance','vtv')
     and (expires_at is null or expires_at<current_date))
 ) then raise exception 'El legajo está incompleto o contiene documentos vencidos'; end if;

 update public.driver_documents
 set status=case when p_approved then 'approved' else 'rejected' end
 where driver_id=p_driver_id;

 update public.profiles set is_approved=p_approved,
  approved_until=case when p_approved then least(
   now()+(greatest(1,least(p_days,30))||' days')::interval,
   coalesce(
    (select min(expires_at)::timestamptz + interval '1 day'
     from public.driver_documents
     where driver_id=p_driver_id
       and document_type in ('license','insurance','vtv')),
    now()+interval '30 days'
   )
  ) else null end,
  suspension_reason=case when p_approved then null
   else 'Documentación rechazada por la administración municipal' end
 where id=p_driver_id;
end $$;

grant execute on function public.review_driver(uuid,boolean,integer)
 to authenticated;

commit;
