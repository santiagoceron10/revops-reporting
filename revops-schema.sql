-- RevOps · Metrics Commentary Agent — schema + seed (Postgres 16)
-- Idempotent: safe to re-run to reset the demo between takes.
-- DB: revops | user: n8n | reached by n8n at host "n8n-postgres" port 5432 (shared docker network).
-- No secrets in this file. Create the Postgres credential in the n8n UI.
--
-- This agent REUSES the shared `opportunities` mock CRM (same shape as the reference
-- Deal Risk agent) and adds its own output table `metrics_reports`. The seed here is
-- tuned differently: it spans TWO periods — current quarter vs prior quarter — so the
-- agent can compute period-over-period metrics and their deltas.
--
-- Dates are computed relative to CURRENT_DATE so the two periods line up every time
-- you reset — the demo tells the same story on every seed.
--
-- Windows the Code node uses (relative to today):
--   current quarter = close/created within the last 90 days      [today-90 .. today]
--   prior quarter   = close/created 90–180 days ago              [today-180 .. today-90)
--   close_date drives bookings / win_rate / avg_deal_size / deal_count
--   created_date drives pipeline_created
--
-- The seed is tuned so a story emerges: BOOKINGS UP but WIN RATE DOWN
-- (bigger, harder-fought deals — closing more revenue while converting a smaller share).

BEGIN;

DROP TABLE IF EXISTS metrics_reports CASCADE;
DROP TABLE IF EXISTS opportunities CASCADE;

-- Same shape as the reference agent's mock CRM (shared `opportunities` slice).
CREATE TABLE opportunities (
  id                  serial PRIMARY KEY,
  name                text    NOT NULL,               -- e.g. "Acme — Platform Expansion"
  account             text    NOT NULL,
  owner_rep           text    NOT NULL,
  stage               text    NOT NULL,               -- Discovery / Demo / Proposal / Negotiation / ClosedWon / ClosedLost
  amount              numeric NOT NULL DEFAULT 0,
  created_date        date    NOT NULL,               -- drives pipeline_created (by period)
  close_date          date    NOT NULL,               -- drives bookings / win_rate (by period)
  last_activity_date  date,                            -- most recent touch (unused by this agent; kept for shared shape)
  days_in_stage       int     NOT NULL DEFAULT 0,     -- unused here; kept for shared shape
  champion_identified boolean NOT NULL DEFAULT false, -- unused here; kept for shared shape
  competitor          text,                            -- nullable
  next_step           text,                            -- nullable
  pushed_count        int     NOT NULL DEFAULT 0       -- unused here; kept for shared shape
);

-- Output / audit table for this agent (the "before & after" the demo shows).
CREATE TABLE metrics_reports (
  id               serial PRIMARY KEY,
  created_at       timestamptz NOT NULL DEFAULT now(),
  period_label     text NOT NULL,                      -- e.g. "Current quarter vs prior quarter"
  bookings         numeric,                            -- current-period bookings (Σ ClosedWon amount)
  win_rate         numeric,                            -- current-period win rate (0..1)
  avg_deal_size    numeric,                            -- current-period avg won deal size
  deal_count       int,                                -- current-period won count
  pipeline_created numeric,                            -- current-period pipeline created (Σ amount created in period)
  bookings_delta   numeric,                            -- current − prior (absolute)
  win_rate_delta   numeric,                            -- current − prior (fraction points)
  commentary       text,                               -- LLM (gemma3:4b) — or templated fallback
  drivers          jsonb,                              -- LLM — the biggest movers, with direction
  watch_items      jsonb                               -- LLM — what to watch next period
);

-- ---------------------------------------------------------------------------
-- Seed — two periods, tuned so the numbers tell a story.
--
--                     PRIOR quarter        CURRENT quarter
--   bookings (won Σ)   105,000              160,000     ▲ +55,000 (+52%)
--   win rate           3/4 = 75%            3/6 = 50%   ▼ −25 pts  (bigger deals, lower conversion)
--   avg deal size      35,000               ~53,333     ▲ up (chasing larger deals)
--   deal_count (won)   3                    3           = flat
--   pipeline created   180,000              410,000     ▲ up (more new pipeline generated)
-- ---------------------------------------------------------------------------

-- ===== PRIOR QUARTER — closed ~90–180 days ago (3 won, 1 lost) =====
INSERT INTO opportunities
  (name, account, owner_rep, stage, amount, created_date, close_date, last_activity_date, days_in_stage, champion_identified, competitor, next_step, pushed_count)
