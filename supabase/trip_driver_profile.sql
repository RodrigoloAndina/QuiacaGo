-- Perfil del chofer visible únicamente para el pasajero de un viaje aceptado.
begin;

create or replace function public.get_trip_driver_profile(p_trip_id text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'name', coalesce(nullif(btrim(p.full_name), ''), 'Chofer'),
    'vehicle', coalesce(nullif(btrim(t.vehicle_info), ''), p.vehicle_info),
    'vehicle_make', p.vehicle_make,
    'vehicle_model', p.vehicle_model,
    'vehicle_color', p.vehicle_color,
    'vehicle_year', p.vehicle_year,
    'vehicle_photo_path', p.vehicle_photo_path,
    'plate', nullif(btrim(p.plate), ''),
    'taxi_number', nullif(btrim(p.taxi_number), ''),
    'average_rating', stats.average_rating,
    'rating_count', stats.rating_count,
    'comments', coalesce(recent.comments, '[]'::jsonb)
  )
  from public.trips as t
  join public.profiles as p on p.id::text = t.driver_id and p.role = 'driver'
  cross join lateral (
    select round(avg(r.rating), 1) as average_rating, count(*) as rating_count
    from public.trip_ratings as r
    join public.trips as reviewed on reviewed.id = r.trip_id
      and reviewed.driver_id = t.driver_id and reviewed.status = 'completed'
    where r.driver_id = t.driver_id
  ) as stats
  cross join lateral (
    select jsonb_agg(jsonb_build_object('id', c.id, 'rating', c.rating, 'comment', c.comment)
                    order by c.created_at desc, c.id desc) as comments
    from (
      select r.id, r.rating, r.comment, r.created_at
      from public.trip_ratings as r
      join public.trips as reviewed on reviewed.id = r.trip_id
        and reviewed.driver_id = t.driver_id and reviewed.status = 'completed'
      where r.driver_id = t.driver_id and nullif(btrim(r.comment), '') is not null
        and not r.comment_hidden
        and r.comment !~* '[[:alnum:]_.%+-]+@[[:alnum:].-]+[.][[:alpha:]]{2,}'
        and r.comment !~ '([0-9][(). +–-]*){7,}'
      order by r.created_at desc, r.id desc
      limit 3
    ) as c
  ) as recent
  where t.id = p_trip_id
    and t.passenger_id = auth.uid()
    and t.accepted_at is not null
    and t.status in ('accepted', 'arrived', 'in_progress',
                     'awaiting_finish_code', 'payment_pending', 'completed');
$$;

revoke all on function public.get_trip_driver_profile(text) from public, anon;
grant execute on function public.get_trip_driver_profile(text) to authenticated;

commit;
