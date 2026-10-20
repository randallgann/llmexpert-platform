# Transcription API — "transcribe & query any YouTube video/channel" (T-series)

> **Read this first in a fresh session.** This is the approved plan (2026-10-04) plus the live
> status of the work. Implement from it; don't re-plan. Milestones are named **T0–T4** here to
> avoid clashing with the original `/v1` milestones M1–M4 in this folder (the planning
> conversation called them M0–M4).

## Current status — 2026-10-04

| Milestone | Status |
|---|---|
| **T0** prerequisite fixes | ✅ **complete** — deployed, live-verified and merged to `main` in all repos (2026-10-04) |
| T1 collections + any-URL ingest + metering (API keys) | **DEPLOYED 2026-10-17; T1 complete** (status narrative follows; was in progress since 2026-10-16) — split into P1–P4 (see `T1_BASELINE.md`); **P1 done** 2026-10-16: `feat/t1-schema-resolver-pricing` @ `f4e0a97` (code at `59ada13`), reviewed and cleared, not merged/deployed (deploy bundles with P3). **P2 done** 2026-10-16: `feat/t1-ingest-metering` @ `8a40ba4` (code at `a7dbed7`), stacked on P1, reviewed and cleared after three rework rounds (job completion waits for memory import; ingest counts toward key period spend; cached quotes keep their price; conditional status write). **P4 done** 2026-10-16: `feat/t1-developer-keys` @ `334acb5` (code at `a97c8cc`) on P2, reviewed and cleared; browser flow not run, carried to live checks. **P3 done** 2026-10-16: `feat/t1-collections-api` @ `9d81600` (code at `c8cd43d`) on P2, reviewed and cleared after one rework (idempotent replay, no post-commit deletion). **DEPLOYED 2026-10-17 03:49 UTC** from `release/t1` @ `0863726` (image `llmexpert.local/api-service:latest`, digest `9798627…`, previous image kept as `:pre-t1`); migrations 015/016 applied by the init container. Live checks 2–6, 8–11 passed (quote exact and free; 4-video ingest debited 5380 tokens = quote; idempotent replay; job completed only after import; collection query with `fee_usd` 0.05; 402 with no side effects; usage reconciles; legacy surface unchanged; logs clean). Check 1 (dashboard key mint) passed by the owner in a browser; check 7 (refund) passed with an age-gated video: full $0.20 credited back within 6 s. **All 11 live checks passed.** Details: `T1_BASELINE.md` §16. `release/t1` fast-forwarded into rag-widget `main` and pushed 2026-10-17 (`main` = `0863726`). **T1 complete.** Pricing decided by the owner 2026-10-16 (see T1 metering bullet) |
| T2 transcript cache + captions-first | **DEPLOYED 2026-10-17; T2 complete except captions-first (blocked on a residential proxy, backlog B1)** (was in progress since 2026-10-17) — P1–P4 planned and ruled (`T2_BASELINE.md` §4–15). **P1 done** 2026-10-17: transcriptor `feat/t2-captions-worker` @ `8f56f05`, reviewed and cleared; awaiting the human's deploy: `T2_P1_DEPLOY_CHECKLIST.md`. **P2 done** 2026-10-17: rag-widget `feat/t2-cache-schema-import` @ `a1c9ae0` (migration 017, cache write path), reviewed and cleared after one rework (R7). **P3 done** 2026-10-17: `feat/t2-cache-hit-dedupe` @ `1522511` (cache hit/wait/create, cache-import worker with retries, stale sweep), reviewed and cleared after one rework (R8). **P4 done** 2026-10-17: `feat/t2-transcript-endpoint-citations` @ `e85073b` (transcript endpoint, citations with bounded start_seconds), reviewed and cleared. **DEPLOYED 2026-10-17** (lead, on the owner's instruction): transcriptor from `feat/t2-captions-worker` @ `8b13298` (two live reworks: picked-track-only caption fetch; permanent failures ack), api-service from `release/t2` @ `2496ba8` (one live rework: cache-hit stamp), migration 017 applied, bucket IAM fixed first. Live: cache write, cross-tenant hit in 4 s, in-flight dedupe, whisper tier, refunds, transcript endpoint, SIGTERM drain all pass. **Not achieved live:** captions-first (every caption fetch through the proxy pool is 429/bot-checked → Whisper fallback; needs a residential proxy); `/v1` citations (chat-copilot persists none). Details `T2_BASELINE.md` §26. `release/t2` and the transcriptor branch were merged and pushed with T3 on 2026-10-18 |
| T3 x402 rail | **DEPLOYED (Base mainnet) 2026-10-18**; was in progress since 2026-10-17 — P1–P4 planned and ruled (`T3_BASELINE.md` §4–15; migration is **018**, not 017). **P1 done** 2026-10-17: `feat/t3-schema-tokens` @ `9bf9daf` (018, collection tokens bearer-only, credit seam, payer identity), reviewed and cleared after one rework. **P2 done** 2026-10-17: `feat/t3-x402-402-path` @ `5d2d67a` (x402 v2 protocol layer, unpaid 402 path, facilitator client with redaction), cleared after three reworks; Sepolia facilitator probe PASS. **P3 done** 2026-10-17: `feat/t3-x402-settle-path` @ `9320fd5` (settle path, shadow-wallet credit, retention sweep, reconcile), cleared after three reworks. **P4 done** 2026-10-17: `feat/t3-edge-discovery` @ `b230b21` (APISIX pay/read routes, overlay config, discovery, buyer script), cleared after one rework. **T3 code complete**: rag-widget `release/t3` = `1236748` (fast-forward from `main`). **DEPLOYED (Base Sepolia) 2026-10-18** (lead, on the owner's instruction): `release/t3` @ `3385433` (one live rework, R18 header size), migration 018, 5 APISIX routes. Live: paid transcribe + token reads, paid query (with citations), wrong owner 403, replay 409, quote replay 409, wrong amount 402, refusal restores quote, 10/min rate limit, keyed surface unchanged, clean logs; ledger and wallet reconcile exactly. Not verified: reconcile dry-run (script not in the image). **Mainnet proof passed 2026-10-18** (tx `0x02f162f6…` on Base, 0.10 USDC received; mainnet stays on). **T3 complete.** rag-widget `main` = `f46bc5c` (incl. §27 follow-up: buyer cap, reconcile CLI; not yet in the running image). Details `T3_BASELINE.md` §25c–25e, §27 |
| T4 MCP tools + paid MCP | **DEPLOYED (Base mainnet) 2026-10-18** — `feat/t4-discovery` @ `4f9cd70` (13 tools, paid MCP via `_meta`, keyed/keyless `/mcp` routes 1200/60 per client, registry manifest `0.2.0`, rulings R1–R10). Shim + routes live (no gateway restart); api-service ride-along ships the §27 follow-up (reconcile CLI verified in the image) and the dashboard reskin (`feat/dashboard-reskin` @ `5b9d6c8`). Nine live checks pass incl. $0.10 + $0.05 paid MCP settlements from the throwaway buyer and a 409 replay (`T4_BASELINE.md` §15). Merged and pushed 2026-10-18: rag-widget `main` = `9669699` (T4 fast-forward `a53e4f2` + reskin merge). **T4 complete.** Listed in the official MCP Registry 2026-10-18 as `io.llmexpert/transcription` 0.2.0 (DNS-verified; `T4_BASELINE.md` §16). |

### T0 merged to `main` (2026-10-04) — all repos clean on `main`, deployed images match `main`

| Repo | Merge commit | Includes |
|---|---|---|
| rag-widget | `4649d7a` (+ `38b2fa6`) | `09403d6` realtime progress/completion · `3a6d790` correlation routing, no cross-tenant guessing · `e72eaf6` Bearer token on completed-video deselect |
| chat-copilot | `e4beaf7` | `b5b0a94` retrievers accept import-content `content_type` (youtube/upload/url) |
| youtube-video-transcriptor | `53380e8` (+ `2e10b6d`) | `330abfe` echo `correlation` · `0137ac2` bot-check retry + real error text · `fefc1f1` pin one proxy per attempt, retry 403/429 |

**Next step:** start **T1** on fresh branches off `main` in each affected repo (see the T1 section
below). Verification checklist used for T0 (reuse for future pipeline changes): process one video
from a channel page and confirm (a) the transcriptor log shows success (retries are normal),
(b) api-service logs `Found video by database ID` and no "Ambiguous" warning, (c) the row turns
green without a refresh, (d) the browser console is clean.

### Findings to carry into T1–T2 (not yet fixed)
- **Query pricing looks wrong for a paid API:** one `/v1/query` debited **$9.31** of wallet value
  (5,889 tokens × gpt-4o multiplier 5 × `V1_USD_PER_1K_TOKENS` 0.316). Resolve when setting
  `PRICE_QUERY_USD` in T1.
- **`/v1/query` returns `citations: []`** and `input_tokens: 0` even though answers are now
  transcript-grounded — the v1 mapper never fills citation locators.
- **YouTube proxy is Webshare free tier:** exactly 10 datacenter proxies (`<user>-1..10`),
  ~1 GB/month bandwidth (~30 proxied audio downloads). Roughly half the exit IPs hit the bot
  check. A residential plan is required before selling transcription; T2 captions-first cuts
  bandwidth by ~1000×.
- **Transcriptor keeps consuming Pub/Sub during its 300 s termination grace period**, so a
  rollout can process jobs on the old code. Fix in T2 (stop the streaming pull on SIGTERM).
  Until then: after deploying the transcriptor, force-delete the Terminating pod.
- Replicate unit cost still unverified (see Risks).

### Environment quick reference
- Single Vultr VM running k3s: `KUBECONFIG=~/.kube/llmexpert-k3s`, namespace `rag-widget`,
  SSH `root@64.177.115.211`.
- Deploy an image: build `--platform linux/amd64 -t llmexpert.local/<svc>:<tag>` (Docker Desktop
  running), then `rag-widget/scripts/production/k3s-push-image.sh llmexpert.local/<svc>:<tag> <deployment>`.
  Transcriptor builds with `-f Dockerfile.optimized` and tag `:optimized`.
- Live `/v1` test key: seed into `programmatic_api_keys` (recipe in the `vultr-testing-deploy`
  memory), deactivate afterwards.

---


## At a glance

How a request flows once T1–T3 ship. Both payment rails share one pricing core and the same
ingest pipeline; only the shared transcript cache is reused across buyers.

```mermaid
graph TB
    subgraph Callers
        Dev[Developer<br/>API key]
        Agent[AI agent<br/>x402 · no account]
        MCPc[MCP client]
    end

    subgraph Edge["APISIX gateway"]
        KeyRoute["/v1 route<br/>forward-auth · per-key limits"]
        X402Route["/v1 x402 route<br/>no key · per-IP limits"]
    end

    subgraph API["api-service"]
        Quote[Quote<br/>pricingService<br/>per-minute ingest + flat query]
        Pay{Payment rail}
        Wallet[Token wallet debit<br/>tokenTrackingService.debitUsd]
        X402[x402 verify + settle<br/>USDC on Base]
        Job[ingest_jobs<br/>collection = channels.kind 'collection']
        Cache{transcript_cache<br/>hit?}
        Import[importTranscriptForVideo<br/>→ chat-copilot import-content]
    end

    subgraph Worker["youtube-video-transcriptor"]
        Captions[Captions first<br/>via proxy]
        Whisper[Whisper fallback<br/>Replicate]
    end

    Qdrant[(Buyer's private collection<br/>cc-user-ctx-default)]
    Query[Query collection<br/>v1QueryService]

    Dev --> KeyRoute
    MCPc -->|"mcp-shim tools"| KeyRoute
    Agent --> X402Route
    KeyRoute --> Quote
    X402Route --> Quote
    Quote --> Pay
    Pay -->|API key| Wallet --> Job
    Pay -->|"402 → PAYMENT-SIGNATURE"| X402 --> Job
    Job --> Cache
    Cache -->|"hit: replay GCS transcript"| Import
    Cache -->|"miss: Pub/Sub + correlation"| Captions
    Captions -->|no captions| Whisper
    Captions --> Import
    Whisper --> Import
    Import --> Qdrant
    Qdrant --> Query
```

```mermaid
graph LR
    T0["T0 · prerequisite fixes<br/>✅ complete"] --> T1["T1 · collections, any-URL ingest,<br/>metering on API keys"]
    T1 --> T2["T2 · transcript cache +<br/>captions-first"]
    T2 --> T3["T3 · x402 rail"]
    T3 --> T4["T4 · MCP tools +<br/>paid MCP + discovery"]
```

## Context
We want to sell llmexpert.io's transcription + RAG pipeline as a product for developers and AI agents. A caller submits any YouTube URL: one video, a list of videos, or one or more whole channels. No pre-created channel or widget is needed. The platform transcribes it into Qdrant, returns the raw transcript, and lets the caller query it. Two payment rails share one pricing core:
- **API keys** that draw down the existing token wallet (developers).
- **x402**: per-call USDC payment, no account (agent-to-agent).

Decisions made with the user:
- Both rails; ship API keys first, then x402 on the same endpoints.
- Pricing: per transcribed minute plus a flat per-query fee.
- A shared transcript cache, so each public video is transcribed once.
- Captions first, with Whisper as the fallback.

Today the pieces exist but don't connect:
- `/v1` can only add a bare video id to a pre-existing channel.
- Ingestion is never charged.
- Keys can only be minted read-only from the dashboard.
- There is no cache, no captions path in the worker, and no x402 code.

Exploration also found two bugs that must be fixed first (T0), because they affect today's product:
1. **Imported transcripts never reach the LLM prompt.** chat-copilot `TranscriptImportController.cs:315` tags `content_type=<sourceType>`; rag-widget sends `'youtube'` (`transcriptMemoryService.ts:620,727`). But `KernelMemoryRetriever.cs:308` and `AgentMemoryPlugin.cs:269` only keep hits tagged `"video_transcript"`. Today's uncited `/v1/query` answer is consistent with this.
2. **Completions can be routed to the wrong tenant.** `transcriptMemoryService.findVideoByYouTubeId` (~L1152) and `tryImportAsWidgetContent` (~L710) look up by YouTube id across all tenants.

## Design summary
- **A collection is a Channel row with `kind='collection'`** (new column, migration 015). It reuses everything: `videos.channel_id NOT NULL`, the UUID completion routing, `resolveForChannel`, `v1QueryService.query` (one context per session), key allowlists. A collection can hold videos from many YouTube channels, so "query a group of channels" needs no multi-collection fan-out. `/v1/collections` is a façade over channels with `kind='collection'`; the id is the channel UUID. Add `'collection'` to `ContextOrigin` (`knowledgeContextResolver.ts`) and to the migration-014 CHECK. Name building stays in the resolver (KC-1 rule).
- **New tables:**
  - `ingest_jobs`: one row per submission. It holds status (expanding/queued/processing/completed/partial/failed), counts, `billed_minutes`, `price_usd_micros`, `credited_usd_micros`, `api_key_id`/`x402_payment_id`, and the idempotency key.
  - `transcript_cache`: `UNIQUE(youtube_id, quality, language)` with `quality` standard|whisper (the requested tier; amended 2026-10-17 in T2-P0 ruling R5 because a standard request's source is unknown until the worker finishes), `source` captions|whisper set at completion, status, a canonical `gcs_path` (`transcript-cache/<ytId>/<quality>-<lang>.json`), duration, title, channel_title. Lookup: whisper is served by any completed row with source whisper; standard by a completed standard row, else a completed whisper row.
  - **New `videos` columns:** `transcript_cache_id`, `ingest_job_id`, `source_youtube_channel_id/title`, `language`, `transcript_source`.
- **Cache hit:** create the Video row, then a BullMQ `cache-import` job (`bullmq` is already a dependency) runs `downloadTranscriptFromGCS(cache.gcs_path)` → `importTranscriptForVideo()`. Pub/Sub and Replicate are skipped; it only re-embeds into the buyer's own `cc-{user}-{ctx}-default`.
- **In-flight dedupe:** if the cache row is `processing`, the Video waits as `waiting_cache`. When the transcript completes, those waiters are found by FK and imported.
- **Pricing core:** `pricingService.ts` is pure. It computes per-minute ingest (`ceil(sec/60)`, min 1, separate rates for the standard and whisper tiers; cached and fresh cost the same; videos already in the collection are free) and a flat query fee. Rates come from env. Both rails use it.
- **x402 identity:**
  - Each payer gets a shadow `users` row with `auth0_id='x402|eip155:8453:<addr>'`, a synthetic email, a `user_kind='x402_payer'` column, and no trial.
  - Ownership is the payer address recovered from the verified payment, never from a header.
  - Successful calls return a `collection_token` (`ct_…`); only its sha256 is stored. The token gives free reads: status, transcript, list.
  - Paid queries are allowed when payer equals owner, or with a valid `ct_`.
  - Later, `/v1/x402/claim` (signed nonce) mints a normal API key for that wallet.

## Milestones

### T0: Prerequisite fixes (ship first, benefits current product)
- chat-copilot: in `Plugins/Chat/KernelMemoryRetriever.cs` (~308) and `Agents/AgentMemoryPlugin.cs` (~269), accept `content_type ∈ {video_transcript, youtube, upload, url}` via one shared static set, so vectors already stored become usable.
- rag-widget `transcriptMemoryService.ts`: route completions only by correlation, then by UUID. The YouTube-id fallback is allowed only when exactly one Video matches and it was updated recently; otherwise log and drop. Apply the same rule to `tryImportAsWidgetContent`.
- Transcriptor `cloud-vm-processor.py`: copy an opaque `correlation` dict (`{video_id, job_id, cache_id, content_source_id}`) into the completion unchanged. Set it in `pubSubService.publishVideoProcessingMessage` and `contentSourceService.createYouTubeContent`. The latter must also send `video_url`; today the worker silently drops those messages.
- **Verify:**
  - unit tests: no cross-tenant routing when two tenants have the same YouTube id; the retriever keeps `youtube`-tagged hits;
  - live on k3s: re-run `/v1/query` on the Claude channel and get a cited, transcript-grounded answer.

### T1: Collections, any-URL ingest, metering (API-key rail)
- Migrations 015 (`channels.kind`, the `knowledge_contexts.origin` CHECK gains `'collection'`, `ingest_jobs`, videos columns) and 016 (`token_transactions.transaction_type` is `VARCHAR(50)` + CHECK, not an enum: drop and re-add `token_transactions_transaction_type_check` with `'ingest'`; add `token_transactions.ingest_job_id`).
  - Amended 2026-10-16 by the lead after the planner's code read; the original wording said `ALTER TYPE … ADD VALUE`. Mechanical deviations and the phase split (P1–P4) are recorded in `T1_BASELINE.md`.
- New `src/services/youtube/urlResolver.ts`:
  - `parseYouTubeUrl` wraps `extractVideoId` (`videoFetcher.ts:300`) and adds `@handle`, `/channel/UC…`, `youtu.be` and playlist, behind a hostname allowlist.
  - `resolveChannel` uses `fetcher.ts forHandle` → uploads playlist → `fetchPlaylistVideos` (stop at max) → `fetchVideoDetails` (batches of 50) → `canProcessVideo`.
- New `pricingService.ts`, `ingestJobService.ts`, and `controllers/v1/v1CollectionController.ts`. Routes in `v1Routes.ts`:
  - `POST/GET /v1/collections`, `GET /v1/collections/{id}`
  - `POST /v1/collections/{id}/sources` `{url|urls[]|channel_url(s), max_videos_per_channel=25, quality=standard|whisper, language?}` → 202 `{job_id, videos_accepted, videos_rejected[], billed_minutes, price_usd}`
  - `POST /v1/transcribe` (one shot: create collection + add sources) → 202 `{collection_id, job_id}` (`collection_token` is added in T3 with migration 017; lead ruling 2026-10-16)
  - `POST /v1/quote` (free, exact price; it expands channels and caches the resolved list under a `quote_id`, 15-minute Redis TTL, so the accepted price equals the work done)
  - `GET /v1/jobs/{id}`
  - `POST /v1/collections/{id}/query` (alias to `v1QueryService.query`)
  - Keep `/v1/channels/*` and `/v1/query` unchanged. `addVideoSource` also accepts URLs.
- Limits (env): video ≤4 h, ≤25 videos per channel by default (hard cap 200), ≤10 channels and ≤500 videos and ≤3000 minutes per job. Live, upcoming and private videos are rejected per video with a reason.
- Metering:
  - `tokenTrackingService.debitUsd(userId, usdMicros, 'ingest', desc, apiKeyId, ingestJobId)` reuses `applyTokenAdjustmentLocked`. It is idempotent per job and charges at accept time, inside the job transaction.
  - Per-video failures are refunded via `refundTokens`, and `credited_usd_micros` is updated.
  - `costGovernance.checkIngestBudget(principal, usdMicros)` runs after the quote and returns 402 with the quote in the problem body.
  - In `v1ForwardAuthController.ts`, add the new paths to `requiredScopeFor` and `isSpendingRoute`.
  - Query billing: **decided 2026-10-16 by the owner — flat fee only; the per-token multiplier does NOT apply to `/v1/collections/{id}/query`.** `/v1/query` keeps its existing metering. Documented in OpenAPI.
  - **Prices (owner decision 2026-10-16):** `PRICE_INGEST_STANDARD_USD_PER_MIN=0.10`, `PRICE_INGEST_WHISPER_USD_PER_MIN=0.25`, `PRICE_QUERY_USD=0.05`. These become the code defaults in `pricingService.ts` (replace the P1 placeholders) and are set explicitly in the k3s overlay env at deploy time.
- Self-serve keys: let the dashboard mint write-scope, all-collections "Developer API" keys. Today `ProgrammaticApiKeys.tsx` only allows query/read, so this is required before any customer can use ingest.
- Update `openapi/openapi-v1.yaml`, including adding 402 on the ingest routes.
- **Verify:**
  - unit tests: pricing (rounding, minimum, dedupe), the URL-parsing table, the job state machine;
  - live: a key transcribes one video plus `@handle` with `max_videos=3`; the wallet debit equals the quote; the collection query cites both channels; a forced failure credits back.

### T2: Transcript cache + captions first
- Migration: `transcript_cache`.
- Transcriptor:
  - add a `build_ydl_opts()` helper shared with `yt-dlp-aduio-processor-v1.py`, so captions also go through the proxy and cookies;
  - add `fetch_captions(url, lang)` (prefer manual subs over auto; json3/vtt → the existing ~60 s `"Spoken Words:"` segment shape, removing duplicated rolling auto-caption lines);
  - a `quality` message field (standard tries captions first, then Whisper; whisper always uses Whisper);
  - the completion gains `transcript_source`, `language` and `duration_seconds`;
  - a max-duration backstop.
  - Captions run in the worker because it has the cookies and proxy; the API pod's `captionExtractor.ts` has neither.
- rag-widget:
  - split `processTranscript` into resolve-owner plus `importTranscriptForVideo(video, data)`;
  - add the `cache-import` BullMQ worker and the waiter fan-out;
  - copy completions to the canonical cache path (confirm there is no GCS lifecycle rule on that prefix);
  - on a cache miss, `INSERT … ON CONFLICT DO NOTHING`; the request that created the row publishes, the others wait;
  - add `GET /v1/videos/{youtubeId}/transcript?format=json|text&collection_id=`, returned only when the caller owns or holds a token for a collection where that video is completed (so the cache can't be read for free).
- Ops: alert when Replicate credit is under $20 (below $5 it throttles to 6 predictions/min and batches fail silently).
- **Verify:**
  - Python unit tests: captions → segments;
  - a test that a cache hit skips Pub/Sub;
  - live: two keys submit the same video; the second is ready in seconds with no Pub/Sub message, and both are charged; a video without captions falls back to Whisper.

### T3: x402 rail
- Migration 017:
  - `x402_payments(payer_user_id, network, payer_address, asset, amount_atomic, pay_to, resource, quote_id, ingest_job_id, scheme, status verified|settled|failed|credited, tx_hash UNIQUE, nonce, raw_requirements, timestamps)`
  - `collection_tokens(collection_id, token_hash, revoked_at)`
  - `users.user_kind`
- APISIX: a new `routes/v1-x402.json` matching the x402-eligible paths when there is no `X-API-Key`.
  - Higher priority than the existing route, no forward-auth.
  - Per-IP `limit-count` (~30/min) using the real client IP.
  - `proxy-rewrite` sets the gateway secret and `X-LLM-Auth-Mode: x402` and strips client-supplied `X-LLM-*`.
  - CORS allows `PAYMENT-SIGNATURE` and exposes `PAYMENT-REQUIRED`/`PAYMENT-RESPONSE`.
  - The existing keyed route is unchanged.
- rag-widget: new `src/services/x402/{payerIdentity,facilitatorClient,x402Ledger}.ts` and `src/api/middlewares/x402Payment.ts`. The middleware is mounted before `v1EdgeAuth` and is only active with a valid gateway secret plus the x402 auth-mode header. Use `@x402/core` + `@x402/evm` (the price depends on the body); use `@x402/express` if v2 supports per-request pricing.
  - **No signature:** compute the quote and return 402 `PAYMENT-REQUIRED` (scheme `exact`, `eip155:8453` prod / `eip155:84532` dev, USDC, amount, `payTo`, `quote_id` in `extra`, ~120 s timeout).
  - **With a signature:**
    1. check the amount and `quote_id` binding;
    2. facilitator `/verify` → `ensurePayerUser`, then a cheap pre-validation;
    3. `/settle`, then the ledger row, then create the collection and job, then issue `ct_` and return `PAYMENT-RESPONSE`.
    - If settle fails, nothing is created. If job creation fails after settlement, the job is marked failed and the amount is credited to the shadow wallet (no on-chain refunds).
    - The payment nonce is the idempotency key.
  - **Paid query:** fixed `exact` price → settle → `v1QueryService.query` with a synthesized principal. API-key attribution becomes optional.
- Config: `X402_ENABLED`, `X402_NETWORK`, `X402_PAY_TO` (receive-only address; no private keys in the cluster), `X402_FACILITATOR_URL` (Coinbase CDP; Base Sepolia for dev), and the CDP key as a k8s Secret. Add them to the `k3s` overlay.
- Discovery: Bazaar metadata on the payment requirements, plus a `/.well-known/x402` description.
- Retention: unclaimed x402 collections expire 30 days after last access (reuse the `demoCleanupJob` pattern).
- **Verify:**
  - unit tests: header encoding, amount/quote binding, nonce replay, settle-fail → no job, job-fail → credit;
  - live on Base Sepolia with an `@x402/fetch` client script: transcribe → poll with `ct_` → paid query → transcript; check the `x402_payments` rows and USDC arriving at `payTo`;
  - then one small mainnet transaction.

### T4: MCP tools, paid MCP, discovery
- T4a: `mcp-shim/src/tools.ts` + `v1Client.ts` gain `transcribe`, `create_collection`, `add_sources`, `quote`, `get_status`, `get_transcript` and `query_collection`. Tool descriptions state prices and how to poll async jobs. Existing tools stay.
- T4b (paid MCP):
  - Keyless calls carry the x402 payment in the tool call's `_meta` (follow the current x402 MCP convention) and are passed through as `PAYMENT-SIGNATURE`. A 402 becomes a tool result containing the payment requirements.
  - The shim forwards the original client IP so per-IP limits apply per caller.
  - Tighter per-IP limits for keyless calls in `mcp-shim.json`.
  - List the server in Bazaar and MCP registries.
- **Verify:** MCP Inspector against https://llmexpert.io/mcp; an x402 MCP client test on Sepolia.

## Risks and open items (flagged, not solved here)
Tracked as GitHub issues since 2026-10-18 (randallgann/llmexpert-platform #2–#12, label `transcription-api`). #2 shipped 2026-10-19; #3 built and merged inert, parked by the owner (resume = owner decisions D0–D3 in `ISSUE_3_CAPTIONS_PROXY.md`); #13 (citation locators: video id, `&t=` URL, start/end seconds on `/v1` citations; structured fields on chat-copilot citations; BOM-free imports) shipped 2026-10-19 (`ISSUE_13_CITATION_LOCATORS.md`). #14 (API Transcriptions as their own dashboard section) shipped 2026-10-19 (`ISSUE_14_DASHBOARD_COLLECTIONS.md`). #4 (gateway 429 bodies + Retry-After), #15 (token split) and #18 (audio bitrate cap) shipped 2026-10-19. #17 and #19 (failure semantics: nack + refund only on final failure) shipped 2026-10-20. Open: #16 repricing (owner decision), #20 ingest scheduling fairness, #21 collection attribution wording (the last three from the pineywoodsweb agent's 2026-10-20 friction log), #3 parked (captions-first now works live via the residential proxy; D0 answered: the free pool was datacenter). This list stays as the record of origin.
- (T3-P4, 2026-10-17; **resolved by T4-P3 2026-10-18**: `/mcp` routes use `real-ip`, 60/1200 per client) APISIX `mcp-shim.json` rate-limits on `remote_addr`, which is the ingress-nginx IP, so all MCP clients share one bucket. T3 adds `real-ip` for the x402 route only; apply the same to the MCP route in T4.
- (T4-P3, 2026-10-18) **APISIX `limit-count` 429 bodies**: the plugin wraps `rejected_msg` as `{"error_msg":"<string>"}`, so `/mcp` 429s are JSON-RPC inside a string and `/v1` 429s are problem+json inside a string, with no `Retry-After` (same root as the T3 item). Fix is one gateway-wide response rewrite on status 429 across all routes; not a T4 phase. Open.
- (T2 live, 2026-10-17) **Captions-first does not work through the Webshare pool**: every subtitle fetch gets HTTP 429 or the bot check on all 10 proxies; a residential IP succeeds. Until a residential proxy plan is in place every standard ingest is Whisper (correct, but no bandwidth/cost saving). **Hotfix deployed 2026-10-18** (transcriptor `fix/captions-fail-fast` @ `79143f9`, owner-approved scope exception): captions now make one attempt (`CAPTIONS_ATTEMPTS=1`, `CAPTIONS_ENABLED` kill switch) and hand off to Whisper in ~6 s instead of ~3 min; live check in `HOTFIX_CAPTIONS_FAILFAST.md` Result. Merged to transcriptor `main` (`79143f9`) and pushed 2026-10-18.
- (T2 live, 2026-10-17) **chat-copilot persists `citations: []`** on assistant messages even when the answer quotes the transcript; rag-widget's T2 citation reader is correct but has nothing to read. Fix is in chat-copilot (`LastCitationMap` path).
- (T2 live, 2026-10-17) Transcript-import WebSocket broadcasts reach dashboard clients of other users (observed as a 403 on auto-select). Pre-existing; decide whether to scope by user.
- (T2-P0, 2026-10-17; **fixed 2026-10-17** by the lead on the owner's instruction, 0 public bindings remain) `gs://rag-widget-transcription-outputs` granted `roles/storage.objectAdmin` to `allUsers` (public read/write/delete of every transcript). Pre-existing; must be fixed by the owner before the T2 transcript cache lands there (blocking step on the `release/t2` deploy checklist).
- (T2-P0, 2026-10-17, revised T2-P4) `citations[].locator.start_seconds` is derived in rag-widget from the citation's segment index and the cache object (bounded, best-effort; absent for pre-017 videos). No chat-copilot change.
- (T2-P4, 2026-10-17) Videos completed before migration 017 have no `transcript_cache` row, so `GET /v1/videos/{id}/transcript` returns 404 for them until an ops backfill from existing worker outputs is run (not scheduled).
- (T1-P2, 2026-10-16) Ingest refunds credit the paid balance even when the debit came from trial tokens (parity with `refundTokens`); fix with the wallet bucket model later.
- (T1-P2, 2026-10-16) A job whose transcription succeeds but whose memory import never runs stays `processing` with no timeout. Needs a stale-job sweep (T2/ops).
- **Unit costs unverified.** `PRODUCT_STRATEGY.md` says Replicate is "$0.006/sec". Check real Replicate invoices before setting `PRICE_INGEST_*`. The standard price must still cover the expected Whisper-fallback rate.
- **YouTube bot-blocking and quota.** All yt-dlp calls go through the proxy. Alert on "Sign in to confirm" failure rates. Cache fetched video details. The Data API quota (10k units/day) limits channel expansion.
- **Abuse of keyless endpoints.** Unpaid quotes cost YouTube API calls. Mitigate with per-IP limits, a channel cap per quote, and quote caching.
- **ToS and copyright.** Reselling transcripts of third-party videos and caching captions needs legal review, a denylist / takedown path (checked in `urlResolver`), and buyer terms.
- **Single-node capacity.** Re-embedding per buyer and Qdrant growth from one-off x402 collections all land on one VM. Mitigate with retention, and watch memory and disk.

## Critical files
- rag-widget: `src/services/transcription/transcriptMemoryService.ts`, `src/services/v1/v1IngestionService.ts`, `src/api/routes/v1Routes.ts`, `src/api/controllers/v1/v1ForwardAuthController.ts`, `src/services/programmaticApiKey/costGovernance.ts`, `src/services/billing/tokenTrackingService.ts`, `src/services/context/knowledgeContextResolver.ts`, `src/services/messaging/pubSubService.ts`, `src/views/widgets/components/ProgrammaticApiKeys.tsx`, `kubernetes/base/apisix/routes/*.json`, `kubernetes/overlays/k3s/`, `mcp-shim/src/{tools,v1Client,httpServer}.ts`, `database/migrations/015-017`.
- chat-copilot: `webapi/Plugins/Chat/KernelMemoryRetriever.cs`, `webapi/Agents/AgentMemoryPlugin.cs`.
- youtube-video-transcriptor: `cloud-vm-processor.py`, `yt-dlp-aduio-processor-v1.py`.
- `openapi/openapi-v1.yaml`, plus `ARCHITECTURE_DIAGRAMS.md`, updated when each milestone ships.

## Execution notes
Build each milestone on its own branch off `main` in each affected repo. After every milestone: build images with `--platform linux/amd64`, deploy with `scripts/production/k3s-push-image.sh` (migrations run automatically through the `run-migrations` init container), run the live verification above, then merge and push.

### Pricing decisions confirmed 2026-10-19 (owner, after the pineywoodsweb agent smoke)
- A transcript-cache hit (video already transcribed for another collection or user) is billed at full price. No discount.
- The 1-minute billing minimum per video stays. Short clips pay one standard minute.
- Token split in `/v1` query usage (input 0 / output = total) is a reporting defect, GitHub #15; charges are unaffected.
