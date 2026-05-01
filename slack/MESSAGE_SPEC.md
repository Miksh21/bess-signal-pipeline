# Slack message spec

Three Block Kit message variants land in `#signal-detection` on `YOUR_SLACK_WORKSPACE.slack.com`.

The visual differences are deliberate — a non-technical viewer needs to read each message in **three seconds** and know what to do next.

## Tier 1 — `🚨 TIER 1` (high confidence, urgent)

Triggered when `news_count >= 2 OR (ted_count >= 1 AND news_count >= 1)`.

Layout:
- Red emoji header → eye catch
- 4-cell field grid: project capacity, COD, TEC project ID, confirmation score
- "Why Tier 1" rationale
- **`✏️ Cold pitch (BMS vendor → VP Project Development)` block** — quoted block with the AI-generated `outreach_hook`
- "🚀 Action: <24h" instruction
- Action buttons: NESO record, News, Companies House, Clay record (styled-primary on first)
- Sources row: per-source buttons (TED 1, TED 2, News 1, News 2, …) with direct URLs

## Tier 2 — `🔋 TIER 2` (some context, worth a touch)

Triggered when `confirmation_score >= 1` (and not Tier 1).

Layout:
- Battery emoji header → quieter
- 4-cell field grid (more compact)
- "Confirmed by N source(s)" rationale
- **Cold pitch block** — uses Clay's `outreach_hook` if available, else n8n composes from TED context
- Action buttons: NESO record, Companies House, source buttons

## Tier 3 — `🟦 TIER 3` (TEC-only, first-mover)

Triggered when developer is real (`developer not blank AND mw > 0`) but no news/TED yet.

Layout:
- Blue square emoji header → "fresh signal"
- 4-cell field grid: capacity, COD, TEC ID, status (Scoping/Offered/Accepted)
- "Pre-market signal" callout
- **Cold pitch block** — n8n-composed BMS-vendor template (no AI context to draw on):
  > Noticed {{developer}}'s TEC entry — {{mw}}MW battery storage, COD {{connection_date}}. Most developers we work with at the scoping stage haven't started BMS conversations yet — best window to influence spec before EPC selection narrows it. Open to a 15-min look at how 3 UK developers structured theirs?
- Action buttons: NESO record (primary), Companies House

## Cold pitch hook design

All hooks are written for: **BMS software vendor's SDR → VP of Project Development at the BESS developer**.

Frameworks applied:
- **SPARK**: Subject (3-5 words lc) → Personalized opening → Agitate → Relevant value → Soft CTA
- **Personalization Hierarchy**: Tier 1/2 = Level 4-5 (business event); Tier 3 = Level 3 (company-specific TEC fact)
- **Observation + Implication + Bridge** (personalization-engine formula)
- **ATL tone**: peer-to-peer, no marketing speak, no "let's hop on a call"

Tier 1/2 hooks come from Clay's Claygent column — `UK BESS News.outreach_hook` field. Tier 3 hook is composed in n8n's `Build Tier 3 Slack payload` Code node.

To change the value prop / persona / vendor type:
- **Tier 1/2**: edit the Claygent prompt in Clay → BESS_developers → `UK BESS News` column → re-run the column
- **Tier 3**: edit `Build Tier 3 Slack payload` Code node in n8n

## Field requirements (data flowing in)

The Slack node interpolates these fields from Score's output:

| Field | Source |
|---|---|
| `developer`, `mw`, `connection_date`, `tec_status`, `project_id` | Stage 2 (TEC) |
| `confirmation_score`, `confirmation_sources` | Stage 5 (Score) |
| `_news_count`, `_ted_count`, `_news_hook`, `_news_confidence` | Stage 5 (from Clay payload) |
| `tier_reason`, `suggested_hook` | Build Tier N payload (per-tier rationale) |
| `clay_record_url` | Stage 4 (Clay returns it on the webhook) |

## Webhook test payload

To preview a Slack message without running the pipeline, fire a webhook directly:

```bash
curl -X POST -H 'Content-Type: application/json' \
  -d '{
    "project_id": "TEST-001",
    "developer": "Test BESS Co Ltd",
    "mw": "300",
    "connection_date": "2028-06-30",
    "tec_status": "Offered",
    "domain": "test.com",
    "company_domain": "test.com",
    "news_count": 5,
    "news_hook": "Saw Test BESS Co announced their 300MW project at Aberthaw — most BMS specs lock 6 months pre-EPC. Worth a 15-min benchmark?",
    "news_confidence": "high",
    "news_articles": [{"url":"https://example.com/article1","title":"Test article 1"},{"url":"https://example.com/article2","title":"Test article 2"}],
    "_run_id": "test",
    "_pull_date": "2026-04-30T12:00:00Z"
  }' \
  "http://YOUR_N8N_HOST:5678/webhook/clay-bess-enriched"
```

This will route to Tier 1 (news_count=5) and produce a fully-formed Slack message.
