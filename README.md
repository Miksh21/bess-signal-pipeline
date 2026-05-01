# BESS Signal Pipeline

## What this is

A working pipeline that pulls the UK NESO TEC grid-connection register every Monday, detects new battery-storage projects with connection dates between 2027 and 2035, enriches their developers via Clay, confirms each project against EU TED tender data and Google News (deterministic keyword scoring — no LLM), and routes the result into Slack and Supabase. Source data is public. The whole thing runs on n8n self-hosted, Supabase free tier, Clay paid plan, and a Slack incoming webhook. Setup takes 60–90 minutes from a clean clone.

## How it fits together

Four systems, one signal. Public data flows in from the left, a paste-ready cold-pitch lands in Slack on the right.

```mermaid
flowchart LR
    subgraph SRC ["📊 Public sources (free)"]
      direction TB
      N["NESO TEC register<br/>(UK grid queue)"]
      T["TED EU tenders<br/>(public RFPs)"]
      G["Web research<br/>(news, press, Companies House)"]
    end

    subgraph N8N ["⚙️ n8n — orchestration"]
      direction TB
      W1["Fetch · diff · filter · cap"]
      W2["Score · route · send · log"]
    end

    subgraph CLAY ["🧪 Clay — enrichment"]
      direction TB
      C1["Domain · LinkedIn"]
      C2["AI news research<br/>(Claygent + JSON Schema)"]
      C3["Cold-pitch hook generation"]
    end

    subgraph DB ["🗄️ Supabase"]
      direction TB
      D1[("tec_snapshots")]
      D2[("fired_signals<br/>(audit log)")]
    end

    subgraph SLK ["💬 Slack #signal-detection"]
      direction TB
      S1["🚨 Tier 1 — paste-ready"]
      S2["🔋 Tier 2 — worth a touch"]
      S3["🟦 Tier 3 — pre-market, first-mover"]
    end

    N -->|"weekly CSV"| W1
    W1 -->|"≤10 new BESS devs"| C1
    C1 --> C2
    C2 --> C3
    C3 -->|"webhook back"| W2
    T -->|"per-developer query"| W2
    G -.->|"AI fetches"| C2
    W1 -.-> D1
    W2 --> S1 & S2 & S3
    W2 -.-> D2

    classDef sources fill:#fef3c7,stroke:#d97706
    classDef orch fill:#dbeafe,stroke:#2563eb
    classDef enrich fill:#ede9fe,stroke:#7c3aed
    classDef store fill:#dcfce7,stroke:#16a34a
    classDef out fill:#fce7f3,stroke:#db2777
    class N,T,G sources
    class W1,W2 orch
    class C1,C2,C3 enrich
    class D1,D2 store
    class S1,S2,S3 out
```

**The arc**: every Monday 06:00 UTC, n8n pulls the NESO TEC register, finds new BESS projects, hands the developers off to Clay for enrichment, takes back what Clay produces, confirms each via TED tenders, scores deterministically, and posts a tiered Slack card with a paste-ready outreach hook. Audit log lives in Supabase keyed by `signal_id` so every deal that closes can trace back to the signal that sourced it.

## Demo walkthrough — 4 tabs, ~6 minutes

What's open during the Loom, and what each tab adds to the story:

| Tab | What you point at | What it proves |
|---|---|---|
| **1. GitHub repo** (this README) | The system diagram above | "This isn't a one-off script. It's a productized pipeline with documented architecture." |
| **2. n8n canvas** | 8-stage workflow with sticky notes | "Here's the orchestration. Each Monday this fires automatically." Click `Manual Trigger (demo)` live — narrate while it runs. |
| **3. Clay table** | The `BESS_developers` table, focus on the `UK BESS News` Claygent column | "The enrichment isn't keyword-matching. It's an AI agent reading actual news articles, deciding relevance, writing the outreach hook." Show 1–2 rows where the JSON Schema output is rich. |
| **4. Slack `#signal-detection`** | A Tier 1 message produced by the live run | "And this is what the SDR sees. MW capacity, COD, the cold pitch already written, direct links to every news article." |

