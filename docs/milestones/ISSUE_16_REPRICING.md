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

## §1 Investigation (planner, 2026-10-21, read-only at rag-widget e8351dc / 4db4d02)

- **Rate card lives in one place.** `src/services/pricing/pricingService.ts:50-55` `DEFAULT_PRICING` (standard 100_000, whisper
  250_000, query 50_000, public query 20_000 micros); env `PRICE_INGEST_STANDARD_USD_PER_MIN`, `PRICE_INGEST_WHISPER_USD_PER_MIN`,
  `PRICE_QUERY_USD`, `PRICE_PUBLIC_QUERY_USD` override at call time. Minimum (`billableMinutes`, max(1, ceil(s/60))) and the
  cache-hit rule (cache is not a pricing input, `priceIngest` docblock) need no change. The repo's manifests and compose files set
  **no** `PRICE_*` env (grep of `kubernetes/`, `docker-compose*.yml`), so the new defaults are what ships. Whether the live
  Deployment carries a `PRICE_*` env added outside git is **not verified** (no kubectl from the rig): the deploy checklist should
  include `kubectl -n rag-widget get deploy api-service -o yaml | grep PRICE_` (expect nothing).
- **Every price consumer reads that config.** Quotes and ingest debits: `ingestJobService.ts:461,701`. x402: transcribe 402s carry
  the quote's `price_usd_micros` as the atomic amount (`x402Protocol.ts:81-94`; USDC 6 decimals = micros); the collection-query
  402 uses `queryFeeFor(collection, loadPricingConfig())` (`x402Payment.ts:241-256`). `/.well-known/x402` and the Bazaar metadata
  list routes and descriptions only, no amounts (`x402WellKnownController.ts:9-10,31-32`). So x402 follows the new defaults with no
  x402 code change; only test expectations move.
- **The channel query is the token path.** `POST /v1/query` (`v1QueryController.ts:65`) and `POST /v1/chat`
  (`v1ChatController.ts:86`) call `v1QueryService.query` without `billing`, i.e. `'tokens'`: `consumeTokensWithMultiplier(channel.userId,
  in+out, V1_QUERY_MODEL_ID…)` then `usage.cost_usd = tokensToUsd(tokensConsumed)` (`v1QueryService.ts:281-315`). That is the
  $8.82 (27,925 wallet tokens × $0.316/1k). The collection route (`v1CollectionController.ts:373-378`, `x402Payment.ts:364-368`,
  `x402PaidRequest.ts:466-471`) passes `billing: 'flat'` → `chargeFlatFee` (`debitUsd` as a `'consumption'` row, key-attributed,
  Redis spend counter bumped with the debited tokens, overshoot → answered and charged 0).
- **Trap: the flat branch applies public-collection rules by visibility.** `publicCaller` is set when `billing === 'flat' &&
  isPublicCollection(channel)` (`v1QueryService.ts:216-219`). `/v1/query` and `/v1/chat` authorize with `authorizeChannelAccess`
  (owner only; TC1 regression test `v1Api.test.ts:459-469`), so an owner can query their own public collection there. Switching
  those routes to plain `'flat'` would refuse that owner's `session_id` (400), spend their free allowance and write
  `collection_query_events` rows on the channel route. The plan keeps the public rules on the collection route only (D4).
