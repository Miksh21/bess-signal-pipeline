# n8n import

The instance lives at **http://YOUR_N8N_HOST:5678**. Workflow lives at workflow ID `YOUR_WORKFLOW_ID`.

This doc captures the **final state** plus the n8n v2.16-specific quirks we hit during build. Read the quirks section if anything misbehaves.

## A. Import via UI

1. Open `http://YOUR_N8N_HOST:5678` → **Workflows** → top-right `…` → **Import from File** → pick `n8n/workflow.json`
2. Save with `Cmd/Ctrl-S`. Don't activate yet — credentials need to be wired first

## B. Wire the Supabase credential

The 5 native Supabase nodes share one credential. Create it once in n8n's UI:

1. Top-right → **Credentials** → **Add credential** → search "Supabase" → **Supabase API**
2. Name: `Supabase BESS`
3. **Host**: your Supabase project URL (e.g. `https://abcdefgh.supabase.co`) — no trailing slash
4. **Service Role Secret**: from Supabase → Settings → API → `service_role`
5. Save

Then click each Supabase node once and attach `Supabase BESS`:
- `Insert TEC snapshot rows (Supabase)`
- `Queue overflow (Supabase)`
- `Log fired_signal Tier 1 (Supabase)`
- `Log fired_signal Tier 2 (Supabase)`
- `Log fired_signal Tier 3 (Supabase)`

## C. Hardcode secrets directly into nodes (no `$env`)

This n8n version blocks `$env.X` access in expressions. SSH access to the droplet is required to set proper env vars; if you don't have it, hardcode directly:

| Node | Field | Paste literal |
|---|---|---|
| `Diff vs previous pull (RPC)` | URL | `https://YOUR_PROJECT.supabase.co/rest/v1/rpc/diff_latest_against_previous` |
| `Diff vs previous pull (RPC)` | Header `apikey` value | your service_role key (`eyJ...`) |
| `Diff vs previous pull (RPC)` | Header `Authorization` value | `Bearer eyJ...` (with `Bearer ` prefix and space) |
| `POST to Clay (BESS_developers)` | URL | your Clay inbound webhook URL |
| `TED tender search` | Header `X-API-Key` | `REPLACE_WITH_YOUR_TED_API_KEY` |
| `Slack — Tier 1 message` | URL | your Slack incoming webhook URL |
| `Slack — Tier 2 message` | URL | (same Slack URL) |
| `Slack — Tier 3 message` | URL | (same Slack URL) |

For each: click into the field, `Cmd+A`, delete, paste literal text. **No `=` prefix.** No `{{ }}`.

The 4 tunables (`COD_DATE_FROM`, `COD_DATE_TO`, `ENRICHMENT_BATCH_CAP`, `TIER_1_SCORE_THRESHOLD`) are already hardcoded in the Code/Switch nodes as literals — no action needed.

## D. Wire the Clay return webhook

After saving the workflow:

1. Open `Clay Webhook (enriched return)` node
2. Confirm `Respond` is set to **Immediately** (this is critical — see quirks)
3. Copy the **Production URL** (looks like `http://YOUR_N8N_HOST:5678/webhook/clay-bess-enriched`)
4. Activate the workflow (top-right toggle → green)
5. Paste the Production URL into Clay's HTTP API column

## E. First test run

### Mode 1 — Demo Override (fastest, predictable)

Click `Demo Override (hardcoded devs)` → **Execute Node**. 4 hardcoded developers (Zenobē, Carlton Power, NatPower, Eku Energy) flow through Stage 4 → Clay. Best path for the Loom recording.

### Mode 2 — Manual Trigger (full live NESO path)

Click `Manual Trigger (demo)` → **Execute Node**. Runs:
1. NESO datapackage fetch (~2230 rows in current register)
2. CSV download (binary) + Extract From File (native CSV parser)
3. Map columns with aliases — handles `Generator Name` / `Customer Name`, dedupes by `project_id`, converts NESO's DD/MM/YYYY to ISO YYYY-MM-DD, prefers `Cumulative Total Capacity (MW)` over `MW Connected`
4. Insert per-row into Supabase (~2080 inserts, ~30–60 sec)
5. Diff RPC (PostgREST default cap 1000 rows)
6. Filter BESS + COD 2027–2035 → ~50–500 rows
7. Cap at 10 → POSTs to Clay
8. Clay enriches asynchronously (~30–90 sec) → returns to Stage 5

Wall-clock: ~2 min from click to last Slack message.

### Mode 3 — Cron (production)

Activate workflow → fires every Monday 06:00 UTC.

## F. First-run handling

Apply `supabase/seed/seed.sql` first. It seeds two snapshots so the diff returns 6 deterministic new rows on first manual trigger.

## G. Native vs HTTP node summary

