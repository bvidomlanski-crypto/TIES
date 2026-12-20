-- TIES – access for the web app through the Neon Data API (run after schema.sql + seed_mock_threats.sql)
-- Requires: Neon Auth + Data API enabled on the branch (creates role `authenticated` and auth.uid()).
-- Model (user's decision): open sign-up, all signed-in users are equal.
-- Nothing is granted to `anonymous`: without a valid login JWT the API returns nothing.
-- Re-runnable.

set search_path = ties, public;

-- Who wrote each report / ran each debrief
alter table field_reports add column if not exists reported_by uuid default auth.uid();
alter table debriefs alter column run_by set default auth.uid();

grant usage on schema ties to authenticated;
grant select on all tables in schema ties to authenticated;            -- tables + views
grant insert on field_reports, report_threats, sync_batches, debriefs, trust_updates to authenticated;
grant update (processed_at, debrief_id) on field_reports to authenticated;
grant update (alpha, beta, updated_at) on source_types, indicators to authenticated;
grant usage, select on all sequences in schema ties to authenticated;

-- Row-Level Security on every table (views run as their owner)
do $$
declare t text;
begin
  foreach t in array array['areas','threat_types','source_types','indicators','threats','threat_reasons',
                           'threat_sources','devices','missions','mission_routes','route_threats',
                           'sync_batches','field_reports','report_threats','debriefs','trust_updates'] loop
    execute format('alter table ties.%I enable row level security', t);
    execute format('drop policy if exists auth_read on ties.%I', t);
    execute format('create policy auth_read on ties.%I for select to authenticated using (true)', t);
  end loop;
  foreach t in array array['field_reports','report_threats','sync_batches','debriefs','trust_updates'] loop
    execute format('drop policy if exists auth_insert on ties.%I', t);
    execute format('create policy auth_insert on ties.%I for insert to authenticated with check (true)', t);
  end loop;
  foreach t in array array['field_reports','source_types','indicators'] loop
    execute format('drop policy if exists auth_update on ties.%I', t);
    execute format('create policy auth_update on ties.%I for update to authenticated using (true) with check (true)', t);
  end loop;
end $$;

-- Reports are attributed to the signed-in user, not to whoever the client claims
drop policy if exists auth_insert on field_reports;
create policy auth_insert on field_reports for insert to authenticated
  with check (reported_by is null or reported_by = auth.uid());
