-- TIES – Postgres schema (Neon, PG 18)
-- Server-side mirror of what the offline client keeps in localStorage (`S.persist`)
-- plus the threat catalogue that is hard-coded in index.html today.
-- All threat data is MOCK (`is_mock` defaults to true).
--
-- Principle carried over from the client: the fighter must never see source
-- types (VISINT/HUMINT/SIGINT/ALGO). Those live only in `source_types` and
-- `threat_sources`; the fighter-facing view `v_fighter_threats` exposes no
-- source information. Grant fighter roles only that view (see bottom).
--
-- Idempotent: safe to run more than once (IF NOT EXISTS / ON CONFLICT).

create schema if not exists ties;
set search_path = ties, public;

-- ---------- Enums ----------
do $$ begin
  create type threat_kind   as enum ('point','los','area');
  exception when duplicate_object then null; end $$;
do $$ begin
  create type reason_kind   as enum ('pattern','anomaly','terrain');
  exception when duplicate_object then null; end $$;
do $$ begin
  create type segment_status as enum ('clean','verified','bypass','contact');
  exception when duplicate_object then null; end $$;
do $$ begin
  create type mission_stage as enum ('plan','pending','approved','moving','arrived','cancelled');
  exception when duplicate_object then null; end $$;
do $$ begin
  create type route_kind    as enum ('A','B');  -- A = fast, B = covered
  exception when duplicate_object then null; end $$;

-- ---------- Reference data ----------
create table if not exists areas (
  id          text primary key,                 -- 'schematic' | 'khan'
  name_he     text not null,
  cell_m      numeric(6,2) not null check (cell_m > 0),
  width_m     numeric(8,1),
  height_m    numeric(8,1),
  bbox        numeric(9,6)[4],                  -- S,W,N,E (vector areas only)
  is_vector   boolean not null default false,
  breach_allowed boolean not null default false,
  created_at  timestamptz not null default now()
);

create table if not exists threat_types (
  id        text primary key,                   -- ied_door, sniper, ...
  name_he   text not null,
  kind      threat_kind not null,
  radius_m  numeric(6,1) check (radius_m is null or radius_m > 0)
);

-- Beta(α,β) trust priors. Updated by debriefs; history in `trust_updates`.
create table if not exists source_types (       -- RESTRICTED: KAMAN/server only
  code     text primary key,                    -- VISINT | HUMINT | SIGINT | ALGO
  label_he text not null,
  alpha    numeric(10,3) not null check (alpha > 0),
  beta     numeric(10,3) not null check (beta > 0),
  updated_at timestamptz not null default now()
);

create table if not exists indicators (
  code     text primary key,                    -- door_jump | blue_barrel
  label_he text not null,
  alpha    numeric(10,3) not null check (alpha > 0),
  beta     numeric(10,3) not null check (beta > 0),
  updated_at timestamptz not null default now()
);

-- ---------- Threat catalogue ----------
create table if not exists threats (
  id          text primary key,                 -- T1..T16, K1..K16, N1, KN1 (unique across areas, as in the client)
  area_id     text not null references areas(id),
  type_id     text not null references threat_types(id),
  severity    smallint not null check (severity between 1 and 5),
  indicator   text references indicators(code), -- likelihood from the indicator's Beta mean …
  fixed_prob  numeric(4,3) check (fixed_prob between 0 and 1), -- … or a fixed likelihood
  pos_x_m     numeric(8,1) not null,            -- metres east of the area's NW corner
  pos_y_m     numeric(8,1) not null,            -- metres south of the area's NW corner
  bound_to_building boolean not null default false, -- client `bld:true`
  is_live     boolean not null default false,   -- live intel injected mid-mission (N1/KN1)
  dup_of      text references threats(id),      -- filtered as duplicate
  is_mock     boolean not null default true,
  observed_at timestamptz not null default now(),
  expires_at  timestamptz,                      -- client filters > 720 min as expired
  created_at  timestamptz not null default now(),
  check ((indicator is null) <> (fixed_prob is null)),
  check (dup_of is null or dup_of <> id)
);
create index if not exists threats_area_idx on threats(area_id);

