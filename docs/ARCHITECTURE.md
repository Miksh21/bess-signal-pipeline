# Architecture

Stage-by-stage technical reference. Read alongside `n8n/workflow.json` open in n8n's UI.

## Trigger paths

The workflow has **four entry points**:

| Trigger | Purpose | Path |
|---|---|---|
| `Cron Trigger (Mondays 06:00 UTC)` | Production | Stages 1 → 8 |
| `Manual Trigger (demo)` | On-demand live run | Stages 1 → 8 |
| `Demo Override (hardcoded devs)` | Loom recording without TEC dependency | Stages 4 → 8 |
| `Clay Webhook (enriched return)` | Receives Clay's outbound webhook | Stages 5 → 8 |

The first three feed Stages 1–4 (fetch, diff, filter, push to Clay). Clay then enriches asynchronously and POSTs back to the fourth trigger, which feeds Stages 5–8.

## Stage-by-stage

### Stage 1 — Source

`Resolve TEC datapackage` hits `https://api.neso.energy/api/3/action/datapackage_show?id=transmission-entry-capacity-tec-register`. Response is a CKAN-style datapackage JSON; the CSV URL lives under `result.resources[].path` (NESO uses Frictionless Data Package convention — `path`, not `url`).

`Pick latest CSV resource` (Code node) finds the CSV resource and returns its URL.

### Stage 2 — Snapshot

`Download TEC CSV (binary)` fetches with `responseFormat: file` so the body lands as binary.

`Extract From File (CSV)` is the **native n8n CSV parser** — handles quoted fields, BOM, encoding correctly. Output: one item per CSV row, keyed by raw header names.

`Map columns with aliases` is a Code node that:

- Maps canonical fields against an alias list (e.g. `developer` matches `Generator Name` OR `Customer Name`)
- Dedupes by `project_id` within a single pull (NESO's CSV occasionally lists same project twice for multi-stage agreements)
- Converts NESO's DD/MM/YYYY date format to ISO YYYY-MM-DD
- Prefers `Cumulative Total Capacity (MW)` over `MW Connected` (which is 0 for not-yet-connected projects)
- Emits **one item per row** so the next node fires per-row

`Insert TEC snapshot rows (Supabase)` is the **native Supabase node**, fires once per item. Inserts ~2080 rows per live NESO pull (~30–60 sec).

`Diff vs previous pull (RPC)` calls the Supabase RPC `diff_latest_against_previous()`. PostgREST has a default cap of 1000 rows per RPC response — acceptable since we filter and cap downstream. `executeOnce: true` so it fires once after all snapshot inserts complete.

### Stage 3 — Filter

`Filter: BESS + COD 2027-2035` is a Code node. Keeps rows where:
- `plant_type` matches `/battery|storage|bess/i`
- `connection_date` falls in the configured COD window

Pure keyword matching. No LLM. Deterministic.

### Stage 4 — Enrich (Clay)

`Cap at 10 / queue overflow` tags first N items as in-batch, rest as overflow. `Switch: in-batch vs overflow` (Switch v3.2) splits them.

In-batch items hit `POST to Clay (BESS_developers)` — HTTP Request, fired once per item. Overflow items hit `Queue overflow (Supabase)` — native node into `enrichment_queue`.

This stage doesn't wait for Clay. The workflow run ends here. Clay enriches asynchronously (~30–90 sec) and POSTs back independently via Stage 5's webhook trigger.

### Stage 5 — Confirm (TED + Clay news, parallel)

`Clay Webhook (enriched return)` is the entry point. Webhook node configured with `responseMode: onReceived` so n8n returns 200 immediately to Clay regardless of downstream behavior. `Receive enriched row (from Clay)` is a Set node that flattens the body and applies coalesce logic for `domain` (prefer `company_domain` if `domain` is `*.gov.uk` junk).

Three parallel branches:

- `TED tender search` — HTTP Request POST to `https://api.ted.europa.eu/v3/notices/search`, filtered by CPV codes 09310000 / 31682500 / 31682530. No native TED node.
- `RSS — battery storage` + `RSS — BESS` — native RSS Read nodes; templated Google News URL with developer name. **Note**: news research now happens in Clay (Claygent), but the n8n RSS branches stay as a free fallback layer. They contribute to scoring but don't dominate.
- Aggregator Code nodes after each RSS Read collapse N feed items into 1 wrapper item.

All three branches feed `Merge confirmation inputs` (Merge v3 in `append` mode). Append mode is critical — `combineByPosition` collapses to 0 items if any input has 0 items.

`Score confirmation` is the deterministic scoring core. Uses `safeRead(node, fallback)` try/catch wrapper to handle the case where an upstream branch's downstream node was skipped (n8n's executor silently skips Code nodes if their upstream produced 0 items, then `$('Node').first()` throws). Reads:
- TED notices count → +2 each
- News count from Clay's `news_count` field → +1 each
- Distinctive token analysis on developer name with word-boundary regex matching, generic-term filter, no fallback

