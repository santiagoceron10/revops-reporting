<!-- PUBLIC, publish-ready README for the `revops-reporting` GitHub repo.
     Image paths point to assets/. -->

# Metrics Commentary Agent — an AI teammate that turns the quarter's numbers into a board-ready narrative

**Built by [SC Agentic Solutions](#about-sc-agentic-solutions) — we turn business bottlenecks into working AI automations.**

Every leadership review starts the same way: someone exports the pipeline, pivots it against last quarter, and then spends an hour writing the *story* — bookings are up, but win rate slipped; deal sizes grew; new pipeline is healthy. This agent does the arithmetic **and** the narrative. It computes current-vs-prior-period metrics straight from the pipeline, then uses a **local AI model** to write the executive commentary: what moved, the likely why, and what to watch — and logs it all.

It's agent **#5** in a series of small, focused RevOps automations that share one skeleton: fetch from the CRM, do the deterministic work in code, reason with a private local LLM, log, notify. This one clones the [Deal Risk reference agent](https://github.com/santiagoceron10/revops-deal-review) and swaps only the SQL, the logic, and the prompt.

> **Demo project — ships as a template/scaffold.** It runs entirely on your machine — [n8n](https://n8n.io) + PostgreSQL in Docker and a local [Ollama](https://ollama.com) model. **No cloud, no API keys, no data leaves your laptop.** The CRM is a mock Postgres database; every place a real Salesforce/HubSpot/warehouse/Slack would plug in is a labeled swap-point. This repo is authored to be correct and importable but is **published as a scaffold — not run or tested end-to-end** (the reference agent is the proven build).

![Metrics Commentary Agent — workflow blueprint](assets/blueprint.png)

## What it does

Run the trigger and it:

1. **Computes the period metrics** — bookings, win rate, average deal size, deal count, and pipeline created — for the **current quarter** and the **prior quarter**, plus the deltas between them.
2. **Reasons** with a local `gemma3:4b` model: a 3-4 sentence executive commentary grounded *only* in those numbers, the 2-3 biggest movers (with direction), and what to watch next period.
3. **Logs** a `metrics_reports` row to the database (the audit trail / QBR blurb).
4. **Notifies** — a mock step today, a one-node swap for Slack or email tomorrow.

If the model ever returns something unparseable, the workflow **falls back** to a commentary synthesized from the computed deltas, so a run never breaks mid-review.

### The metrics (computed deterministically, in code)

| Metric | Definition |
|--------|-----------|
| Bookings | Σ amount of `ClosedWon` deals that closed in the period |
| Win rate | won ÷ (won + lost) |
| Avg deal size | bookings ÷ won count |
| Deal count | number of won deals |
| Pipeline created | Σ amount of deals **created** in the period |

Periods are derived from the deal dates relative to today: **current quarter** = the last 90 days, **prior quarter** = the 90 days before that. `close_date` drives the won/lost metrics; `created_date` drives pipeline created. The code emits both periods and every delta — that exact set of numbers is all the LLM is allowed to explain from.

### The story the demo tells

The seed is tuned so a real narrative falls out of the data:

| Metric | Prior quarter | Current quarter | Move |
|--------|--------------:|----------------:|------|
| Bookings | $105,000 | $160,000 | ▲ **+52%** |
| Win rate | 75% | 50% | ▼ **−25 pts** |
| Avg deal size | $35,000 | ~$53,333 | ▲ up |
| Deal count (won) | 3 | 3 | = flat |
| Pipeline created | $180,000 | $410,000 | ▲ up |

**Bookings up, win rate down** — the team is closing bigger, harder-fought deals: more revenue, but a smaller share of what it worked. Good commentary names *both* moves and flags the win-rate slide as the thing to watch.

## How it works

```
Run  →  Fetch opportunities (Postgres)  →  Compute metrics + deltas (code)  →  Reason (local LLM)
     →  Log metrics report (Postgres)   →  Compose brief  →  Notify (mock)
```

Built in **n8n**, a visual workflow tool, so the logic is transparent and editable without touching code. Three parts are deliberately isolated as the "swap-points" you'd change to build a different RevOps agent from this same template: **the SQL** (what you fetch), **the metrics logic** (the Code node), and **the LLM prompt**. The reasoning step calls a **local** model over HTTP (`http://host.docker.internal:11434` — n8n-in-Docker reaching Ollama on the host), asking for strict JSON so the result parses cleanly. Private and offline by design.

## Run it yourself

> This agent is published as a **scaffold** — the workflow and schema are authored to import cleanly, but it hasn't been run end-to-end here. The steps below are the same ones the reference agent uses; treat this as the starting point for your own build.

**Prerequisites:** [Docker](https://www.docker.com/products/docker-desktop/) and [Ollama](https://ollama.com) with the `gemma3:4b` model (`ollama pull gemma3:4b`).

```bash
# 1. Start Postgres (the mock CRM) and n8n on a shared network
docker network create sc-agentic
docker run -d --name n8n-postgres --network sc-agentic \
  -e POSTGRES_USER=n8n -e POSTGRES_PASSWORD=<choose-one> -e POSTGRES_DB=revops \
  -p 5432:5432 postgres:16
docker run -d --name n8n --network sc-agentic -p 5678:5678 \
  -v n8n_data:/home/node/.n8n docker.n8n.io/n8nio/n8n

# 2. Load the schema + seed (two periods: current quarter vs prior quarter)
docker exec -i n8n-postgres psql -U n8n -d revops < revops-schema.sql

# 3. Make Ollama reachable from the n8n container (it must listen beyond localhost)
#    Set OLLAMA_HOST=0.0.0.0 and restart Ollama, then confirm from inside n8n:
docker exec n8n wget -qO- http://host.docker.internal:11434/api/tags
```

Then in n8n (`http://localhost:5678`): **Import from File → `metrics-commentary-agent.workflow.json`**, create a Postgres credential (host `n8n-postgres`, port `5432`, db `revops`, user `n8n`, your password, SSL off) and select it on the two Postgres nodes, then run the **Run metrics commentary** trigger. Inspect the result in the `metrics_reports` table.

## Tech stack

n8n (workflow engine) · PostgreSQL (mock CRM) · Ollama + `gemma3:4b` (local, private reasoning) · Docker · designed and built with **Claude** — Claude (as orchestrator) designed the flow and this documentation; Claude Code (as executor) built the workflow, schema, and blueprint.

See **[DESIGN.md](DESIGN.md)** for the full design — schema, metrics, prompt, and the seed story.

## About SC Agentic Solutions

SC Agentic Solutions helps businesses go **from prototype to reality** with practical AI automations — the kind that save hours every week, not science projects. We design the workflow with you, build it, and hand you something that runs.

**Want an automation like this for your business?** Let's talk — reach out through GitHub.

---
*Part of the SC Agentic Demos portfolio — a growing set of AI-automation demos for business. Agent #5 in the RevOps series; clones the [Deal Risk reference build](https://github.com/santiagoceron10/revops-deal-review).*