Optional 5th tab (proves you didn't fake the news): **one of the real article URLs from the Slack message** open in a browser. Click the `📰 News 1` button in the Slack message → land on the actual UK BESS news article that justified the Tier 1 rating.

**Narrative spine** for the Loom:
1. *The opportunity* (30 sec) — UK BESS market, leading-indicator data, why pre-market signals matter
2. *Tab 2 (n8n)* (2 min) — pan over the canvas, click Manual Trigger, talk through the 8 stages while it runs
3. *Tab 3 (Clay)* (1 min) — show one developer's enriched row, point at the news_research JSON, show the AI-written outreach hook
4. *Tab 4 (Slack)* (1.5 min) — open the Tier 1 card, click through to a real article (Tab 5 if you want), narrate "this is what the SDR copies and sends"
5. *Tab 1 (GitHub)* (1 min) — close out on the architecture diagram, mention the v1 backlog (Companies House officers, PDF caching, multi-vertical adapters)

That's ~6 minutes. Tight, demonstrable, ends on the strategic vision — not on tooling.

## How to run it (60–90 minutes, ordered)

### Prerequisites
- Supabase free-tier project (one)
- An n8n instance (this repo deploys to `http://YOUR_N8N_HOST:5678`)
- Clay paid plan with API access
- Slack workspace with permission to add an incoming webhook
- TED API key (free, EU Login required)

### Steps

| # | What | Where | Time |
|---|---|---|---|
| 1 | Clone the repo | `gh repo clone Miksh21/bess-signal-pipeline` | 1 min |
| 2 | Copy `.env.example` → `.env`, leave sentinels for now | local | 1 min |
| 3 | Apply Supabase migration | `psql $SUPABASE_URL -f supabase/migrations/0001_initial.sql` (or paste into Supabase SQL editor) | 3 min |
| 4 | Apply seed data | `psql $SUPABASE_URL -f supabase/seed/seed.sql` | 1 min |
| 5 | Get Supabase URL + service role key, fill into `.env` | Supabase → Settings → API | 2 min |
| 6 | Open n8n UI | `http://YOUR_N8N_HOST:5678` → Workflows → Import from File → `n8n/workflow.json` | 3 min |
| 7 | Set env vars on n8n instance (see `n8n/IMPORT.md` § B) | docker-compose env: or systemd Environment= | 5 min |
| 8 | Set up Clay table per `clay/SETUP.md` | Clay UI | 15 min |
| 9 | Get Clay inbound webhook URL → fill `.env` | Clay → BESS_developers → Add data → Webhook | 1 min |
| 10 | Open the `Clay Webhook (enriched return)` node in n8n, copy its production URL → paste into Clay's HTTP API outbound column | n8n + Clay | 2 min |
| 11 | Get Slack incoming webhook for `#signal-detection` → fill `.env` | api.slack.com/apps → Incoming Webhooks | 3 min |
| 12 | Get TED API key → fill `.env` | https://ted.europa.eu/ → API access | 5 min (EU Login signup) |
| 13 | Restart n8n so env vars load | `docker compose restart n8n` | 1 min |
| 14 | Run `bash scripts/verify.sh` to sanity-check all five connections | terminal | 1 min |
| 15 | In n8n, click `Manual Trigger (demo)` → **Execute Node** | n8n UI | 30 sec |
| 16 | Watch `#signal-detection`. Tier 1 + Tier 2 messages should land within ~90 seconds (Clay enrichment is the slowest hop) | Slack | 2 min |

If something fails at step 14, the script tells you exactly which credential is wrong. Most setups land in 60 minutes; 90 if Clay is being slow.

## Adapting this for other verticals

The same diff → enrich → confirm → route pattern works for any leading-indicator dataset. Source is swappable. Examples: AFIR for EV charging, national permit registries for hydrogen, Dealroom for climate-tech SaaS funding signals.

## Limitations and honest gaps

- **Phantom-project problem.** A TEC entry doesn't mean the project will be built. Roughly 40% of TEC entries by historical baselines lapse before COD. The TED + news confirmation step is what filters phantom from real, but it's not perfect — a developer can be quiet in the press for 18 months and still ship. The scoring keeps phantoms in Tier 2 instead of Tier 1, which is the right calibration.
- **Code-node keyword matching has false positives.** "Grid connection" appears in news about substations that have nothing to do with batteries. Acceptable at this scale; would need an LLM judgment node above ~1k signals/month to clean up.
- **UK only.** TEC is UK-specific. Germany uses BNetzA's connection register (different schema), Nordics uses Statnett/Svenska Kraftnät tables. Each country = a parallel pipeline.
- **No attribution loop yet.** `signal_id` is logged in `fired_signals`. The closing step — stamping that ID onto the eventual deal in HubSpot/Salesforce — isn't built.
- **No retries, no DLQs, no error classification.** This is a demo. For production, layer in `onError: continueRegularOutput` + retry config + an error-notification branch.
- **Clay's outbound webhook is one-row-at-a-time.** Stage 5 fires once per developer, not per batch. Fine at 10/week; would need a queue node above ~100/run.

## What's in this repo

```
.
├── README.md                           ← you're here
├── LICENSE                             ← MIT
├── .env.example                        ← all required env vars, sentineled
├── .gitignore
├── supabase/
│   ├── migrations/0001_initial.sql     ← schema for tec_snapshots, fired_signals, enrichment_queue
│   └── seed/seed.sql                   ← 2-week seed for deterministic demo
├── n8n/
│   ├── workflow.json                   ← the workflow — import this into n8n
│   └── IMPORT.md                       ← how to import + wire credentials
├── clay/
│   └── SETUP.md                        ← step-by-step Clay table setup
├── slack/
│   ├── blocks_tier1.json               ← Tier 1 Block Kit message
│   ├── blocks_tier2.json               ← Tier 2 Block Kit message
│   └── MESSAGE_SPEC.md                 ← field requirements, test payload
├── docs/
│   └── ARCHITECTURE.md                 ← stage-by-stage technical reference
└── scripts/
    └── verify.sh                       ← runs every connection check before first execute
```

License: MIT. Public data only.