- **What depends on the token path (packet's list):**
  - `/v1/query` response `usage`: `input_tokens`/`output_tokens` stay (informational, from chat-copilot; #15's split is about these
    two numbers and is unaffected: the charge no longer uses their sum). `cost_usd` becomes the fee (0.02); `fee_usd: "0.02"` is
    **added** (as on the collection route). Additive contract change → lead's OpenAPI update.
  - `/v1/chat` `done` event carries only `input_tokens`/`output_tokens`, never a cost (`v1Api.test.ts:621-622`): unchanged.
  - `GET /v1/usage`: `tokens_consumed`/`queries` count `'consumption'` rows by key (`programmaticApiKeyService.ts:325-350`);
    the flat debit is one `'consumption'` row per query, so `queries` is unchanged and `tokens_consumed` drops to 64 tokens per
    query (`usdMicrosToTokens(20_000)` = ceil(63.29)). `cost_usd = tokensToUsd(64)` = 0.02. No code change.
  - Per-key `token_budget_period` and the Redis pre-gate: still in tokens, fed by the same debit (`recordSpendInRedis(keyId,
    debit.tokens)`). The coarse pre-gate (`checkQueryBudget`: wallet > 0, key budget not exhausted, not payment_required) is
    already identical for both query routes; the "pre-gate on the flat fee" needs no change. Overshoot (wallet < 64 tokens but > 0)
    answers and charges 0, same as collections today.
  - Dashboard chat (widgetService, non-/v1) never goes through `v1QueryService`: untouched.
- **`/v1/chat` is not in the owner's table** but is the streaming twin of `/v1/query` (same service, same channel, same auth). Left
  token-metered it would charge $3–9 for what `/v1/query` answers for $0.02. See D3.
- **MCP shim.** Price text: `mcp-shim/src/tools.ts:66-67` `INGEST_PRICES`, `:386` query_collection "$0.05 flat"; `query_channel`
  (`:110-115`) states no price. `mcp-shim/README.md:39,44` rate rows. Pins: `tests/t4Tools.test.ts:83,225-228`;
  `tests/registry.test.ts:47,51` (`'0.2.1'`). Version in `src/mcpServer.ts:19`, `package.json:3`, `package-lock.json:3,9`,
  `registry/server.json:6`. Talks TC3 later goes to 0.3.0; 0.2.2 here does not conflict.
- **Root tests that pin old prices or the token path** (builder updates, not exhaustive): `pricingService.test.ts`,
  `ingestJobService.test.ts`, `ingestCompletionFlow.test.ts`, `v1TranscribeFlow.test.ts`, `v1QueryService.test.ts` (`:75-106`,
  `:120`), `v1QueryService.public.test.ts`, `v1QueryService.citations.test.ts`, `v1CollectionController.test.ts`,
  `x402Payment.public.test.ts`, `x402PaidRequest.test.ts`, `costGovernance.test.ts`/`periodSpend.test.ts`/
  `tokenTrackingService.test.ts` (likely use explicit amounts; check), `tests/integration/api/controllers/v1Api.test.ts`
  (`:482-567` /v1/query, `:581-660` /v1/chat, `:701`).
- **No migration.** Nothing stored changes shape; prices are config. `ingest_jobs.price_usd_micros` of existing jobs keeps the price
  they were quoted at (refunds use the stored price).

## §2 Plan (planner)

Branch `feat/issue16-repricing` off `feat/tc1-public-collections` @ **e8351dc**. One commit series, then reviewer.

**Decisions**
- **D1 Rate card.** `DEFAULT_PRICING` = standard **10_000**, whisper **30_000**, query **20_000**, public query **20_000** micros.
  Docblock records the owner ruling of 2026-10-21 (Issue #16). Env overrides unchanged.
- **D2 `PRICE_PUBLIC_QUERY_USD` stays** as its own knob (default now equal to `PRICE_QUERY_USD`). Removing it would touch TC1 code,
  tests and the Talks plan for no gain, and the owner may want them apart again (Talks free tiers). No behaviour change.
- **D3 `/v1/chat` moves to the flat fee with `/v1/query`** (recommended; the lead confirms or vetoes for the owner; see the hand-off).
  On a veto, `/v1/chat` alone keeps `'tokens'` and D5's removal does not happen. The `done` event stays `{input_tokens,
  output_tokens}` either way (no cost on the stream).
- **D4 Channel-route flat fee = the private fee to the channel owner, whatever the visibility.** `/v1/query` and `/v1/chat` charge
  `queryFee(config)` to `channel.userId` via `chargeFlatFee`: no free allowance, no `session_id` refusal, no event row, even on the
  owner's own public collection. The public rules (`chargePublic`, `refusePublicSession`, allowance refund, events) run only on the
  collection route. Mechanism is the builder's; suggested: an explicit flag (e.g. `publicRules: true`, or a `route: 'collection'`
  param) passed by the three collection-route callers, and `publicCaller` requires it. Equivalent shapes are fine if the tests below
  hold.
- **D5 Remove the token branch from `v1QueryService`** once nothing passes `'tokens'` (the `modelId` getter,
  `consumeTokensWithMultiplier` call, `tokensToUsd` import if unused). `V1_QUERY_MODEL_ID` in `kubernetes/base/api-service.yml:90`
  and `overlays/production/kustomization.yaml:267` becomes unused: **leave the manifests alone** in this phase (no k8s edits); the
  lead may note it for a later cleanup. Update the stale comments (`v1QueryController.ts` "capture half is the token engine",
  `v1QueryService` billing docblock, `v1Routes.ts` if it says tokens, `costGovernance.ts:61` example may stay).
- **D6 `/v1/query` usage** = `{input_tokens, output_tokens, cost_usd: 0.02, fee_usd: "0.02"}`; overshoot → `cost_usd 0, fee_usd
  "0.00"` (R1 format). Additive field; lead updates OpenAPI.
- **D7 MCP shim.** `INGEST_PRICES` → `'$0.01/min standard, $0.03/min whisper by default, 1-minute minimum per video.'`;
  query_collection → `'$0.02 flat per call'`; `query_channel` description gains `'Charged: $0.02 flat per call by default.'`
  (keep `PRICE_NOTE` style). README rows (`:39,44`, and a price on the query_channel row). Version **0.2.2** in `SERVER_VERSION`,
  `package.json`, `package-lock.json` (both top entries), `registry/server.json`; `registry.test.ts` pins follow. **No publish.**

**Files** (expected): `src/services/pricing/pricingService.ts`; `src/services/v1/v1QueryService.ts`;
`src/api/controllers/v1/v1QueryController.ts`; `src/api/controllers/v1/v1ChatController.ts`; the three collection-route callers
(`v1CollectionController.ts`, `x402Payment.ts`, `x402PaidRequest.ts`) only if D4's flag needs passing; tests listed in §1;
`mcp-shim/src/tools.ts`, `mcp-shim/src/mcpServer.ts`, `mcp-shim/package.json`, `mcp-shim/package-lock.json`,
`mcp-shim/registry/server.json`, `mcp-shim/README.md`, `mcp-shim/tests/t4Tools.test.ts`, `mcp-shim/tests/registry.test.ts`.
Not touched: chat-copilot, transcriptor, `database/`, `kubernetes/`, APISIX routes.

**Tests that pin the new card (add or change)**
1. `pricingService.test.ts`: `DEFAULT_PRICING` equals {10_000, 30_000, 20_000, 20_000}; a 2400 s video quotes 40 min,
   400_000 micros, `microsToUsdString` "0.40" (standard) and 1_200_000 / "1.20" (whisper); a 0 s / unknown video bills the 1-minute
   minimum (10_000); a duplicate and an already-in-collection line keep their rules; env overrides still win.
2. Quote endpoint (`v1TranscribeFlow`/`v1Api`): `POST /v1/quote` for a 40-minute video returns `price_usd "0.40"`; a cached
   transcript quotes the same as a fresh one.
3. `v1QueryService.test.ts`: channel route (no collection flag) debits `debitUsd(owner, 20_000, …, 'consumption')` once, never calls
   `consumeTokensWithMultiplier`, returns `cost_usd 0.02, fee_usd "0.02"`; `PRICE_QUERY_USD` override followed; overshoot → answered,
   `fee_usd "0.00"`; an x402-payer principal still writes `api_key_id NULL` and no Redis counter (F13 case kept, now flat).
4. D4: the channel route on the owner's **public** collection: private fee to `channel.userId`, `session_id` accepted, no
   `consumeFree`, no `recordPublicQueryEvent`. The collection route on the same collection keeps all TC1 behaviour
   (`v1QueryService.public.test.ts` green, amounts 20_000).
5. `v1Api.test.ts`: `POST /v1/query` → 200, `usage.fee_usd "0.02"`, `debitUsd` called with 20_000, `consumeTokensWithMultiplier`
   not called; `/v1/chat` → stream, `done.usage` has no `cost_usd`, flat debit once (D3); keyed collection query → `fee_usd
   "0.02"`; `GET /v1/usage` after one query → `queries` +1 (existing tests adjusted to the new debit).
6. x402 (`x402Payment*.test.ts`, `x402PaidRequest.test.ts`): the plain 402 for a private collection query carries `amount "20000"`;
   public `"20000"`; a transcribe 402 for a 40-minute video carries `"400000"`. No x402 code change expected.
7. mcp-shim: `t4Tools.test.ts` pins `$0.01/min standard`, `$0.03/min whisper`, query_collection `$0.02 flat per call`,
   query_channel `$0.02 flat per call`; `registry.test.ts` 0.2.2 (server, package.json, client-visible version).

**Bar.** Root: `npm run lint` 0 errors / ≤1168 warnings, `npx tsc --noEmit` 0, jest `--maxWorkers=2` with
`NODE_OPTIONS=--max-old-space-size=2048` 0 failed and no new skips over the TC1 baseline (2159 passed / 13 skipped / 0 failed;
the pass count may move with added or removed tests: report it), `npm run build` 0. mcp-shim: `npm run lint`, `npm run build`,
`npm test` green. Ask the lead for the heavy-verify slot. `nameGuardrail.test.ts` green (untouched). No migration to validate.

**Live checks after the owner's deploy (lead/owner):** `POST /v1/quote` on a 40-minute video → `price_usd "0.40"`; a keyed
`/v1/query` → `usage.fee_usd "0.02"` and a 64-token `consumption` row; a collection query → `"0.02"`; the keyless
collection-query 402 → `amount "20000"`; `PRICE_*` env absent on the Deployment.

**Not verified by the planner:** live env (`PRICE_*`) on the cluster; whether any client outside these repos parses
`/v1/query usage.cost_usd` as a token-derived figure; the owner's view on D3 (`/v1/chat`).

## §3 Lead rulings on the plan (recorded by the planner, 2026-10-21 15:23Z)

- **D3 confirmed:** `/v1/chat` goes flat $0.02 with `/v1/query` (owner's intent is flat queries; the lead tells the owner). So D5
  applies: the token branch leaves `v1QueryService`.
- **D4 accepted.**
- **Live env checked by the lead:** the api-service Deployment has no `PRICE_*` env, so the new defaults are what ships. §1's
  "not verified" on that point is closed.

## §4 Builder hand-off verified (planner, 2026-10-21 15:3xZ)

Builder head **da8b9b5** on `feat/issue16-repricing` (one commit; to the reviewer as qitem-20261021153115-f5e3ded2). Planner checks,
read-only: e8351dc is an ancestor; 27 files, +287/−243, nothing under `database/`, `kubernetes/`, chat-copilot or the transcriptor.
`DEFAULT_PRICING` = 10_000 / 30_000 / 20_000 / 20_000. D4 mechanism: `route?: 'channel' | 'collection'` replaces `billing`; the
three collection-route callers pass `'collection'`, `publicCaller` requires it; the token branch is gone (no
`consumeTokensWithMultiplier`/`modelId` left in `v1QueryService`). Shim: `$0.01/min standard, $0.03/min whisper`, query_channel and
query_collection `$0.02 flat per call`, 0.2.2 in `SERVER_VERSION`, `package.json`, both lockfile entries, `server.json`.

**Accepted builder detail (ruling R1):** the flat debit's description is `v1 collection query <id>` for any `kind='collection'`
row on either route, and `v1 channel query <id>` for a plain channel. Reason: `collectionController.ts:16` counts a collection's
queries by the `v1 collection query ` prefix, so a collection queried through `/v1/query` still counts on the dashboard. No other
reader of the description found by grep in `src/`.

Builder-reported bar (not rerun by the planner): jest 2173 / 13 / 0 (baseline 2159/13/0), root lint/tsc/build and mcp-shim green.

## §5 Lead ruling during review (recorded by the planner, 2026-10-21 15:32Z)

- **R2 (lead):** the reviewer asked whether `GET /v1/usage` counting a flat-fee query (+1 `queries`) needs a joined HTTP test. **No:**
  source proof suffices (`getPeriodQueryCount` counts `'consumption'` rows by key; the flat debit writes one per query, §1). §2 test 5's
  "`GET /v1/usage` after one query → `queries` +1" is dropped from the bar. The lead adds a live check after deploy: one keyed query
  moves `GET /v1/usage` by `queries` +1 and `cost_usd` +0.02.

## §6 Reviewer clearance (recorded by the planner, 2026-10-21 15:35Z)

Reviewer cleared Issue #16 at **da8b9b5**; review artifacts committed docs-only as **7c8a588** (planner check: da8b9b5 is its parent,
5 files, all under `docs/review/issue-16-p1/`, +191). Awaiting the lead's close and the owner's deploy; live checks per §2 and §5 R2.

## Lead close (2026-10-21)
Closed at code head **da8b9b5** (`feat/issue16-repricing`, off e8351dc; reviewer artifacts docs-only at 7c8a588; not pushed).
- Reviewer cleared da8b9b5 (no blocking findings; offline x402 wire fixture 400000 / 1200000 for a 40-minute video).
- Lead independent run on the shared tree at 7c8a588: tsc 0; lint 0 errors / 1167 warnings; jest 125 suites passed, 1 skipped;
  2173 passed / 13 skipped / 0 failed. mcp-shim lint 0, build 0, jest 78/78.
- Live api-service Deployment has no `PRICE_INGEST_*`/`PRICE_QUERY_*` env (checked 2026-10-21), so the new defaults ship.
- Deploy (owner-gated): api-service + mcp-shim (0.2.2) images, no migration. Live checks: 40-minute quote $0.40; one channel query
  debits $0.02 (one 64-token consumption row); `get_usage` queries +1 / cost +0.02; collection query $0.02; keyless 402 amount 20000.
- After deploy the lead updates `openapi-v1.yaml` (rate card, `usage.fee_usd` on /v1/query) and `PRICING_COST_ANALYSIS.md`.
  Registry republish of 0.2.2 is a separate owner word.

## Deploy (lead, 2026-10-21, owner: "they are all approved")
Built from rag-widget **da8b9b5** in a throwaway worktree. Rollback tags on the node: `api-service:pre-issue16` (sha256:4151c72e…,
the stack + TC1 image), `mcp-shim:pre-issue16` (sha256:b748fd1d…). No migration. Both rolled out.
Live checks: MCP serverInfo **0.2.2** ✔; keyless collection-query 402 amount **20000** ✔; quote on a 34-minute video **$0.34** ✔;
keyed channel query `usage.cost_usd 0.02`, `fee_usd "0.02"` ✔; `get_usage` queries 19 → 20, tokens +64 ✔. Keyed collection query not
re-run (same fee path, covered by tests and the 402 amount).
Note: between the $400 top-up and this deploy the pineywoodsweb agent ingested ≈1,789 minutes at the old $0.10/min (wallet
$453.73 → $278.63).
Pushed: rag-widget `905b658..7c8a588 -> main` (TC1 + #16 + review artifacts), branches `feat/tc1-public-collections`,
`feat/issue16-repricing`. Docker hygiene: build cache 2.354 GB + images 219.9 MB reclaimed, all 0 B after; worktree removed.
