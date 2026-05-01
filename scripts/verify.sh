#!/usr/bin/env bash
# verify.sh — sanity-check every external connection before first workflow run.
#
# Run from the repo root:   bash scripts/verify.sh
# Reads .env from the repo root.
#
# Each check prints OK or FAIL with a specific fix instruction.

set -u

# ── load .env ────────────────────────────────────────────────────────────────
if [[ ! -f .env ]]; then
  echo "FAIL  .env not found. Run: cp .env.example .env  and fill in values."
  exit 1
fi

# shellcheck disable=SC1091
set -a; source .env; set +a

PASS=0
FAIL=0

ok()   { echo "OK    $1"; PASS=$((PASS+1)); }
nope() { echo "FAIL  $1"; echo "      fix: $2"; FAIL=$((FAIL+1)); }

# ── 1. Supabase ──────────────────────────────────────────────────────────────
echo ""
echo "── 1/5  Supabase ──"
if [[ -z "${SUPABASE_URL:-}" || "$SUPABASE_URL" == "REPLACE_WITH_"* ]]; then
  nope "SUPABASE_URL is unset or sentineled" "Edit .env, paste your Supabase project URL (Settings → API)"
elif [[ -z "${SUPABASE_SERVICE_ROLE_KEY:-}" || "$SUPABASE_SERVICE_ROLE_KEY" == "REPLACE_WITH_"* ]]; then
  nope "SUPABASE_SERVICE_ROLE_KEY is unset or sentineled" "Edit .env, paste your service_role key (Settings → API → service_role)"
else
  CODE=$(curl -s -o /tmp/supabase_verify.json -w "%{http_code}" \
    -H "apikey: $SUPABASE_SERVICE_ROLE_KEY" \
    -H "Authorization: Bearer $SUPABASE_SERVICE_ROLE_KEY" \
    "$SUPABASE_URL/rest/v1/tec_snapshots?select=count&limit=1" || echo "000")
  if [[ "$CODE" == "200" ]]; then
    ok "Supabase reachable, tec_snapshots table exists ($SUPABASE_URL)"
  elif [[ "$CODE" == "401" ]]; then
    nope "Supabase 401 unauthorized" "service_role key is wrong; copy it again from Settings → API"
  elif [[ "$CODE" == "404" ]]; then
    nope "Supabase 404 — tec_snapshots not found" "run: psql \$SUPABASE_URL -f supabase/migrations/0001_initial.sql"
  else
    nope "Supabase returned HTTP $CODE" "check $SUPABASE_URL is the right project and tables exist"
  fi
fi

# ── 2. n8n ───────────────────────────────────────────────────────────────────
echo ""
echo "── 2/5  n8n at ${N8N_BASE_URL:-http://YOUR_N8N_HOST:5678} ──"
N8N_URL="${N8N_BASE_URL:-http://YOUR_N8N_HOST:5678}"
CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$N8N_URL/healthz" || echo "000")
if [[ "$CODE" == "200" ]]; then
  ok "n8n healthz reachable at $N8N_URL"
else
  # /healthz isn't exposed on every n8n version — fall back to root
  CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "$N8N_URL/" || echo "000")
  if [[ "$CODE" =~ ^(200|301|302|307)$ ]]; then
    ok "n8n root reachable at $N8N_URL (HTTP $CODE)"
  else
    nope "n8n unreachable at $N8N_URL (HTTP $CODE)" "check the droplet is running and the IP is right; try: curl -v $N8N_URL"
  fi
fi

# ── 3. Slack ─────────────────────────────────────────────────────────────────
echo ""
echo "── 3/5  Slack incoming webhook ──"
if [[ -z "${SLACK_WEBHOOK_URL:-}" || "$SLACK_WEBHOOK_URL" == "REPLACE_WITH_"* ]]; then
  nope "SLACK_WEBHOOK_URL is unset or sentineled" "Set up an incoming webhook for #signal-detection at api.slack.com/apps"
else
  # Slack webhook returns "ok" body on success when the JSON is valid
  RESP=$(curl -s -X POST -H 'Content-Type: application/json' \
    -d '{"text":":white_check_mark: BESS pipeline verify.sh — connection OK"}' \
    "$SLACK_WEBHOOK_URL" || echo "")
  if [[ "$RESP" == "ok" ]]; then
    ok "Slack webhook works — check #signal-detection for the test message"
  else
    nope "Slack webhook returned unexpected response: $RESP" "verify the webhook URL is correct and the channel is #signal-detection"
  fi
fi

# ── 4. TED API ───────────────────────────────────────────────────────────────
echo ""
echo "── 4/5  TED API ──"
if [[ -z "${TED_API_KEY:-}" || "$TED_API_KEY" == "REPLACE_WITH_"* ]]; then
  nope "TED_API_KEY is unset or sentineled" "Register at https://ted.europa.eu (EU Login) and request API access"
else
  CODE=$(curl -s -o /tmp/ted_verify.json -w "%{http_code}" --max-time 8 \
    -X POST -H "Content-Type: application/json" \
    -H "X-API-Key: $TED_API_KEY" \
    -d '{"query":"classification-cpv=09310000","limit":1,"fields":["publication-number"]}' \
    "https://api.ted.europa.eu/v3/notices/search" || echo "000")
  if [[ "$CODE" == "200" ]]; then
    ok "TED API responded (HTTP 200)"
  elif [[ "$CODE" == "401" || "$CODE" == "403" ]]; then
    nope "TED API auth failed (HTTP $CODE)" "the API key in .env is wrong or expired; regenerate at ted.europa.eu"
  else
    nope "TED API returned HTTP $CODE" "TED occasionally rate-limits; retry in 60s. If persistent, check API status at ted.europa.eu"
  fi
fi

# ── 5. Clay inbound webhook ──────────────────────────────────────────────────
echo ""
echo "── 5/5  Clay inbound webhook ──"
if [[ -z "${CLAY_INBOUND_WEBHOOK_URL:-}" || "$CLAY_INBOUND_WEBHOOK_URL" == "REPLACE_WITH_"* ]]; then
  nope "CLAY_INBOUND_WEBHOOK_URL is unset or sentineled" "In Clay → BESS_developers → Add data → Webhook, copy the URL"
else
  CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 8 \
    -X POST -H 'Content-Type: application/json' \
    -d '{"project_id":"TEC-VERIFY-0001","developer":"verify.sh test","mw":1,"connection_date":"2028-01-01","tec_status":"Test","_run_id":"verify","_pull_date":"2026-04-30T00:00:00Z"}' \
    "$CLAY_INBOUND_WEBHOOK_URL" || echo "000")
  if [[ "$CODE" =~ ^(200|201|202|204)$ ]]; then
    ok "Clay webhook accepted test payload (HTTP $CODE) — check Clay BESS_developers table for a 'verify.sh test' row"
  else
    nope "Clay webhook returned HTTP $CODE" "check CLAY_INBOUND_WEBHOOK_URL is correct; webhooks are revealed in Clay → table → Add data → Webhook"
  fi
fi

# ── summary ──────────────────────────────────────────────────────────────────
echo ""
echo "══════════════════════════════════════════════════════════════"
echo "  verify.sh complete:  $PASS passed   $FAIL failed"
echo "══════════════════════════════════════════════════════════════"
if [[ $FAIL -gt 0 ]]; then
  echo "Fix the failures above before running the workflow."
  exit 1
fi
echo "All five connections OK. You can now click Manual Trigger in n8n."