| Stage | Operation | Node type |
|---|---|---|
| 1 | NESO datapackage fetch | HTTP (no native) |
| 1 | CSV download (binary) | HTTP (no native) |
| 1 | CSV parse | **Extract From File (native)** |
| 1 | Alias-map columns + dedupe + date-format | Code |
| 2 | Insert snapshot rows | **Supabase (native)** — fires per-row |
| 2 | Diff against previous pull | HTTP RPC (Supabase native has no SQL-execute) |
| 3 | BESS + COD filter | Code |
| 4 | Cap + queue | Code + Switch v3 |
| 4 | POST to Clay | HTTP (no native Clay node) |
| 4 | Queue overflow | **Supabase (native)** |
| 5 | Clay return | Webhook trigger (native) |
| 5 | TED tender search | HTTP (no native) |
| 5 | News research | **Done in Clay (Claygent)**, not n8n |
| 5 | Score confirmation | Code |
| 6 | Tier route | Switch v3 (3 outputs: tier 1 / tier 2 / tier 3) |
| 7 | Slack T1/T2/T3 | HTTP (incoming webhook — native Slack node would require bot OAuth) |
| 8 | Log fired_signal × 3 tiers | **Supabase (native)** |

## H. Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| Webhook returns 500 "No item to return found" | `Respond: When Last Node Finishes` + workflow drops at Switch | Set `Respond: Immediately` on webhook trigger |
| Webhook returns 500 "Workflow could not be started" | `responseMode` parameter missing entirely | Save it as `Immediately` again |
| Webhook returns 404 "GET clay-bess-enriched not registered" | Clay sending GET, or workflow inactive | Method=POST in Clay; activate workflow |
| Score node throws "Cannot read properties of undefined (reading 'name')" | Upstream branch returned 0 items so its node was skipped, breaking `$('Node').first()` | Use `safeRead()` try/catch wrapper (already in Score code); ensure Merge has `numberInputs: 3` and each branch wires to a different input slot |
| Merge produces 0 items | `combineByPosition` mode collapses if any input has 0 items | Switch to `append` mode OR ensure all upstream branches always emit 1 item |
| Filter keeps 0 rows on live NESO data | `connection_date` not parsed because alias `mw effective from` missing | Already added; if NESO renames columns, append alias to mapper |
| Supabase 409 "duplicate key" | Same project_id appears twice in same pull (NESO multi-stage agreements) | Mapper dedupes via `Map<project_id, row>` (already in code) |
| Supabase 400 "date/time field value out of range" | NESO uses DD/MM/YYYY; Postgres expects ISO | Mapper has `toIsoDate()` (already in code) |
| TED returns 401 | API key not set | Hardcode `REPLACE_WITH_YOUR_TED_API_KEY` in TED node header `X-API-Key` |
| Switch fails with "access to env vars denied" | n8n version blocks `$env.X` | Replace `$env.X` references with literals in Switch rules + Code nodes |

## I. Direct deployment via API

For re-imports without losing positions:

```bash
# Pull current
curl -s -H "X-N8N-API-KEY: $N8N_API_KEY" \
  "http://YOUR_N8N_HOST:5678/api/v1/workflows/YOUR_WORKFLOW_ID" > current.json

# After editing, push back (strip non-API settings first)
python3 -c "
import json
d = json.load(open('current.json'))
payload = {
  'name': d['name'],
  'nodes': d['nodes'],
  'connections': d['connections'],
  'settings': {'executionOrder': 'v1'}
}
print(json.dumps(payload))
" | curl -s -X PUT \
  -H "X-N8N-API-KEY: $N8N_API_KEY" \
  -H "Content-Type: application/json" \
  -d @- \
  "http://YOUR_N8N_HOST:5678/api/v1/workflows/YOUR_WORKFLOW_ID"
```

The PUT endpoint rejects extra `settings` properties (`callerPolicy`, `availableInMCP`, `binaryMode`) — only `executionOrder` is accepted.

## J. n8n v2.16-specific quirks (this fork)

- **`$env.X` blocked** in expressions and Code nodes (`N8N_BLOCK_ENV_ACCESS_IN_NODE=true`). Hardcode literals.
- **`alwaysOutputData: true`** doesn't force execution when upstream produces 0 items — only ensures output WHEN the node runs
- **`executeOnce: true`** does the same — it controls invocation count given non-zero input, not whether the node runs at all
- **Public API rejects extra settings keys** — only `executionOrder` is accepted on PUT
- **Webhook node `Respond: Immediately`** is the safe default; "When Last Node Finishes" causes 500s when Switch routes to drop
- **Workflow autosaves but the public API doesn't see the autosave** until you also click Save explicitly
- **24-hour execution log retention** on the free/community plan
