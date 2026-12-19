-- Ejecutar una vez después de tariff_settings.sql.
begin;

alter table public.fare_settings
  add column if not exists holiday_dates date[] not null default '{}',
  alter column day_starts_at set default time '05:00',
  alter column night_starts_at set default time '00:00';

-- Feriados nacionales de fecha variable. Las fechas fijas se aplican abajo.
-- https://www.argentina.gob.ar/feriados
-- https://www.argentina.gob.ar/normativa/nacional/ley-27399-281835/texto
-- https://www.argentina.gob.ar/normativa/nacional/norma-430580/texto
-- 2027 sigue la ley vigente. Actualizar holiday_dates si se publica un traslado.
update public.fare_settings set
  day_amount = 3000,
  night_amount = 3500,
  day_starts_at = time '05:00',
  night_starts_at = time '00:00',
  holiday_dates = array[
    '2026-02-16', '2026-02-17', '2026-04-03', '2026-06-15',
    '2026-08-17', '2026-10-12', '2026-11-09', '2026-11-23',
    '2027-02-08', '2027-02-09', '2027-03-26', '2027-06-21',
    '2027-08-16', '2027-10-11', '2027-11-20'
  ]::date[],
  updated_at = now()
where id = 'current';

create or replace function public.apply_current_fare() returns trigger
language plpgsql security definer set search_path=public as $$
declare
  settings public.fare_settings;
  local_now timestamp := clock_timestamp() at time zone 'America/Argentina/Jujuy';
begin
  select * into strict settings from public.fare_settings where id = 'current';
  new.fare_amount := case
    when local_now::time < time '05:00'
      or extract(isodow from local_now) = 7
      -- Feriados nacionales fijos y feriados provinciales del 27/4 y 23/8.
      or to_char(local_now, 'MM-DD') in (
        '01-01', '03-24', '04-02', '04-27', '05-01', '05-25',
        '06-20', '07-09', '08-23', '12-08', '12-25'
      )
      or local_now::date = any(settings.holiday_dates)
    then settings.night_amount
    else settings.day_amount end;
  return new;
end $$;

commit;
