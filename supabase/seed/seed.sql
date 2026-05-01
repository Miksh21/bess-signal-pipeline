-- ─────────────────────────────────────────────────────────────────────────────
-- Seed data for demo / Loom recording.
--
-- Two snapshots: pull_date = 2026-04-21 (last week) and 2026-04-28 (this week).
-- The diff query in n8n returns rows in the 2026-04-28 pull that do NOT appear
-- in the 2026-04-21 pull. The seed is deliberately constructed so that diff
-- returns 6 new rows, of which 4 are BESS in the COD window and 2 are decoys
-- (one non-battery, one BESS but COD too late) — so Stage 3 keeps 4.
--
-- Developer names are realistic UK BESS players so the demo feels live.
-- ─────────────────────────────────────────────────────────────────────────────

-- ── snapshot 1: 2026-04-21 (the "previous" pull) ────────────────────────────
insert into tec_snapshots (pull_date, project_id, developer, plant_type, mw, connection_date, status, raw)
values
  ('2026-04-21 06:00:00+00', 'TEC-2024-0411', 'Zenobē Energy Limited',          'Battery storage', 100,  '2027-09-30', 'Accepted', '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0418', 'Harmony Energy Income Trust',    'Battery storage', 200,  '2028-03-15', 'Accepted', '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0422', 'Field Energy Ltd',               'Battery storage', 50,   '2027-11-01', 'Offered',  '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0431', 'Pulse Clean Energy',             'Battery storage', 150,  '2028-06-30', 'Accepted', '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0507', 'Statera Energy',                 'Battery storage', 300,  '2029-01-15', 'Accepted', '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0512', 'EDF Renewables UK',              'Wind onshore',     75,   '2027-04-01', 'Accepted', '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0519', 'Ørsted UK',                      'Wind offshore',    1200, '2030-12-31', 'Offered',  '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0528', 'RWE Renewables UK',              'Solar PV',         100,  '2027-06-30', 'Accepted', '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0603', 'SSE Renewables',                 'Battery storage', 250,  '2028-09-15', 'Accepted', '{}'),
  ('2026-04-21 06:00:00+00', 'TEC-2024-0611', 'Gridserve Sustainable Energy',   'Battery storage', 80,   '2027-12-01', 'Offered',  '{}');

-- ── snapshot 2: 2026-04-28 (this week's pull) ───────────────────────────────
-- Same 10 rows as last week (still in the register), PLUS 6 new ones.
insert into tec_snapshots (pull_date, project_id, developer, plant_type, mw, connection_date, status, raw)
values
  -- carried over (unchanged)
  ('2026-04-28 06:00:00+00', 'TEC-2024-0411', 'Zenobē Energy Limited',          'Battery storage', 100,  '2027-09-30', 'Accepted', '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0418', 'Harmony Energy Income Trust',    'Battery storage', 200,  '2028-03-15', 'Accepted', '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0422', 'Field Energy Ltd',               'Battery storage', 50,   '2027-11-01', 'Offered',  '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0431', 'Pulse Clean Energy',             'Battery storage', 150,  '2028-06-30', 'Accepted', '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0507', 'Statera Energy',                 'Battery storage', 300,  '2029-01-15', 'Accepted', '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0512', 'EDF Renewables UK',              'Wind onshore',     75,   '2027-04-01', 'Accepted', '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0519', 'Ørsted UK',                      'Wind offshore',    1200, '2030-12-31', 'Offered',  '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0528', 'RWE Renewables UK',              'Solar PV',         100,  '2027-06-30', 'Accepted', '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0603', 'SSE Renewables',                 'Battery storage', 250,  '2028-09-15', 'Accepted', '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2024-0611', 'Gridserve Sustainable Energy',   'Battery storage', 80,   '2027-12-01', 'Offered',  '{}'),

  -- NEW this week — 4 BESS in window (kept by Stage 3)
  ('2026-04-28 06:00:00+00', 'TEC-2026-0701', 'Zenobē Energy Limited',          'Battery storage', 350,  '2028-04-30', 'Offered',  '{"note":"second TEC entry by Zenobē"}'),
  ('2026-04-28 06:00:00+00', 'TEC-2026-0702', 'Carlton Power',                  'Battery storage', 500,  '2029-08-15', 'Offered',  '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2026-0703', 'NatPower UK',                    'BESS',            440,  '2028-11-30', 'Offered',  '{}'),
  ('2026-04-28 06:00:00+00', 'TEC-2026-0704', 'Eku Energy',                     'Battery storage', 200,  '2029-03-01', 'Offered',  '{}'),

  -- NEW but DROPPED by Stage 3 (decoys for filter demo)
  ('2026-04-28 06:00:00+00', 'TEC-2026-0705', 'Octopus Energy Generation',      'Solar PV',        150,  '2028-05-01', 'Offered',  '{}'),  -- not battery
  ('2026-04-28 06:00:00+00', 'TEC-2026-0706', 'Phantom Holdings UK Ltd',        'Battery storage', 50,   '2036-12-31', 'Offered',  '{"note":"COD past window"}');  -- COD out of range

-- ─────────────────────────────────────────────────────────────────────────────
-- Expected diff result (rows in 2026-04-28 NOT in 2026-04-21):
--   TEC-2026-0701  Zenobē Energy Limited       Battery storage  350MW  2028-04-30
--   TEC-2026-0702  Carlton Power               Battery storage  500MW  2029-08-15
--   TEC-2026-0703  NatPower UK                 BESS             440MW  2028-11-30
--   TEC-2026-0704  Eku Energy                  Battery storage  200MW  2029-03-01
--   TEC-2026-0705  Octopus Energy Generation   Solar PV         150MW  2028-05-01   (filtered out)
--   TEC-2026-0706  Phantom Holdings UK Ltd     Battery storage  50MW   2036-12-31   (filtered out)
--
-- After Stage 3 filter, 4 developers go to Clay enrichment.
-- Zenobē appears in TWO TEC entries — Stage 5 should detect this and Stage 6
-- should route Zenobē to Tier 1 if it also gets any news hit with ≥1 keyword.
-- ─────────────────────────────────────────────────────────────────────────────
