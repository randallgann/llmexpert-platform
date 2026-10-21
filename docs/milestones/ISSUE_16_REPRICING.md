# Issue #16 — Reprice the Transcription API from measured cost

GitHub: randallgann/llmexpert-platform#16. Analysis: `PRICING_COST_ANALYSIS.md` (its cost section predates captions-first and is stale:
since 2026-10-19 most ingest is captions through the residential proxy, ≈1–2 ¢ per 40-minute captioned talk, proxy MB unmeasured
until the TC0 pilot).

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget` (rag-widget + `mcp-shim/`). **Branch:** `feat/issue16-repricing` off
`feat/tc1-public-collections` @ e8351dc (what is live; TC1 is not yet on main; never the stale local `main`).

**Trigger.** An agent was quoted $4.00 for one 40-minute talk (40 × $0.10). A keyed `query_channel` cost $8.82 on 2026-10-21 (token-metered
at the gpt-4o ×5 multiplier, 5,585 tokens → 27,925 wallet tokens).

**Owner ruling 2026-10-21 ("those numbers are good, proceed with #16"):**
| Item | Now | New |
|---|---|---|
| Standard transcription | $0.10 / min | **$0.01 / min** |
| Whisper transcription | $0.25 / min | **$0.03 / min** (tier kept) |
| Per-video minimum | 1 min | **unchanged** (1 min) |
| Cache hits | full price | **unchanged** (full price) |
| Collection query (`POST /v1/collections/{id}/query`, keyed + x402) | $0.05 flat | **$0.02 flat** |
| Channel query (`POST /v1/query`) | token-metered, gpt-4o ×5 (≈$3–9) | **$0.02 flat**, like collections |
| Public-collection query (TC1) | $0.02 | $0.02 (now equal to private; planner decides whether `PRICE_PUBLIC_QUERY_USD` stays as a separate knob) |

**Intent / fix shape (planner decides details):**
- New defaults in `src/services/pricing/pricingService.ts` (env overrides keep working).
- `/v1/query` on a channel moves from token metering to the flat query fee, billed like the collection query (same `chargeFlatFee`,
  same overshoot/uncharged policy, same spend pre-gate on the flat fee). Planner checks what else depends on the token path
  (`usage` fields in the response, `get_usage` token totals, per-key token budgets, #15 token split) and states what changes.
  The dashboard chat (non-/v1) is out of scope.
- x402: prices come from the same config; confirm `/.well-known/x402`, Bazaar metadata and the 402 amounts follow.
- MCP shim: price text in `mcp-shim/src/tools.ts` (`:67` rate card, `:386` query fee, `query_channel` description) and any snapshot
  tests. Version bump to 0.2.2 in SERVER_VERSION/package.json/lockfile/`registry/server.json` is fine; **publishing to the registry
  is a separate owner word.**
- Lead updates `openapi/openapi-v1.yaml` rate card and examples after close, and the issue's PRICING doc.

**Scope:** rag-widget `src/services/pricing/`, `src/services/v1/v1QueryService.ts`, the /v1 query controller(s), x402 pricing glue,
`mcp-shim/src` + tests. Not chat-copilot, not the transcriptor, no migration expected (say so if one is).

**Done when:** tests pin the new rate card (quote lines, x402 402 amounts, keyed and keyless); channel query charges a flat $0.02 and
no token debit; collection query $0.02; minimum and cache-hit rules unchanged; root bar lint 0 errors / ≤1168 warnings, tsc 0, jest
0 failed over the TC1 baseline (2159/13/0); mcp-shim lint/build/jest green. Live after deploy: a quote on a 40-minute video shows
$0.40; a channel query debits $0.02.

**Verify slot:** one heavy verify at a time across the rig; ask the lead. jest `--maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`.
Stage named paths only. No push, no deploy.
