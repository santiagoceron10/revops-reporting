# Metrics Commentary Agent — Design (agent #5)

**Function:** Reporting & metrics · **Repo:** `revops-reporting` (public)
**Status:** ✅ System architecture & design + reference implementation — a complete, documented build you can deploy on your own stack (see setup below). Clones the proven 8-node RevOps template from `revops-deal-review` (same skeleton; only the SQL / Code logic / LLM prompt change). Reuses the shared **`opportunities`** mock CRM.

**Same stack:** n8n (Docker) + PostgreSQL (`revops` DB) + local Ollama `gemma3:4b`. No external CRM/BI/API — every place a real Salesforce/HubSpot/warehouse/Slack would connect is a labeled **mock swap-point**.

> This agent ships as a **reusable reference implementation**: the workflow and schema are authored to be correct and importable, ready to run on your own stack (no live DB or model call was used in authoring). The reference agent (`revops-deal-review`) documents the same build pattern end-to-end.

---

## 1. What the Metrics Commentary agent does
Turns the period's raw sales numbers into a **board-ready narrative**. It computes current-vs-prior-period metrics straight from the pipeline — **bookings, win rate, average deal size, deal count, pipeline created** — and their deltas, then has the **local LLM** write an executive commentary: what moved, the likely why, and what to watch.

**Trigger → Fetch → Compute metrics + deltas (Code) → Reason (LLM) → Parse + Fallback → Log + Compose → Notify (mock)** — the shared template, with only the three swap-points changed.

## 2. The template it clones (unchanged skeleton)
```
[Manual Trigger] → [Postgres: SELECT] → [Code: logic] → [HTTP: Ollama gemma3:4b]
   → [Code: parse + fallback] → [Postgres: INSERT] → [Set: compose] → [NoOp: mock notify]
```
Ollama is reached from the n8n container at `http://host.docker.internal:11434/api/generate`, `format:json`, `temperature 0.2`, `onError:continueRegularOutput`. Postgres nodes carry the placeholder credential `PLACEHOLDER_SELECT_IN_UI` (you pick the real credential in the n8n UI). **Only three things change per agent: the SQL, the Code logic, and the LLM prompt.**

## 3. Data (Postgres `revops`)

### 3a. Reuse `opportunities` (shared mock CRM — same shape as the reference agent)
| col | type | notes |
|-----|------|-------|
| id | serial PK | |
| name | text | e.g. "Acme — Platform Expansion" |
| account | text | |
| owner_rep | text | |
| stage | text | Discovery / Demo / Proposal / Negotiation / ClosedWon / ClosedLost |
| amount | numeric | |
| created_date | date | **drives pipeline_created** (by period) |
| close_date | date | **drives bookings / win_rate** (by period) |
| last_activity_date | date | unused here (kept for shared shape) |
| days_in_stage | int | unused here |
| champion_identified | bool | unused here |
| competitor | text null | |
| next_step | text null | |
| pushed_count | int | unused here |

The **seed** is tuned differently from the reference agent: it spans **two periods — current quarter vs prior quarter** — with a realistic mix of **ClosedWon / ClosedLost / open**, varied amounts and `close_date`/`created_date` (all `CURRENT_DATE`-relative), so both periods compute from the data and a story emerges.

### 3b. New `metrics_reports` (output / audit)
| col | type |
|-----|------|
| id | serial PK |
| created_at | timestamptz default now() |
| period_label | text |
| bookings | numeric |
| win_rate | numeric (0..1) |
| avg_deal_size | numeric |
| deal_count | int |
| pipeline_created | numeric |
| bookings_delta | numeric (current − prior) |
| win_rate_delta | numeric (fraction points) |
| commentary | text (LLM — or fallback) |
| drivers | jsonb (LLM) |
| watch_items | jsonb (LLM) |

## 4. The metrics logic (Code node — swap-point 2 of 3)
Windows relative to `today`: **current** = `[today-90, today]`, **prior** = `[today-180, today-90)`. `close_date` drives the won/lost metrics; `created_date` drives pipeline created. For each period:

| metric | definition |
|--------|-----------|
| bookings | Σ amount of `ClosedWon` closed in the period |
| win_rate | won ÷ (won + lost) |
| avg_deal_size | bookings ÷ won count |
| deal_count | won count |
| pipeline_created | Σ amount of deals **created** in the period |

Then **deltas** (absolute and %) for each. The node emits one metrics object (current + prior + deltas) plus a compact **facts block** that grounds the prompt.

## 5. LLM reasoning (Ollama / gemma3:4b — swap-point 3 of 3)
Give the model both periods' metrics + deltas and require **strict JSON only**:
```json
{ "commentary": "3-4 sentence exec narrative: what changed vs last period and the likely why",
  "drivers": ["the 2-3 biggest movers, with direction"],
  "watch_items": ["what to watch next period"] }
```
Low temperature; instruction: **"explain only from the numbers given; don't invent causes."**
**Fallback:** on any parse failure the Code node synthesizes the commentary, drivers, and watch-items directly from the computed deltas — so a run always completes with a usable narrative.

## 6. Output
- **INSERT** one `metrics_reports` row (`drivers`/`watch_items` cast `::jsonb`).
- **Compose** a readable brief: headline metrics + deltas · commentary · drivers · watch items.
- **NoOp mock notify** — the swap-point for "post to the leadership channel / email the QBR blurb."

## 7. The seed story (why these numbers)
Tuned so a clear narrative falls out of the data:

| metric | prior quarter | current quarter | delta |
|--------|---------------|-----------------|-------|
| bookings | $105,000 | $160,000 | **▲ +52%** |
| win rate | 75% (3/4) | 50% (3/6) | **▼ −25 pts** |
| avg deal size | $35,000 | ~$53,333 | ▲ up |
| deal count (won) | 3 | 3 | = flat |
| pipeline created | $180,000 | $410,000 | ▲ up |

→ **Bookings up, win rate down**: bigger, harder-fought deals — more revenue closed while converting a smaller share. The commentary should name both moves; the watch-item should flag the win-rate slide.

## 8. Illustrative behavior (NOT tests run — placeholder)
| # | Situation | Expected |
|---|-----------|----------|
| A | Bookings up, win rate down (this seed) | Commentary flags the mix; drivers name both moves; watch-item = win-rate slide |
| B | Flat period | Concise "steady" narrative, no invented drama |
| C | Non-JSON LLM response | Templated fallback synthesized from the deltas; run still completes |

## 9. Success criteria (authoring only)
- `metrics_reports` + a **two-period** `opportunities` seed in an idempotent `revops-schema.sql`.
- 8-node workflow cloned from the template; the three swap-points commented (FETCH / METRICS LOGIC / PROMPT).
- Exported `metrics-commentary-agent.workflow.json` + `revops-schema.sql`; published public `revops-reporting`; added to the profile "RevOps Agents" grouping.
- **No execution / no testing.**

## 10. Out of scope
Real BI/warehouse integration; multi-team/segment breakdowns; charts; any live run.