VALUES
  ('Northwind — Analytics Rollout', 'Northwind Traders', 'Dana Reyes', 'ClosedWon', 40000,
   CURRENT_DATE - 165, CURRENT_DATE - 120, CURRENT_DATE - 120, 0, true, NULL, 'Won — kickoff scheduled', 0),
  ('Contoso — Platform Seats', 'Contoso', 'Sam Ortega', 'ClosedWon', 35000,
   CURRENT_DATE - 160, CURRENT_DATE - 115, CURRENT_DATE - 115, 0, true, NULL, 'Won — onboarding', 0),
  ('Fabrikam — Data Suite', 'Fabrikam', 'Priya Nair', 'ClosedWon', 30000,
   CURRENT_DATE - 155, CURRENT_DATE - 110, CURRENT_DATE - 110, 0, true, NULL, 'Won — provisioning', 0),
  ('Tailspin — Integration', 'Tailspin Toys', 'Dana Reyes', 'ClosedLost', 25000,
   CURRENT_DATE - 150, CURRENT_DATE - 100, CURRENT_DATE - 105, 0, false, 'Initech', 'Lost — budget frozen', 1);

-- ===== CURRENT QUARTER — closed within the last 90 days (3 won, 3 lost) =====
INSERT INTO opportunities
  (name, account, owner_rep, stage, amount, created_date, close_date, last_activity_date, days_in_stage, champion_identified, competitor, next_step, pushed_count)
VALUES
  ('Acme — Platform Expansion', 'Acme Corp', 'Dana Reyes', 'ClosedWon', 60000,
   CURRENT_DATE - 80, CURRENT_DATE - 40, CURRENT_DATE - 40, 0, true, NULL, 'Won — expansion booked', 0),
  ('Globex — ERP Add-on', 'Globex', 'Sam Ortega', 'ClosedWon', 55000,
   CURRENT_DATE - 75, CURRENT_DATE - 35, CURRENT_DATE - 35, 0, true, NULL, 'Won — SOW signed', 0),
  ('Umbrella — Warehouse Seats', 'Umbrella Inc', 'Priya Nair', 'ClosedWon', 45000,
   CURRENT_DATE - 70, CURRENT_DATE - 30, CURRENT_DATE - 30, 0, true, NULL, 'Won — rollout planned', 0),
  ('Initech — Compliance Suite', 'Initech', 'Sam Ortega', 'ClosedLost', 40000,
   CURRENT_DATE - 78, CURRENT_DATE - 38, CURRENT_DATE - 42, 0, false, 'Pied Piper', 'Lost — chose competitor', 2),
  ('Hooli — Search Migration', 'Hooli', 'Priya Nair', 'ClosedLost', 30000,
   CURRENT_DATE - 72, CURRENT_DATE - 28, CURRENT_DATE - 33, 0, false, 'Pied Piper', 'Lost — no decision', 1),
  ('Soylent — Data Platform', 'Soylent Co', 'Dana Reyes', 'ClosedLost', 20000,
   CURRENT_DATE - 68, CURRENT_DATE - 25, CURRENT_DATE - 30, 0, false, NULL, 'Lost — deprioritized', 0);

-- ===== OPEN — still in flight (contribute to pipeline_created by created_date) =====
INSERT INTO opportunities
  (name, account, owner_rep, stage, amount, created_date, close_date, last_activity_date, days_in_stage, champion_identified, competitor, next_step, pushed_count)
VALUES
  ('Stark — R&D Pilot', 'Stark Industries', 'Sam Ortega', 'Proposal', 90000,
   CURRENT_DATE - 50, CURRENT_DATE + 30, CURRENT_DATE - 4, 12, true, NULL, 'Technical validation booked', 0),
  ('Wayne — Security Platform', 'Wayne Enterprises', 'Priya Nair', 'Negotiation', 70000,
   CURRENT_DATE - 20, CURRENT_DATE + 20, CURRENT_DATE - 2, 8, true, NULL, 'Redlines with legal', 0),
  ('Wonka — Loyalty Rollout', 'Wonka Industries', 'Dana Reyes', 'Demo', 50000,
   CURRENT_DATE - 130, CURRENT_DATE + 45, CURRENT_DATE - 9, 20, false, NULL, 'Second demo scheduled', 0);

COMMIT;

-- Quick verification of the two-period split the Code node computes:
-- WITH b AS (
--   SELECT
--     CASE WHEN close_date >= CURRENT_DATE - 90 THEN 'current'
--          WHEN close_date >= CURRENT_DATE - 180 THEN 'prior' END AS period,
--     stage, amount
--   FROM opportunities
--   WHERE stage IN ('ClosedWon','ClosedLost')
-- )
-- SELECT period,
--        SUM(amount) FILTER (WHERE stage='ClosedWon')                AS bookings,
--        COUNT(*)    FILTER (WHERE stage='ClosedWon')                AS won,
--        COUNT(*)    FILTER (WHERE stage='ClosedLost')               AS lost
-- FROM b WHERE period IS NOT NULL GROUP BY period ORDER BY period DESC;
