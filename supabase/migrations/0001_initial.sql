-- ─────────────────────────────────────────────────────────────────────────────
-- BESS Signal Pipeline — initial schema
--
-- Three tables:
--   tec_snapshots      — every weekly pull of the NESO TEC register
--   fired_signals      — every BESS signal that reached Slack
--   enrichment_queue   — overflow when a single run produces > ENRICHMENT_BATCH_CAP devs
--
-- RLS is intentionally DISABLED. This is a demo. Do not deploy as-is.
-- ─────────────────────────────────────────────────────────────────────────────

create extension if not exists "pgcrypto";

-- ── tec_snapshots ────────────────────────────────────────────────────────────
-- One row per (pull_date, project_id). The same project_id appears in many
-- pulls; the diff query in n8n looks for project_ids in the latest pull that
-- did NOT exist in the previous pull.
create table if not exists tec_snapshots (
  pull_date         timestamptz   not null,
  project_id        text          not null,
  developer         text          not null,
  plant_type        text,
  mw                numeric,
  connection_date   date,
  status            text,
  raw               jsonb         not null default '{}'::jsonb,
  created_at        timestamptz   not null default now(),
  primary key (pull_date, project_id)
);

create index if not exists tec_snapshots_project_id_idx
  on tec_snapshots (project_id);

create index if not exists tec_snapshots_pull_date_desc_idx
  on tec_snapshots (pull_date desc);

create index if not exists tec_snapshots_developer_idx
  on tec_snapshots (developer);

-- ── fired_signals ────────────────────────────────────────────────────────────
-- One row per Slack message that was actually sent.
-- signal_id is what gets stamped onto downstream sequences/CRM records so
-- attribution back to "which signal sourced this deal" stays intact.
create table if not exists fired_signals (
  signal_id              uuid          primary key default gen_random_uuid(),
  developer              text          not null,
  tier                   text          not null check (tier in ('tier_1', 'tier_2', 'tier_3')),
  fired_at               timestamptz   not null default now(),
  confirmation_score     int           not null default 0,
  confirmation_sources   jsonb         not null default '[]'::jsonb,
  tec_project_id         text,
  mw                     numeric,
  connection_date        date,
  slack_message_ts       text,
  slack_channel          text
);

create index if not exists fired_signals_developer_idx
  on fired_signals (developer);

create index if not exists fired_signals_fired_at_desc_idx
  on fired_signals (fired_at desc);

create index if not exists fired_signals_tier_idx
  on fired_signals (tier);

-- ── enrichment_queue ─────────────────────────────────────────────────────────
-- When a single run finds > ENRICHMENT_BATCH_CAP new developers, the overflow
-- lands here. A separate scheduled drain (not built in v0) can pick this up.
create table if not exists enrichment_queue (
  queue_id      uuid          primary key default gen_random_uuid(),
  project_id    text          not null,
  developer     text          not null,
  mw            numeric,
  connection_date date,
  queued_at     timestamptz   not null default now(),
  status        text          not null default 'pending'
                              check (status in ('pending', 'in_progress', 'done', 'failed'))
);

create index if not exists enrichment_queue_status_queued_at_idx
  on enrichment_queue (status, queued_at);

-- ── helper view: latest snapshot per project ─────────────────────────────────
-- The diff query joins against this to find project_ids in the newest pull
-- that don't appear in any earlier pull.
create or replace view tec_latest_pull as
  select *
  from tec_snapshots t
  where t.pull_date = (select max(pull_date) from tec_snapshots);

-- ── helper view: previous snapshot ───────────────────────────────────────────
create or replace view tec_previous_pull as
  select *
  from tec_snapshots t
  where t.pull_date = (
    select max(pull_date)
    from tec_snapshots
    where pull_date < (select max(pull_date) from tec_snapshots)
  );

-- ── diff RPC: rows in latest pull that didn't appear in any earlier pull ─────
-- Called from n8n via PostgREST: POST /rest/v1/rpc/diff_latest_against_previous
create or replace function diff_latest_against_previous()
returns table (
  project_id        text,
  developer         text,
  plant_type        text,
  mw                numeric,
  connection_date   date,
  status            text,
  raw               jsonb
)
language sql
stable
as $$
  select l.project_id, l.developer, l.plant_type, l.mw, l.connection_date, l.status, l.raw
  from tec_latest_pull l
  left join tec_previous_pull p using (project_id)
  where p.project_id is null;
$$;