-- Exactly one reason of each kind per threat → 3 reasons (enforced by the PK; completeness checked in v_threats_incomplete).
create table if not exists threat_reasons (
  threat_id text not null references threats(id) on delete cascade,
  kind      reason_kind not null,
  text_he   text not null check (length(text_he) > 0),
  primary key (threat_id, kind)
);

create table if not exists threat_sources (     -- RESTRICTED: KAMAN/server only
  id          bigint generated always as identity primary key,
  threat_id   text not null references threats(id) on delete cascade,
  source_type text not null references source_types(code),
  quality     numeric(4,3) not null check (quality between 0 and 1),
  observed_at timestamptz not null              -- client `age` = now() - observed_at (minutes)
);
create index if not exists threat_sources_threat_idx on threat_sources(threat_id);

-- ---------- Devices, missions, routes ----------
create table if not exists devices (
  id         text primary key,                  -- 'EUD-07'
  unit_name  text,
  created_at timestamptz not null default now(),
  last_sync_at timestamptz
);

create table if not exists missions (
  id            uuid primary key default gen_random_uuid(),
  device_id     text references devices(id),
  area_id       text not null references areas(id),
  origin_x_m    numeric(8,1) not null,
  origin_y_m    numeric(8,1) not null,
  dest_x_m      numeric(8,1) not null,
  dest_y_m      numeric(8,1) not null,
  rifles        smallint not null default 3 check (rifles between 0 and 20),
  engineering   boolean not null default false,
  stage         mission_stage not null default 'plan',
  recommended   route_kind,
  selected      route_kind,
  decision_ms   integer check (decision_ms >= 0),  -- time from plan to choice
  requested_by  uuid references neon_auth."user"(id),
  approved_by   uuid references neon_auth."user"(id),  -- KAMAN gate
  approved_at   timestamptz,
  created_at    timestamptz not null default now(),
  check ((approved_by is null) = (approved_at is null))
);
create index if not exists missions_area_idx on missions(area_id, created_at desc);

create table if not exists mission_routes (
  mission_id uuid not null references missions(id) on delete cascade,
  route      route_kind not null,
  risk       numeric(5,4) not null check (risk between 0 and 1),
  time_s     integer not null check (time_s >= 0),
  length_m   numeric(8,1) not null check (length_m >= 0),
  breaches   smallint not null default 0,
  path       jsonb not null,                    -- [[x,y],...] grid cells
  primary key (mission_id, route)
);

-- Threats that each route was exposed to, with the computed per-threat risk q.
create table if not exists route_threats (
  mission_id uuid not null,
  route      route_kind not null,
  threat_id  text not null references threats(id),
  exposure   numeric(6,4) not null,
  q          numeric(5,4) not null check (q between 0 and 1),
  mitigated  boolean not null default false,    -- rifles / engineering applied
  primary key (mission_id, route, threat_id),
  foreign key (mission_id, route) references mission_routes(mission_id, route) on delete cascade
);

-- ---------- Field feedback & Delta sync ----------
create table if not exists sync_batches (
  id          bigint generated always as identity primary key,
  device_id   text not null references devices(id),
  since       timestamptz,                      -- client `since` (last sync)
  received_at timestamptz not null default now(),
  report_count integer not null check (report_count >= 0),
  payload_bytes integer not null check (payload_bytes >= 0)
);

create table if not exists field_reports (
  id           text primary key,                -- generated on the device → idempotent re-sync
  device_id    text references devices(id),
  mission_id   uuid references missions(id),
  area_id      text not null references areas(id),
  route        route_kind,                      -- null for neighbour reports
  segment      smallint not null,               -- -1 for neighbour reports
  status       segment_status not null,
  reported_at  timestamptz not null,            -- device time
  sync_batch_id bigint references sync_batches(id),
  is_neighbor  boolean not null default false,  -- simulated neighbour forces
  processed_at timestamptz,                     -- set by the debrief that consumed it
  debrief_id   bigint
);
create index if not exists field_reports_unprocessed_idx on field_reports(reported_at) where processed_at is null;

create table if not exists report_threats (
  report_id text not null references field_reports(id) on delete cascade,
  threat_id text not null references threats(id),
  primary key (report_id, threat_id)
);

-- ---------- Debrief (Bayesian update) ----------
create table if not exists debriefs (
  id           bigint generated always as identity primary key,
  run_at       timestamptz not null default now(),
  run_by       uuid references neon_auth."user"(id),
  reports_processed integer not null check (reports_processed >= 0)
);

