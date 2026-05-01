# Clay setup

Clay tables can't be provisioned via API, so this is the manual setup. ~25 minutes.

The architecture went through some iteration during build — these are the **final** column definitions and quirks worth knowing.

## 1. Create the table

Clay → New table → Name: **`BESS_developers`**.

Source: **Webhook**. Copy the inbound webhook URL — that's `CLAY_INBOUND_WEBHOOK_URL` in `.env`.

Send a test row from terminal so Clay auto-detects the schema:

```bash
curl -X POST -H 'Content-Type: application/json' \
  -d '{
    "project_id": "TEC-TEST-0001",
    "developer": "Test BESS Co Ltd",
    "mw": 250,
    "connection_date": "2028-06-30",
    "tec_status": "Offered",
    "_run_id": "manual-test",
    "_pull_date": "2026-04-30T12:00:00Z"
  }' \
  "PASTE_YOUR_CLAY_WEBHOOK_URL_HERE"
```

Confirm the schema. The 7 webhook fields are now Clay columns.

## 2. Enrichment columns (in this order)

### Column: `Domain` (Find Company Domain)

- Add column → **Find Company Domain**
- Input: `{{Developer}}`
- Default settings.

This often returns `service.gov.uk` for obscure UK SPVs (Companies House catch-all). That's why we add the AI fallback below.

### Column: `LinkedIn URL` (Find Company LinkedIn)

- Add column → **Find Company LinkedIn**
- Input: `{{Developer}}` (and `{{Domain}}` if asked)
- Conditional: only run if `Domain` is not empty (saves credits)

### Column: `Company Domain` (Claygent — domain AI fallback)

- Add column → **Claygent** / **Run AI**
- Model: GPT-4o-mini
- **Run condition: ALWAYS RUN** (do NOT make this conditional — see "Quirks" section)
- Prompt:
  ```
  Find the official website domain for the UK company "{{ developer }}".
  Skip and return "unknown" if:
  - The company is a holding/SPV with no public website
  - The only result is a Companies House page or a gov.uk registration
  Otherwise return ONLY the bare domain (example.co.uk). No protocol, no slashes, no extra text.
  ```
- Output: simple text response (default schema)

### Column: `UK BESS News` (Claygent — news research, JSON Schema mode)

- Add column → **Claygent** / **Run AI**
- Model: GPT-4o-mini
- **Output format: JSON Schema** (NOT default Fields). Paste this schema:
  ```json
  {
    "type": "object",
    "properties": {
      "count": {
        "type": "integer",
        "minimum": 0,
        "maximum": 10
      },
      "articles": {
        "type": "array",
        "maxItems": 5,
        "items": {
          "type": "object",
          "properties": {
            "url": { "type": "string" },
            "title": { "type": "string" },
            "date": { "type": "string", "description": "YYYY-MM" },
            "one_line_summary": { "type": "string" }
          },
          "required": ["url", "title", "one_line_summary"]
        }
      },
      "outreach_hook": { "type": "string" },
      "confidence": {
        "type": "string",
        "enum": ["high", "medium", "low", "none"]
      }
    },
    "required": ["count", "articles", "outreach_hook", "confidence"]
  }
  ```
- Prompt:
  ```
  Research news from the past 12 months about UK battery storage / BESS projects developed by "{{ developer }}".

  Look at:
  - The company's own press releases or LinkedIn posts
  - UK BESS industry news (Energy Storage News, Solar Power Portal, reNews, Current±, BEST Magazine)
  - Local news for the specific connection site if mentioned
  - Companies House filings if relevant

  Quality rules:
  - Only include articles you are confident are about THIS specific developer's BESS work
  - Skip articles that just mention the company tangentially or use the company name as a generic phrase

  WRITING outreach_hook:
  Write the OPENING LINE of a cold email from a BMS (Battery Management System) software vendor's SDR to the VP of Project Development at this BESS developer.
  Vendor's value prop: "We help BMS vendors get specified into BESS projects 18-24 months before EPC selection — when developers can still influence the spec."

  Format: [observation about news] + [implication for BMS spec timing] + [soft CTA]
  - 25-40 words total
  - Peer-tone (executive-to-executive)
  - Reference the SPECIFIC news event you found
  - Low-friction question (NOT "let's hop on a call")

  For confidence:
  - "high" = multiple unambiguous sources within last 6 months
  - "medium" = 1-2 sources or older but solid
  - "low" = tangential mentions only
  - "none" = nothing genuinely relevant

  If confidence is "none", return count=0, articles=[], outreach_hook="" — n8n will compose a Tier 3 fallback hook from TEC data alone.
  ```

Clay will create separate columns for the scalar properties (e.g. `UK BESS News count`, `UK BESS News outreach_hook`, `UK BESS News confidence`). The `articles` array stays nested in the parent `UK BESS News` column.

## 3. The HTTP API outbound column (the load-bearing piece)

- Add column → **HTTP API**
- Method: **POST**
- URL: `http://YOUR_N8N_HOST:5678/webhook/clay-bess-enriched` (replace with your n8n production webhook URL — see `n8n/IMPORT.md` § D)
- Headers: `Content-Type: application/json`
- **Body section: gear icon ⚙️ → switch from "Text with tokens" to "Formula" mode**

### Body formula (paste in Formula mode)