Outputs `confirmation_score` + `confirmation_sources` array (mix of TED + news article URLs).

### Stage 6 — Route

`Switch: route by tier` (Switch v3.2) has three named outputs, evaluated top-to-bottom (first-match):

| Output | Condition |
|---|---|
| `tier 1` | `news_count >= 2 OR (ted_count >= 1 AND news_count >= 1)` |
| `tier 2` | `confirmation_score >= 1` (catches single-source matches) |
| `tier 3` | `developer not blank AND mw > 0` (TEC-only, no public confirmation) |
| (implicit drop) | only triggers if developer or mw missing — shouldn't happen for valid data |

**Tier 3 is new** — replaces the old "drop" output. Most TEC entries are obscure SPVs without news; rather than drop them, they're routed to a cold-pitch flow with TEC-data-only context.

### Stage 7 — Output (Slack)

Three parallel tier branches. Each builds Block Kit JSON inline and POSTs to Slack incoming webhook URL.

Each Slack message includes:
- Header with developer name + tier emoji (🚨 / 🔋 / 🟦)
- 4-cell field grid: capacity, COD, TEC ID, status/score
- "Why Tier" rationale
- **`✏️ Cold pitch` block** — the AI-generated `outreach_hook` (Tier 1/2) or n8n-composed BMS-vendor template (Tier 3)
- Action button row: 🔍 NESO record (Google site-search), 📰 News (Google News pre-filtered), 📋 Companies House (search by name), 🧪 Clay (direct row link)
- Per-source button row: direct URLs for each TED tender + news article

The hooks follow SPARK structure (Subject/Personalize/Agitate/Relevant value/Kick-off CTA) and ATL tone (peer-to-peer for VP-level personas).

### Stage 8 — Log

Each tier branch writes to `fired_signals` via native Supabase Insert. The auto-generated `signal_id` UUID is the attribution key — gets stamped onto the eventual deal in CRM (v1 add-on).

Captured per row: `developer`, `tier`, `confirmation_score`, `confirmation_sources` (jsonb), `tec_project_id`, `mw`, `connection_date`, `slack_channel`.

`slack_message_ts` is intentionally NOT captured — Slack's incoming-webhook response doesn't return one. Native Slack node with bot-token OAuth would; deferred.

## Sticky notes

Six section background sticky notes (color 5/7/6/4) cover the canvas. One overview note at the top.

## Data table reference

| Table | Primary key | Most-queried fields |
|---|---|---|
| `tec_snapshots` | `(pull_date, project_id)` | `project_id`, `pull_date desc`, `developer` |
| `fired_signals` | `signal_id (uuid)` | `developer`, `fired_at desc`, `tier` (tier_1/tier_2/tier_3) |
| `enrichment_queue` | `queue_id (uuid)` | `(status, queued_at)` |

The `tec_latest_pull` and `tec_previous_pull` views select the two most recent distinct `pull_date` values; the diff RPC joins them.

## Environment variables (and why they're hardcoded)

The n8n version on this droplet (2.16.0 self-hosted fork) blocks `$env.X` access in expressions for security (`N8N_BLOCK_ENV_ACCESS_IN_NODE=true`). Without SSH access to the droplet, env vars can't be configured. So all secrets are hardcoded directly into the relevant nodes.

For a production deployment with SSH access, prefer env vars — see commented-out node templates in earlier git history.

## Backlog (post-Loom, not built)

- **Companies House number lookup** (Clay column): resolve the SPV's company number from name, enables direct `find-and-update.company-information.service.gov.uk/company/{number}` URLs in Slack
- **Companies House officer enrichment**: pull SPV directors, filter out nominee firms (TMF, Vistra, etc), resolve real-human directors via LinkedIn → identify parent operator. Converts SPV-only TEC data into real contacts at the actual decision-making fund/developer.
- **PDF caching**: detect when a confirmation source URL ends in `.pdf` (Ofgem assessments, planning permission docs are gold for discovery prep), download the binary, store in Supabase Storage, link from Slack as `📎 PDF (cached)` button
- **Attribution loop**: stamp `signal_id` onto CRM deal records so per-signal reply rate, meeting rate, and deal value can be measured
- **Multi-tenant Clay tables**: when serving multiple clients, isolate each in its own Clay table with client-specific Claygent prompt tuning
- **AI-judgment confirmation**: when keyword-precision starts costing real money (~1k+ signals/month), upgrade Stage 5 scoring with an LLM judgment node above the deterministic count
- **Error classification + retry logic** (Class A self-heal, Class B human escalation): production-grade error handling
- **Historical TEC backfill**: NESO publishes monthly snapshots; backfilling 24+ months would let you analyze churn rate (offered → accepted vs offered → lapsed) and refine the phantom-project filter
- **Per-vertical adapters**: same architecture for EV charging (AFIR/EAFO), hydrogen (national permit registries), funding signals (Dealroom)