do $$ begin
  alter table field_reports add constraint field_reports_debrief_fk
    foreign key (debrief_id) references debriefs(id);
  exception when duplicate_object then null; end $$;

-- One row per weight touched by a debrief: full audit trail of trust changes.
create table if not exists trust_updates (
  debrief_id   bigint not null references debriefs(id) on delete cascade,
  target       text not null check (target in ('indicator','source')),
  code         text not null,
  alpha_before numeric(10,3) not null,
  beta_before  numeric(10,3) not null,
  alpha_after  numeric(10,3) not null,
  beta_after   numeric(10,3) not null,
  primary key (debrief_id, target, code)
);

-- ---------- Views ----------
-- Fighter-facing: no source types, only abstract reliability (0..1, client `conf()`)
-- and likelihood (client `prob()`).
create or replace view v_fighter_threats as
select t.id, t.area_id, t.type_id, tt.name_he as type_name, tt.kind, tt.radius_m,
       t.severity, t.pos_x_m, t.pos_y_m, t.bound_to_building, t.is_live, t.is_mock,
       coalesce(t.fixed_prob, i.alpha / (i.alpha + i.beta))::numeric(4,3) as likelihood,
       (1 - coalesce((
          select exp(sum(ln(greatest(1e-9,
                   1 - st.alpha / (st.alpha + st.beta) * s.quality
                       * exp(-extract(epoch from now() - s.observed_at) / 60 / 360)))))
          from threat_sources s join source_types st on st.code = s.source_type
          where s.threat_id = t.id), 1))::numeric(4,3) as reliability
from threats t
join threat_types tt on tt.id = t.type_id
left join indicators i on i.code = t.indicator
where t.dup_of is null
  and (t.expires_at is null or t.expires_at > now());

create or replace view v_threat_reasons as
select threat_id, kind, text_he from threat_reasons;

-- Data-quality check: threats missing one of the 3 reason kinds.
create or replace view v_threats_incomplete as
select t.id, 3 - count(r.kind) as missing_reasons
from threats t left join threat_reasons r on r.threat_id = t.id
group by t.id having count(r.kind) < 3;

-- ---------- Seed reference data (mirrors index.html) ----------
insert into areas (id, name_he, cell_m, width_m, height_m, bbox, is_vector, breach_allowed) values
  ('schematic', 'תרחיש סכמטי – מבצע ״חומת אש״', 20, 600, 400, null, false, true),
  ('khan', 'חאן יונס – מפה אמיתית', 5, 1008, 641, '{31.3416,34.2982,31.3474,34.3088}', true, true)
on conflict (id) do nothing;

insert into threat_types (id, name_he, kind, radius_m) values
  ('ied_door',    'מטען פתח',          'point', null),
  ('ied_side',    'מטען צד',           'point', null),
  ('sniper',      'צליפה מחלון שולט',  'los',   60),
  ('observation', 'תצפית אויב',        'los',   60),
  ('atgm',        'עמדת נ״ט',          'los',   80),
  ('drone',       'איום רחפנים',       'area',  60)
on conflict (id) do nothing;

insert into source_types (code, label_he, alpha, beta) values
  ('VISINT', 'חוזי',            8,  2),
  ('HUMINT', 'יומינט',          7,  3),
  ('SIGINT', 'סיגינט',         13,  7),
  ('ALGO',   'זיהוי אלגוריתמי', 9, 11)
on conflict (code) do nothing;

insert into indicators (code, label_he, alpha, beta) values
  ('door_jump',   'מטען פתח בבית קפיצה (תבנית)', 22, 3),
  ('blue_barrel', 'חבית כחולה בשולי ציר',          2, 6)
on conflict (code) do nothing;

insert into devices (id, unit_name) values ('EUD-07', 'מכשיר קצה – הדגמה')
on conflict (id) do nothing;

-- ---------- Access (optional; run once roles exist) ----------
-- create role ties_fighter nologin;
-- grant usage on schema ties to ties_fighter;
-- grant select on ties.v_fighter_threats, ties.v_threat_reasons to ties_fighter;
-- grant insert on ties.field_reports, ties.report_threats to ties_fighter;
-- -- no grants on source_types / threat_sources / trust_updates for fighters