```
"{\n" +
"  \"project_id\": \"" + Clay.formatForJSON({{Project Id}}) + "\",\n" +
"  \"developer\": \"" + Clay.formatForJSON({{Developer}}) + "\",\n" +
"  \"mw\": \"" + Clay.formatForJSON({{Mw}}) + "\",\n" +
"  \"connection_date\": \"" + Clay.formatForJSON({{Connection Date}}) + "\",\n" +
"  \"tec_status\": \"" + Clay.formatForJSON({{Tec Status}}) + "\",\n" +
"  \"domain\": \"" + Clay.formatForJSON({{Domain}}) + "\",\n" +
"  \"company_domain\": \"" + Clay.formatForJSON({{Company Domain}}?.response) + "\",\n" +
"  \"news_count\": " + Clay.formatForJSON({{UK BESS News}}?.count) + ",\n" +
"  \"news_hook\": \"" + Clay.formatForJSON({{UK BESS News}}?.outreach_hook) + "\",\n" +
"  \"news_confidence\": \"" + Clay.formatForJSON({{UK BESS News}}?.confidence) + "\",\n" +
"  \"news_articles\": " + Clay.formatForJSON({{UK BESS News}}?.articles || []) + ",\n" +
"  \"recent_news_count\": 0,\n" +
"  \"bms_jobs_count\": 0,\n" +
"  \"tec_entries_count\": 1,\n" +
"  \"signal_summary\": \"" + Clay.formatForJSON({{Developer}}) + " — " + Clay.formatForJSON({{Mw}}) + "MW BESS, COD " + Clay.formatForJSON({{Connection Date}}) + "\",\n" +
"  \"clay_record_url\": \"\",\n" +
"  \"_run_id\": \"" + Clay.formatForJSON({{Run Id}}) + "\",\n" +
"  \"_pull_date\": \"" + Clay.formatForJSON({{Pull Date}}) + "\"\n" +
"}"
```

When inserting the chips, use Clay's `{{` autocomplete. Critical chip references:
- `{{Company Domain}}?.response` — the AI Claygent column's default `response` property
- `{{UK BESS News}}?.count`, `?.outreach_hook`, `?.confidence`, `?.articles` — properties of the JSON Schema output object

### Run condition

Set HTTP API run condition to: **`Developer` is not blank** (everything else can be empty — Formula mode handles blanks).

## 4. Test

"Try on 5 rows" at the bottom of the HTTP API editor → previews the JSON body for 5 rows. Inspect for valid JSON.

Save → right-click HTTP API column → Run.

n8n receives the webhook → fires Stage 5–8 → Slack message lands.

---

## Quirks worth knowing (lessons from the build)

These tripped us up; documenting so future-you doesn't hit them again.

### "Some inputs missing" / "Run condition not met"

In **"Text with tokens"** body mode, every `{{chip}}` is treated as REQUIRED. If any chip's value is blank for a row, Clay refuses to fire and shows "Some inputs missing".

Worse: when an upstream column has a conditional run that wasn't met, Clay populates the cell with the literal status string `"Run condition not met"`. The body validator treats this as a missing input.

**Fix: switch the body to Formula mode**. Formula mode evaluates dynamically and treats blanks as empty strings.

### `JSON.stringify` doesn't work in Clay formulas

Clay's formula language looks JS-like (`+` for concat, `?.` optional chaining, function calls) but does NOT expose `JSON.stringify`. Use `Clay.formatForJSON()` instead — Clay's built-in JSON-escape utility. It handles strings, numbers, arrays, and objects correctly.

### JSON Schema output: scalars split, arrays stay nested

When a Claygent column uses JSON Schema with mixed scalar + array properties:
- Scalar properties (string, number, enum) → become individual sortable columns (`Column Name <property>`)
- Array properties → stay nested inside the parent column, accessible via `{{Parent}}?.array_property`

So `count`, `outreach_hook`, `confidence` are top-level columns; `articles` is nested.

### Conditional run on AI columns is risky

If you set a Claygent column to "only run when X is blank", any row where X is non-blank gets the literal `"Run condition not met"` value — which then breaks downstream HTTP API columns in chip mode.

**Two safe patterns:**
1. Always run the column, instruct the AI to return a sentinel like `"unknown"` or `"skipped"` when input doesn't warrant work
2. Wrap downstream chip references in formula-mode `IF(ISBLANK(...))` checks

### Formula mode is bulletproof; chip mode is fragile

For any HTTP API column with more than 5 chips that might be blank for some rows, **always use Formula mode**. The 30 seconds of formula writing saves hours of "Some inputs missing" debugging.

### n8n webhook URL gotcha

n8n exposes TWO URLs per webhook trigger:
- Test URL (`/webhook-test/path`) — only fires after clicking "Listen for test event" in n8n editor
- Production URL (`/webhook/path`) — always fires when workflow is Active

Always use the **Production URL** in Clay's HTTP API column. And ensure n8n workflow is **Active** (top-right toggle).

### Cost per row

| Column | Credits |
|---|---|
| Domain | 1 |
| LinkedIn URL | 1 |
| Company Domain (Claygent, GPT-4o-mini) | ~3 |
| UK BESS News (Claygent, GPT-4o-mini) | ~5 |
| HTTP API | 0 |
| **Total** | **~10/row** |

At 10 developers/week capped at Stage 4 in n8n: ~$0.10–0.20/week at Pro pricing.
