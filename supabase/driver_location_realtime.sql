-- Apply after production_hardening.sql. Retain the existing location RLS policies.
begin;

do $$
begin
  if not (select relrowsecurity from pg_class where oid='public.driver_locations'::regclass)
    or not exists (select 1 from pg_policies
      where schemaname='public' and tablename='driver_locations' and policyname='locations_read_scoped')
    or exists (select 1 from pg_policies
      where schemaname='public' and tablename='driver_locations'
        and cmd in ('SELECT','ALL')
        and policyname not in ('locations_read_scoped','locations_driver_write')) then
    raise exception 'Apply the production driver location restrictions before enabling Realtime';
  end if;

  if not exists (select 1 from pg_publication_tables
      where pubname='supabase_realtime' and schemaname='public' and tablename='driver_locations') then
    alter publication supabase_realtime add table public.driver_locations;
  end if;
end $$;

commit;
