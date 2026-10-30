# Conference Talks — a curated, public, pay-per-query collection

Source: owner decision 2026-10-20, relayed from the owner's job-search session as queue item
`qitem-20261020235141-9b1732859f8bc793` and pasted into the lead's pane by the owner. Plan first, get the plan to the
owner, then build milestone by milestone through review as usual.

## §0 Lead brief

**What this is.** Captioned YouTube transcription is a commodity on the MCP registry (~141 servers, transcripts for
< $0.01; listing alone gets no traffic). No registry server covers conference or tech talks, which hold design rationale,
roadmaps and best practices that docs leave out. Our $0.05 query has to beat ~$0.005 web-search calls on curation and
timestamped citations. Captions-first ingest runs through the residential proxy (live since 2026-10-19), so ingest is
nearly free; the limit is the **5 GB proxy cap** the owner set.

**What to build (owner direction; the planner turns it into milestones):**
1. **Public collections.** A keyless collection is queryable today only by the wallet that paid for it. Add a
   public/curated collection that we own and maintain, which anyone can query per call (API key or x402), with a small
   free allowance (e.g. N free queries/day per key or payer).
2. **The collection.** ~300–500 talks from 2026 AI/dev conferences (AWS re:Invent, Google Cloud Next, KubeCon, AI Engineer
   World's Fair/Summit, PyCon, React Conf, Anthropic and OpenAI dev days). Captions-first; budget proxy bandwidth against the
   5 GB cap. Per-talk metadata: conference, year, speaker(s), title, video URL, publish date.
3. **A dedicated MCP tool**, e.g. `search_talks(question, conference?, year?, speaker?)` returning a cited answer and/or
   passages with video URL + `start_seconds`. 1:1 with a /v1 endpoint, per the shim's design.
4. **Listing + distribution.** Registry manifest update; prepared listings for Smithery, Glama, PulseMCP (check whether
   PulseMCP submissions are paused).
5. **Refresh path.** Weekly adds (cron or manual script). Plan it; may be a later milestone.
6. **Measurement.** Per-collection call counts, unique callers (keys/payers), repeat callers, free→paid conversion, enough
   to judge a 30-day test.

**Constraints.**
- Copyright / YouTube ToS: behave like search (short excerpts, links and timestamps back to the video), not
  full-transcript redistribution. Anything that would expose full transcripts of curated talks to non-owners (e.g. via
  `get_transcript`) is an **owner question**; do not decide it.
- Out of scope: repricing BYO ingest (separate owner decision, #16; `PRICING_COST_ANALYSIS.md`'s cost section predates
  captions-first and is stale), podcasts, hearings, earnings calls.
- Hard stops unchanged: no deploy, no spend (proxy plan changes, ingest beyond the test budget), no registry or directory
  submission (Smithery, Glama, PulseMCP, MCP Registry) without the owner's word in chat. State expected bandwidth and $
  before any ingest runs. Collection names come only from the resolver; no renames or re-ingests of existing collections.
- Base: rag-widget `main` @ 905b658 (includes the undeployed 2026-10-20 stack). Branch each milestone off `main` in its repo.

**Done for the planning step:** this doc gains, from the planner:
- **§1 Investigation** (read-only): how collections, ownership and x402 payer scoping work today; where "public" would plug in; what
  `get_transcript`, `get_source` and `list_sources` would expose; how metadata can be stored and filtered (Postgres vs Qdrant payload);
  how measurement could be recorded.
- **§2 Milestones** (TC1…TCn), each with scope, repos/files, tests, deploy needs (migrations, images) and live checks.
- **§3 Source list**: conferences with channel/playlist URLs, estimated talk count, total minutes, caption coverage, and proxy
  bandwidth per talk and total, measured against the 5 GB cap with the method stated.
- **§4 Pricing proposal**: free allowance and per-query price, with reasoning.
- **§5 Owner questions**: numbered, each with a recommended answer.

The lead reviews it and takes it to the owner before any build starts.

## §1 Investigation (planner, 2026-10-20, read-only)

Code read at rag-widget `release/stack-2026-10-20` @ 905b658. Paths are rag-widget-relative unless stated.

**Base branch fact (lead correction, 2026-10-21).** 905b658 **is** rag-widget `origin/main` (pushed 2026-10-20, 9b2374d..905b658);
the checkout's local `main` ref is stale at 0c4383b, which made it look off-main; always branch from `origin/main`. TC milestones branch off `origin/main`. main is ahead of
live until the stack deploys.

### 1a. Collections and ownership today
- A collection is a `channels` row with `kind='collection'` (migration 015) plus a `knowledge_contexts` row and its own
  Qdrant collection from the resolver. `createCollectionRow` (`v1CollectionController.ts:52-87`) sets
  `userId = principal.ownerUserId` and **`channelType: 'public'`**, which already means "monitored YouTube channel".
  **`channel_type` must not be reused** for visibility.
- x402 payers are shadow users (`user_kind='x402_payer'`, `payerIdentity.ts:51-79`, trial tokens 0).
- Every check is "caller owns the channel":
  - `authorizeChannelAccess` (`programmaticApiKey/authorization.ts:18-44`): scope, then
    `channel.userId !== principal.ownerUserId` → 404 (`:35`), then the key allowlist → 403 (`:39`).
    `authorizeCollectionAccess` (`:50-60`) wraps it.
  - Keyed `POST /v1/query` (`v1QueryController.ts:63`) and `POST /v1/collections/{id}/query` (`v1CollectionController.ts:367`)
    both go through it.
  - x402 `POST /v1/collections/{id}/query`: `x402PaidRequest.ts:278-282` refuses a payer that does not own the
    collection (403, before settle). `priceQuery` (`x402Payment.ts:238-258`) does **not** check ownership, so a
    non-owner gets a 402 first, signs, and only then gets the 403. No money moves, but the 402 is misleading.
  - `ct_` tokens (`collectionTokenPrincipal.ts:24-49`, `v1GatewayTrust.ts:158-187`) are read-only and pinned to one collection.
- **No visibility column exists.** The latest migration is `018_x402.sql`, so the next one is **019**.
- **Where "public" plugs in:** a new `channels.visibility` (`'private' | 'public'`, default private) and one branch in
  `authorizeChannelAccess`: for `action === 'query'` on a public collection, skip the owner and allowlist checks. The x402
  ownership check at `x402PaidRequest.ts:280` and `priceQuery` get the same rule. `list_channels`/`list_collections`
  filter by owner (`v1ChannelController.ts:64`), so outsiders never see a public collection there. Discovery is the
  dedicated tool (§2 TC3).

### 1b. Billing and naming follow the owner: the blocking finding
- The flat query fee is `DEFAULT_PRICING.queryUsdMicros = 50_000` (`pricingService.ts:47-51`, env `PRICE_QUERY_USD`).
- `chargeFlatFee` (`v1QueryService.ts:287-315`) debits **`channel.userId`**, the owner. Keyed token metering also bills
  `channel.userId` (`:230-237`). The spend pre-gate checks the **caller's** wallet
  (`costGovernance.ts:148`, `v1ForwardAuthController.ts:121-125`).
- So a naive public flag would **bill us for every outsider's query**. The x402 payer's credit would be left unused,
  because the code assumes payer = owner.
- **Fix:** an explicit bill-to user (the caller: `principal.ownerUserId` for a key, the payer's shadow user for x402) passed
  into `chargeFlatFee`.
- **Naming needs no resolver change.** Retrieval sends `X-User-Id: channel.userId` with the owner's context
  (`widgetService.ts:130,177,250-258`). The collection name stays `cc-{ownerId}-{contextId}-default`, whoever asks.
  `nameGuardrail.test.ts` is untouched.
- **Session leak on a shared collection:** session reuse only checks the `v1:${channel.id}` sentinel
  (`v1QueryService.ts:183-186`). Caller B could pass caller A's `session_id` and continue A's conversation. Public
  queries must bind the session to the caller (key id or payer id) or refuse a supplied `session_id`.

### 1c. What the read tools would expose
| Tool | Route | Returns | Risk if "public" covered reads |
|---|---|---|---|
| `get_transcript` | `GET /v1/videos/:yt/transcript` (`v1TranscriptController.ts:61-131`) | the **full transcript**, timed segments, free | the whole curated corpus, one talk at a time, free; ToS/copyright exposure |
| `list_sources` / `get_source` | `GET /v1/channels/:id/sources`, `/v1/sources/:id` | metadata only (title, URL, duration, source) | low |
| `get_status` | `GET /v1/jobs/:id` | job counts and **our ingest spend** | leaks internal cost |

**Plan rule:** public covers `action === 'query'` only. All reads stay owner-only. Exposing transcripts is Q1.
Citation snippets are currently uncapped chunk text (`v1QueryService.ts:377,470`). For public collections TC1 caps each
snippet (proposed 400 chars) so answers behave like search results.

### 1d. Metadata storage and filtering
- `videos` holds title, `duration_seconds`, `published_at`, `source_youtube_channel_title`, language, `transcript_source`,
  plus an unused `tags TEXT[]` (init.sql:144-166, 015:101-107). Collection ingest does not fill `description` or `tags`
  (`ingestJobService.ts:766-780`). There is **no conference, year or speaker column**.
- The Qdrant chunk payload is set by chat-copilot's `TranscriptImportController.cs:276-331`. Its tags include `content_id`
  (the video uuid), `content_title`, `content_url`, `start_time`, `end_time`, `channel_name` and `upload_date`.
  There are no conference or speaker tags.
- **Citations already carry what `search_talks` needs:** `locator.start_seconds`, `end_seconds` and a `url` with `&t=`
  (`v1QueryService.ts:14-25,112-124,444-473`; capped at 5, issue #28).
- **There is no metadata filtering at all today.** `top_k`/`source_types` are not forwarded (`widgetService.ts:268-276`).
  chat-copilot searches with no tag filter (`KernelMemoryRetriever.cs:268-273`, "Don't filter by document ID").
- **Proposed storage:** a Postgres `talk_metadata` table (video_id FK, conference, year, speakers TEXT[], event label),
  the source of truth that is filtered with SQL.
- **Proposed filtering:** Postgres pre-filter → list of `content_id`s → passed to chat-copilot as a Kernel Memory
  `MemoryFilter` (OR over `content_id`). This needs a **small chat-copilot change** (Q3).
  - Not re-tagging Qdrant: that would mean a re-import, which is a hard stop.
  - Not one collection per conference: an unfiltered question would fan out to ~9 chat-copilot calls.
  - Not post-filtering citations: it returns empty answers whenever the top-5 miss the filter.

### 1e. Measurement today
- Per call we record `token_transactions` (bill-to user, `api_key_id`, `x402_payment_id`; **no channel column**; the
  flat fee names the collection only in `description`). Also `programmatic_api_key_audit` (keyed only, no channel),
  `x402_payments` (payer, amount, resource URL) and a `chat_sessions` row per new session.
- Nothing links (collection, caller, free/paid, fee) in one row.
- **Proposed:** `collection_query_events(id, collection_id, caller_kind key|payer|anon, user_id, api_key_id,
  payer_address, ip_hash, free BOOLEAN, fee_usd_micros, x402_payment_id, status, created_at)`, written on every public
  query outcome. Calls, unique callers, repeat callers and free→paid conversion are then `GROUP BY` queries (TC5).

### 1f. Free allowance today
- None. The only free thing is the signup trial (`users.trial_tokens_remaining`, payers 0). Redis `v1:rl:` is a per-minute
  rate limit, not an allowance.
- **Keyed hook:** forward-auth (`v1ForwardAuthController.ts:121`) and `v1SpendPreGate` must let a public query with free
  allowance through before `checkQueryBudget`, or an empty wallet gets a 402. Then `chargeFlatFee` consumes a free unit
  (Redis `v1:free:u:{userId}:{yyyymmdd}`) instead of debiting.
- **Keyless hook:** `x402Payment.ts:293-301`, before `sendPaymentRequired` when there is no `PAYMENT-SIGNATURE`.
  - **Identity gap:** an unsigned keyless request has no payer identity. The address exists only after verify, so the
    only per-caller key is the client IP (APISIX real-ip, `v1-x402-pay.json`). A keyless free allowance is therefore
    per IP, with a global daily cap as backstop (Q4).

### 1g. Ingest and bandwidth facts
- Captions-first runs in the transcriptor worker (`cloud-vm-processor.py:1418-1465`). It does a metadata probe, then one
  json3 caption track (manual before auto; `captions.py:116-138`), and falls back to proxied audio at ≤64 kbps plus Whisper.
- All three yt-dlp calls go through the Webshare residential proxy. Datacenter IPs fail the bot check
  (`PROXY_CHAIN_PLAN.md:8-9`).
- **Playlist expansion and video metadata use the YouTube Data API from the API pod** (`YOUTUBE_API_KEY`,
  `services/youtube/fetcher.ts`), **not the proxy**. So curation listing costs no proxy bandwidth.
- Ingest limits: ≤4 h per video, ≤200 per channel, ≤10 channels and ≤500 videos per job (`ingestJobService.ts:186-190`).
  `min_duration_seconds` and the Shorts filter (#27) apply to expansion. Explicit video URLs are never filtered.
- `transcript_cache` records `source` (captions|whisper) but **no bytes**. No measured proxy MB-per-video exists
  anywhere in the repos or docs. The captions figure in `ISSUE_18_AUDIO_BITRATE.md:117-119` ("a few KB") covers the
  subtitle file only, not the probe.
- Ingest into a collection debits the owner's wallet at the rate card: $0.10/min standard
  (`pricingService.ts:88-104`). For a house collection that is an internal debit, not spend (Q2).

## §2 Milestones

Each milestone is one branch per repo off the base above. Deploys, migrations on real DBs, ingest runs and submissions
are owner-gated as in §0.

### TC0. Measured pilot (owner-run, no code)
- **Scope:** create the house collection with the existing `create_collection` + `add_sources` on **20 talks** chosen
  across the §3 sources, standard quality. The owner reads the Webshare usage before and after.
- **Output:** measured MB per talk (captions and any Whisper fallback), caption coverage from `transcript_source`, and
  minutes. §3's estimate is then replaced with the measurement and the full-ingest projection is re-checked against the cap.
- **Expected:** ~45 MB of proxy (≈20 × 2.25 MB), ~550 min, ≈$55 internal wallet debit at list price; real cost under $1.
- **Gate:** owner approval (Q7). This collection becomes the public one later. No rename and no re-ingest; TC1's
  migration only flips `visibility`.

### TC1. Public collections core (rag-widget)
- **Migration 019** (idempotent, mirrored in init.sql, `.down.sql`):
  - `channels.visibility TEXT NOT NULL DEFAULT 'private' CHECK (visibility IN ('private','public'))`
  - the `collection_query_events` table (§1e)
- **Authorization:** the public branch in `authorizeChannelAccess` for `query` only; the same rule in
  `x402PaidRequest.ts:280`. `priceQuery` refuses a non-owner of a private collection with 403 **before** any 402.
- **Billing:** bill-to = caller in `chargeFlatFee` for public collections. Private collections are unchanged.
  - Separate price config `PRICE_PUBLIC_QUERY_USD` (Q4), so the private $0.05 stays put.
  - The pre-gate checks the caller's wallet (already true) and skips it while free allowance remains.
- **Free allowance:** keyed per user per UTC day; keyless per IP per day; a global free cap per day. Redis counters,
  env-configured. Free answers carry no `PAYMENT-RESPONSE`. Redis-down policy: **fail closed to paid**, never fail open
  to free.
- **Sessions:** on public collections, `session_id` binds to the caller (key id / payer address / IP hash); a foreign one
  → 404.
- **Excerpts:** citation snippets on public collections are capped (400 chars, word boundary).
- **Events:** one `collection_query_events` row per public query outcome (free, paid, refused-for-funds).
- **Tests:**
  - authorization matrix: owner / non-owner × private / public × query / read / transcript; reads stay 404
  - billing: bill-to is the caller; the owner's wallet is untouched
  - free counters: per user, per IP, global, Redis-down → paid
  - x402: free served before 402 while allowance remains; a non-owner 402 on private → 403
  - session binding; snippet cap; event rows
  - migration validated in throwaway Docker Postgres both ways (fresh init.sql; 018 + 019); `nameGuardrail.test.ts` green
- **Deploy:** api-service image + migration 019 (init container). No APISIX change: `v1-x402-pay.json` already covers
  `POST /v1/collections/{id}/query`.
- **Live check:** an owner key on a second test account queries the pilot collection after the owner flips it public
  (one SQL update, owner-run): free first, then paid; the owner's wallet is unchanged; events are written.

### TC2. Talk metadata, curation and the full ingest (rag-widget scripts; owner-run ingest)
- **Migration 020:** `talk_metadata(video_id PK FK videos ON DELETE CASCADE, collection_id, conference, conference_slug,
  year, speakers TEXT[], event_label, created_at, updated_at)` with indexes on (collection_id, conference_slug, year)
  and a GIN index on speakers.
- **Curation script** (`scripts/talks/curate.ts`, read-only):
  - YouTube Data API `playlistItems` + `videos` for each §3 playlist, with the key read from the shell or run in-cluster (Q6).
  - Writes a reviewed CSV `data/talks/2026.csv`: youtube_id, conference, year, title, speakers, url, published_at,
    duration, views.
  - Speakers are parsed per conference from the title/description pattern, then fixed by hand.
  - Selection follows Q5.
- **Loader script** (`src/scripts/talks-load.ts`, compiled into the image like the x402 reconcile CLI). Dry-run by
  default; `--apply` is owner-run by `kubectl exec`:
  - prints the total minutes and the proxy estimate first
  - calls `add_sources` with explicit video URLs (≤500 per job; explicit ids are unfiltered)
  - upserts `talk_metadata` for completed videos
- **Tests:** CSV parsing and validation, speaker parser fixtures per conference, loader dry-run output, the upsert is
  idempotent; migration both orders.
- **Deploy:** image + migration 020.
- **Ingest:** owner approval with the stated bandwidth and $ (Q8). Stop rule: halt if the measured run rate projects
  above 3.5 GB.

### TC3. `search_talks` endpoint, filters and MCP tool (rag-widget, chat-copilot, mcp-shim)
- **Endpoint `POST /v1/talks/search`** `{question, conference?, year?, speaker?}`:
  - resolves the house collection from config (`TALKS_COLLECTION_ID`)
  - filters `talk_metadata` in SQL (conference by slug, year, speaker by case-insensitive match)
  - an empty match → 200 with `answer: null`, `citations: []`, no charge
  - an unknown conference → 400 listing the valid values
  - otherwise queries with the `content_id` allowlist
  - returns `{answer, citations[{title, conference, year, speakers, url, start_seconds, end_seconds, snippet}]}` and the
    TC1 billing/free/events semantics
- **chat-copilot (Q3):** an optional `contentIds` list on the chat request that becomes a Kernel Memory `MemoryFilter`
  (OR over `content_id`) in `KernelMemoryRetriever`. Absent = today's behaviour. Tests in the webapi test project; the
  warning bar is held (memory: chat-copilot warning bar).
- **x402:** the route is added to the paid routes, to `priceQuery`, to `v1-x402-pay.json` (APISIX path list),
  `/.well-known/x402` and the Bazaar extension. The x402 header-size test stays under 3 KiB.
- **mcp-shim:** a `search_talks` tool, 1:1 with the endpoint, payable. The description lists the conferences and that
  answers cite video URL + `start_seconds`. `SERVER_VERSION`/`package.json`/`server.json` → 0.3.0; tool-count, protocol
  and payable-set tests updated.
- **OpenAPI:** the lead adds the path to `openapi-v1.yaml`.
- **Deploy:** api-service, chat-copilot-webapi and mcp-shim images; the APISIX configure Job is re-run.
- **Live checks:** keyed and keyless `search_talks` with and without filters; a timestamped URL opens at the cited second;
  `get_transcript` on a curated talk by a non-owner → 404.

### TC4. Listing and distribution (docs only; the owner submits)
- **Prepared texts** in `docs/milestones/TALKS_LISTINGS.md`:
  - **Official MCP Registry:** republish `io.llmexpert/transcription` 0.3.0 by DNS auth (0.2.1 is also unpublished).
    The schema has no pricing field, so the description carries price and free allowance.
  - **Smithery:** submit by URL; it scans `tools/list` from `SmitheryBot/1.0`, which works keyless today.
    `/.well-known/mcp/server-card.json` is optional.
  - **Glama:** a Connector with the HTTPS URL; claim by DNS TXT `_glama-claim.llmexpert.io` (avoids a new
    `.well-known` path, which would need both ingress files).
  - **PulseMCP:** **submissions paused** ("temporarily paused", page last updated 2026-09-03); it says it will pick up
    servers from the official registry, so nothing to submit.
- **Gate:** every submission is owner-only, in chat, after TC3 is live.

### TC5. Measurement report (rag-widget script)
- A read-only `src/scripts/talks-report.ts` over `collection_query_events` (+ `x402_payments`) for a date range: calls/day,
  free vs paid, unique callers by kind, repeat callers (≥2 distinct days), free→paid conversion (callers whose first paid
  event follows a free one), revenue, top conferences/filters. Owner-run by `kubectl exec`.
- **Day-30 readout** goes into this doc. Tests on fixtures.
- TC1 already writes the events. TC5 can ship with TC3 if small.

### TC6. Refresh path (later)
- `curate.ts --since <date>` diffs the playlists against `talk_metadata` and emits new rows. The loader adds them. Weekly,
  run by hand first; a k8s CronJob only after a month of clean manual runs (owner decision then).
- **Known upcoming:** KubeCon NA 2026 (Nov 9–12), re:Invent 2026 (Nov 30–Dec 4), AI Engineer NYC 2026 per-talk cuts
  (only two full-day livestreams so far), GitHub Universe 2026 (Oct 28–29).

## §3 Source list

**Method:**
- **Counts** are each playlist's own header via an Invidious mirror (YouTube pages would not load in the research tools;
  no Data API key is available without opening secrets). They are as of "updated N weeks ago" and may include highlight
  clips and unavailable entries.
- **"Take"** is the proposed selection after a ≥10-minute filter and Q5's rule.
- **Minutes** = take × the median talk length sampled from each playlist (estimates).
- **Caption coverage is unverified.** Sampled CNCF, AI Engineer, Google Cloud, Microsoft and Google transcripts contain
  auto-caption artifacts, so they have at least auto-captions. AWS, PyCon, OpenAI and Claude-channel coverage is not
  checked. The table assumes **95% captions, 5% Whisper fallback**; TC0 measures it.

**Bandwidth model (estimate, no measurement exists):**
- **Captions path per talk:** metadata probe (player-API JSON for the android/ios/tv clients, plus watch page and player
  JS when fetched) ≈ 1.5 MB, plus json3 captions ≈ 20 KB per minute. A ×1.5 factor covers bot-check retries.
  ≈ **2.25 MB + 0.03 MB/min**.
- **Whisper fallback:** **0.45 MB/min** (≤64 kbps, #18), plus the probe.
- **Not counted:** YouTube Data API listing and expansion (API pod, not the proxy); cache hits (no fetch).

| Source (2026 unless noted) | Playlist | Videos (exact header) | Take | Est. min | Captions MB | Whisper MB (5%) | Total MB |
|---|---|---|---|---|---|---|---|
| AI Engineer World's Fair (Jun 29–Jul 2) | youtube.com/playlist?list=PLDyBmFH9HlVc (@aiDotEngineer) | 392 | 120 | 2,800 | 354 | 63 | 417 |
| AI Engineer Europe (Apr 8–10) | …?list=PLcfpQ4tk2k0W4IhTx8dgBjTEYRmbEHcpP | 247 | 60 | 1,300 | 174 | 29 | 203 |
| KubeCon + CloudNativeCon EU (Mar 23–26) | …?list=PLj6h78yzYM2MXCOWSN9CqqID6OOvF7wxL (@cncf) | 411 | 70 | 2,100 | 220 | 47 | 267 |
| Google Cloud Next '26 (Apr 22–24) | …?list=PLFZU5nT4APFA (Google Cloud Events) | 159 | 60 | 2,200 | 201 | 50 | 251 |
| Microsoft Build | …?list=PLlrxD0HtieHicIn65R7Oi_1nFXQr4SbtU (Microsoft Developer) | 224 | 50 | 1,500 | 158 | 34 | 192 |
| PyCon US (May) | …?list=PL2Uw4_HvXqvYg5fYUg9tzVrY3zCT7W7Y7 (@PyConUS) | 165 (~30 unavailable) | 40 | 1,200 | 126 | 27 | 153 |
| Google I/O (May) | …?list=PLOU2XLYxmsIJ6IFQouiKfM169TVOKx6Ej (Google for Developers) | 68 | 30 | 700 | 89 | 16 | 104 |
| Code with Claude: SF (May 6) + London (May 19) | …?list=PLmWCw1CzcFim2obQ-w3ohbULOfwp5lApR, …?list=PLmWCw1CzcFilPJdvw6scjHjbBripZWFps (Claude) | 19 + 37 | 56 | 1,580 | 173 | 36 | 209 |
| OpenAI DevDay (Sep 29) | …?list=PLVE0XvC14ML8 (@OpenAI) | 8 | 8 | 167 | 23 | 4 | 27 |
| **Total** | | | **494** | **≈13,550** | **≈1,520** | **≈306** | **≈1.8 GB** |

**Against the 5 GB cap:**
- **Base estimate:** ≈1.8 GB, 36% of the cap.
- **Sensitivity:** if probes cost twice the model and 20% of talks fall back to Whisper, captions ≈3.0 GB plus
  Whisper ≈1.2 GB gives **≈4.2 GB**, too close. Hence TC0 first and the 3.5 GB stop rule in TC2.
- **Other usage:** the cap is shared with any other proxied ingest in the same period. The owner should account for it
  when approving.

**Deferred or excluded:**
- **Deferred to refresh (TC6):** AWS re:Invent 2026 (not held until Nov 30–Dec 4; the 2025 playlist has 585 videos
  ≈29,000 min, too large and not 2026), KubeCon NA 2026 (Nov 9–12), AI Engineer NYC 2026 (Oct 12–14; only livestreams
  so far), GitHub Universe 2026 (Oct 28–29).
- **Excluded:** React Conf (no 2026 edition found; the 2025 edition has 26 talks), NVIDIA GTC 2026 (YouTube has mostly
  clips; sessions are on NVIDIA On-Demand).
- **Not found:** the Code with Claude Tokyo playlist.
- **Candidate:** AGNTCon + MCPCon Europe 2026 (58 recorded sessions per its recap; YouTube channel URL not confirmed;
  very on-topic). A community transcript archive of it exists as a GitHub MCP repo.

**$ for the full ingest (estimate):**
- **Proxy:** ≈1.8 GB from the already-bought plan ($1–5/GB ≈ $2–9 of its value).
- **Replicate Whisper:** ≈680 min × ~$0.0009/min ≈ **$0.60**.
- **Embeddings:** ≈2.7 M tokens, model price unverified, expected under a few dollars.
- **Internal wallet debit at list price:** 13,550 min × $0.10 ≈ **$1,355**. This is not real money if the owning
  account is credited by admin grant (Q2).

## §4 Pricing proposal

- **Market:**
  - Web-search calls cost about $0.004–0.016 (Exa $0.004–0.007, Brave $0.005, Tavily $0.008–0.016), and all have
    free monthly tiers.
  - No registry server offers conference-talk search; the nearest is a single-event community archive.
  - Our cost per cited answer is ~$0.01 (`PRICING_COST_ANALYSIS.md:37-39`, LLM answer; the embedding search is negligible).
- **Proposal: `search_talks` at $0.02 per query**, keyed or x402.
  - It is ~2× our cost, and 3–4× a raw web search, for a synthesized answer with timestamped citations from a curated
    corpus.
  - $0.05 was the private-collection fee, priced for owners querying their own ingest. For a 30-day traffic test it
    is too far above the alternatives an agent can pick at runtime.
  - Private collections keep $0.05 (separate config).
- **Free allowance:**
  - **20 queries per day per account** for keyed callers (per user, not per key, so minting keys gains nothing)
  - **3 per day per IP** for keyless callers (IP is the only identity before payment, §1f)
  - a **global free cap of 500 per day**, beyond which everyone pays
  - Worst-case free exposure is ≈500 × $0.01 = **$5/day, ≈$150 over the 30-day test**.
- **Facts not verified:**
  - whether the CDP facilitator charges per settle at $0.02 (T3 settled live payments, but no fee line was recorded)
  - whether $0.02 clears any x402 client minimums

## §5 Owner questions (each with the planner's recommendation)

1. **Full transcripts of curated talks to non-owners** (`get_transcript`, `list_sources`, `get_source` on the public
   collection)? **Recommend: no.** Public covers queries only. Answers carry short excerpts (≤400 chars) with the video
   URL and start time, like search. Transcripts and source lists stay owner-only.
2. **Which account owns the house collection, and how is ingest paid?** **Recommend:** a dedicated "LLMExpert Talks"
   user created through the normal signup. An admin credit grant covers the list-price ingest debit (≈$1,355 internal,
   no real money); real costs are the §3 proxy and Replicate figures. The owner's personal wallet stays clean, and the
   collection's spend shows separately.
3. **May TC3 change chat-copilot** (an optional `contentIds` filter on the chat request; additive, absent = today)?
   **Recommend: yes.** It is the only way to support conference/year/speaker filters without re-importing vectors.
   If no, TC3 ships without filters; the conference can only go in the question text.
4. **Price and free allowance:** **Recommend** $0.02 per `search_talks` call; 20 free/day per keyed account; 3 free/day per
   IP keyless; a global free cap of 500/day; private-collection queries stay $0.05.
5. **Source set and selection rule:** **Recommend** the §3 set (≈494 talks, ≈13,550 min). Within each playlist: drop
   items under 10 minutes, keynote-only and highlight clips, then take the top-N by views. Talks are reviewed in the
   CSV before ingest; AGNTCon + MCPCon is added if its channel is confirmed. re:Invent and KubeCon NA come in the refresh
   path after their November/December events.
6. **YouTube Data API key for curation:** **Recommend** running `curate.ts` in-cluster by `kubectl exec` with the API
   pod's existing `YOUTUBE_API_KEY`, so the key is never copied. Alternative: the owner exports a key in their own
   shell. The rig never sees a key either way.
7. **TC0 pilot:** **Recommend: approve.** 20 talks, ≈45 MB proxy estimate, ≈550 min, ≈$55 internal debit. The owner reads
   Webshare usage before and after.
8. **Full ingest gate:** **Recommend:** approve after TC0, at ≈1.8 GB estimated (to be re-projected from TC0), with a hard
   stop at 3.5 GB of measured proxy use for this ingest.
9. **Directories:** **Recommend:** after TC3 is live, the owner submits to the official MCP Registry (0.3.0), Smithery
   and Glama (DNS claim); PulseMCP is skipped while paused (it imports from the registry). The 0.2.1 republish is folded
   into 0.3.0.
10. **Test success bar:** **Recommend** judging the 30-day test on ≥50 unique callers, ≥10 repeat callers and ≥5 paying
    callers. Below that, keep the collection queryable but stop the refresh work.

## §6 Owner decisions (2026-10-21, in the lead's pane: "go with the recommendations")

All ten §5 recommendations are adopted:
1. Public covers **queries only**. `get_transcript`, `list_sources`, `get_source` and `get_status` stay owner-only; public answers carry
   excerpts of ≤400 chars with video URL and start time.
2. A dedicated **"LLMExpert Talks"** account owns the house collection; an admin credit grant covers the list-price ingest debit. The owner
   creates the account (the rig does not create accounts or handle its credentials).
3. TC3 **may change chat-copilot**: an optional, additive `contentIds` filter on the chat request.
4. **$0.02** per `search_talks` call (`PRICE_PUBLIC_QUERY_USD`); free allowance 20/day per keyed account, 3/day per IP keyless, global
   500/day; private-collection queries stay $0.05.
5. The §3 source set and selection rule (drop <10 min, keynote-only and highlight clips; top-N by views; CSV reviewed before ingest;
   AGNTCon + MCPCon added if its channel is confirmed; re:Invent and KubeCon NA via the refresh path).
6. `curate.ts` runs in-cluster by `kubectl exec` with the API pod's existing `YOUTUBE_API_KEY`; the key is never copied.
7. **TC0 pilot approved**: 20 talks, ≈45 MB proxy, owner-run, Webshare usage read before and after.
8. Full ingest approved **after TC0**, re-projected from the pilot's measurement, hard stop at 3.5 GB measured proxy use. The lead brings
   the re-projection to the owner before the run.
9. Directories after TC3 is live: official MCP Registry at 0.3.0 (folds in the 0.2.1 republish), Smithery, Glama (DNS claim); PulseMCP
   skipped while paused. Every submission is done by the owner, in chat, at that time.
10. 30-day success bar: ≥50 unique callers, ≥10 repeat callers, ≥5 paying callers.

Unchanged: deploys, migrations on real databases, ingest runs and submissions each need the owner's word when they come up.

## §7 TC0 pilot list (planner, 2026-10-21)

**How the list was built:**
- §5 Q5 rule: drop anything under 10 minutes, keynotes and highlight clips; prefer the most-viewed.
- The quota follows the §3 shares (3/2/3/2/2/2/2/3/1).
- Every id and duration was read from the playlist page on the Invidious mirror (YouTube pages do not load in the
  research tools; no Data API key).
- View counts came from the AI Engineer channel's popular list and from view-sorted search for Build, PyCon and I/O.
  No views are shown for KubeCon, Cloud Next, Code with Claude or DevDay; those were picked by playlist position.
- **Likely main-stage swaps:** two AI Engineer picks looked like main-stage slots ("Why Software Factories Fail" and
  "Building pi in a World of Slop"), so they were swapped for the next most-viewed breakouts (rows 2 and 4).
- Speakers are given where the title or page shows them. Row 1's speaker is not shown.

| # | Conference | URL | Title | Speaker(s) | Duration |
|---|---|---|---|---|---|
| 1 | AI Engineer World's Fair 2026 | https://www.youtube.com/watch?v=cJ0EOzey--o | Jev CEO: I made ChatGPT, now I'm building what's next | — | 18:05 |
| 2 | AI Engineer World's Fair 2026 | https://www.youtube.com/watch?v=eZ8WWZzoaR0 | Homa: The End of TCP for AI Clusters | John Ousterhout | 18:48 |
| 3 | AI Engineer World's Fair 2026 | https://www.youtube.com/watch?v=Sir59K8ZDPU | Why Agentic Systems Need Ontologies | Frank Coyle | 21:18 |
| 4 | AI Engineer Europe 2026 | https://www.youtube.com/watch?v=ow1we5PzK-o | The Multi-Agent Architecture That Actually Ships | Luke Alvoeiro | 18:31 |
| 5 | AI Engineer Europe 2026 | https://www.youtube.com/watch?v=C_GG5g38vLU | Harnesses in AI: A Deep Dive | Tejas Kumar | 20:27 |
| 6 | KubeCon + CloudNativeCon EU 2026 | https://www.youtube.com/watch?v=9ebYq4cbjIY | OpenFeature Update From the Maintainers (title truncated on the page) | Lukas Reining, André Silva, Thomas Poignant, Alexandra Oberaigner | 29:57 |
| 7 | KubeCon + CloudNativeCon EU 2026 | https://www.youtube.com/watch?v=SEBoBbyUdz0 | Achieving Resilient Multi-Cluster AI Inference on Kubernetes (title truncated on the page) | Wei-Cheng Lai, Han-Ju Chen | 28:56 |
| 8 | KubeCon + CloudNativeCon EU 2026 | https://www.youtube.com/watch?v=VCNxcBjVOIk | Unleashing Event Driven Capabilities With KEDA | Jorge Turrado, Zbynek Roubalik | 31:51 |
| 9 | Google Cloud Next '26 | https://www.youtube.com/watch?v=u0zMGoRFW2U | Defend web, API, and AI services from internet-based attacks | — | 36:45 |
| 10 | Google Cloud Next '26 | https://www.youtube.com/watch?v=x-5sKEClzlM | Build production-ready and hybrid AI apps with Gemini and Firebase | — | 38:01 |
| 11 | Microsoft Build 2026 | https://www.youtube.com/watch?v=1h8UU_OVRTE | Scott and Mark learn…how agents reshape software engineering (BRK247) | Scott & Mark | 46:52 |
| 12 | Microsoft Build 2026 | https://www.youtube.com/watch?v=ZsPq5ZVj3fE | Data, apps, and agents: the future of app dev with Rayfin (BRK225) | — | 31:45 |
| 13 | PyCon US 2026 | https://www.youtube.com/watch?v=LIEsWtEUxrQ | Fall In Love With CSS | Piper Thunstrom | 32:11 |
| 14 | PyCon US 2026 | https://www.youtube.com/watch?v=PZu6LyiZVbM | Free threaded Python past, present and future | Thomas Wouters | 30:26 |
| 15 | Google I/O 2026 | https://www.youtube.com/watch?v=2n41YjR5QfU | Software engineering at the tipping point | — | 39:39 |
| 16 | Google I/O 2026 | https://www.youtube.com/watch?v=uT7MVcCQ4rw | What's new in Web UI | — | 43:55 |
| 17 | Code with Claude 2026 (SF) | https://www.youtube.com/watch?v=IMZa42k6L6M | What's new in Claude Code | — | 24:56 |
| 18 | Code with Claude 2026 (SF) | https://www.youtube.com/watch?v=DlTCu_pNDHE | Live coding session with Boris Cherny and Jarred Sumner | Boris Cherny, Jarred Sumner | 32:00 |
| 19 | Code with Claude 2026 (London) | https://www.youtube.com/watch?v=tuY2ChJIx48 | Beyond the basics with Claude Code | — | 47:20 |
| 20 | OpenAI DevDay 2026 | https://www.youtube.com/watch?v=wZYnJfL4c2Y | ClawLabs: Building Open Source Together | — | 34:50 |

**Totals:**
- 37,593 s ≈ **627 minutes**; **634 billed minutes** (per-video `ceil`).
- Quote at standard: **≈$63.40**, an internal debit to the house account.

**Bandwidth estimate (the §3 model):**
- Captions: 20 × 2.25 MB + 627 min × 0.03 MB ≈ **64 MB**.
- At a 5% Whisper fallback: +31 min × 0.45 MB ≈ 14 MB, so **≈78 MB in all**.
- §5 Q7's "≈45 MB" assumed 20 average talks; these run longer, about 31 min each. The figure is still about 1.5% of the
  5 GB cap.
- Worst case, if every talk fell back to Whisper: ≈330 MB.

**Owner steps.** The rig does none of these. The key lives only in the owner's shell as `LLMX_KEY` and is never pasted
into chat or a doc.
1. **Account:** sign up "LLMExpert Talks" (§6 Q2). Grant it admin credit of at least $65. Create an API key with
   read, write and query scopes and all channels. `export LLMX_KEY=…` in the owner's shell.
2. **Quiet proxy:** confirm no other ingest is running, so the Webshare delta is the pilot's alone. There is no
   job-list route, so check the dashboard for videos still processing, or ask the lead to check with read-only SQL.
3. **Webshare before:** note the bandwidth used (exact value and UTC time) on the Webshare dashboard.
4. **Quote** (free; it should show 20 accepted, 634 billed minutes, ≈$63.40):
   ```bash
   curl -s https://llmexpert.io/v1/quote -H "X-API-Key: $LLMX_KEY" -H 'Content-Type: application/json' \
     -d '{"urls":["https://www.youtube.com/watch?v=cJ0EOzey--o", "…the 20 URLs above…"],"quality":"standard"}'
   ```
5. **Create the collection** and record its `id` here (TC1 flips this same collection public; no rename, no re-ingest):
   ```bash
   curl -s https://llmexpert.io/v1/collections -H "X-API-Key: $LLMX_KEY" -H 'Content-Type: application/json' \
     -d '{"title":"Conference Talks 2026"}'
   ```
6. **Add the 20 URLs** at standard quality (explicit video URLs are never filtered):
   ```bash
   curl -s https://llmexpert.io/v1/collections/<id>/sources -H "X-API-Key: $LLMX_KEY" -H 'Content-Type: application/json' \
     -d '{"urls":[…the 20 URLs…],"quality":"standard"}'
   ```
7. **Poll** `GET /v1/jobs/<job_id>` every 30 s until `completed`, `partial` or `failed`.
8. **Webshare after:** wait about 15 minutes for the dashboard to catch up, then note the bandwidth used again.
9. **Report to the lead:**
   - before and after values
   - the job's final counts
   - `GET /v1/channels/<id>/sources`, which gives each talk's `transcript_source` (captions or whisper) and duration
   - any failures with their reason

**What the pilot answers:** MB per talk (after − before, ÷ 20, split by captions and whisper), caption coverage
(captions ÷ completed), and whether any talk failed. The lead re-projects §3's full ingest from these numbers before
the §6 Q8 run.

## §8 TC1 build plan: public collections core (planner, 2026-10-21)

**Branch:** `feat/tc1-public-collections` off rag-widget `origin/main` @ 905b658 (the local `main` ref is stale at 0c4383b;
do not use it). Repo: rag-widget only, mcp-shim untouched. No push, deploy or real-DB write. Heavy verifies need the
lead's slot, with jest `--maxWorkers=2` and `NODE_OPTIONS=--max-old-space-size=2048`.

**Goal:** a collection marked public can be queried by anyone through the existing
`POST /v1/collections/{id}/query`. The caller pays (keyed wallet or x402) or uses a daily free allowance. Every outcome
is recorded for TC5. Nothing else about the collection becomes visible to non-owners (§6 Q1).

### 8.1 Decisions (planner; the lead can veto)
- **D1. Price of a public-collection query in TC1 is `PRICE_PUBLIC_QUERY_USD` ($0.02, default 20_000 micros).**
  - `search_talks` (TC3) is a filtered front end over the same collection and the same answer. Two prices for one
    answer would let an agent pick the cheaper door.
  - The price follows the collection's visibility, not the route. Private collections keep `queryFee()` ($0.05)
    exactly as today.
- **D2. The public bypass lives in a new `authorizeCollectionQuery(principal, collectionId)`, used only by the
  collection-query route (keyed controller and the x402 halves). `authorizeChannelAccess` is not changed.**
  - So `POST /v1/query` (token-metered, would bill the owner), every read, `get_transcript`, `list_sources`,
    `get_source` and `get_status` stay owner-only by construction.
  - Rule: the `query` scope is still required (`ct_` tokens carry only `read`, so they stay refused). A public collection
    skips the owner and allowlist checks: the allowlist scopes the caller's own channels, and a public collection is
    not one of them. A private or missing collection behaves exactly as `authorizeCollectionAccess` does today
    (404/403).
- **D3. Bill-to is the caller on public collections.**
  - Keyed: `principal.ownerUserId`. x402: the payer's shadow user, which the payer principal already carries as
    `ownerUserId`.
  - Private collections keep billing `channel.userId`, unchanged.
  - The owner (house account) querying its own public collection follows the public rules too: it bills itself at
    $0.02 and has the same allowance.
- **D4. Free allowance, Redis counters per UTC day:**
  - per keyed **user** (not per key) `PUBLIC_FREE_QUERIES_PER_USER_DAY=20`
  - per keyless client IP `PUBLIC_FREE_QUERIES_PER_IP_DAY=3`
  - global `PUBLIC_FREE_QUERIES_GLOBAL_DAY=500`
  - Keys: `v1:free:u:{userId}:{yyyymmdd}`, `v1:free:ip:{ipHash}:{yyyymmdd}`, `v1:free:all:{yyyymmdd}`, TTL 48 h.
  - A unit is **consumed atomically at answer time**, one Lua script incrementing caller and global together: if either
    is over its limit, both are rolled back and the query is paid. If the query then fails, the unit is refunded
    (best effort).
  - **Pre-gates only peek.**
  - **Redis down, or any counter error, means "no free allowance": fail closed to paid**, never open to free (§6).
  - A value of 0 disables that tier.
  - x402 *paid* callers never use the IP allowance: a request that carries `PAYMENT-SIGNATURE` is paid.
- **D5. Sessions: public-collection queries are single-turn.** A supplied `session_id` on a public collection → **400**
  "session_id is not supported on public collections". The response still returns its new `session_id`, as the contract
  requires. This closes the cross-caller session leak (§1b) with no new column. Binding sessions to callers can come
  later if multi-turn is wanted.
- **D6. Excerpts:** on public collections each citation `snippet` is cut to ≤400 characters at a word boundary, with "…"
  appended when cut. Private collections are unchanged.
- **D7. Response:** `usage.fee_usd` is `"0"` on a free answer and `"0.02"` on a paid one. A free answer adds `usage.free: true`
  (additive; the lead adds both to `openapi-v1.yaml`). A free x402-path answer carries no `PAYMENT-RESPONSE`.
- **D8. Correction to §2 TC1:** "`priceQuery` refuses a non-owner of a private collection with 403 before any 402" is
  **not possible**. An unsigned keyless request has no payer identity (§1f), and private collections are queried by
  their paying owner through exactly that 402.
  - TC1 keeps today's order for private collections: a 402, then a 403 before settle, with no money moved.
  - For public collections the 403 at `x402PaidRequest.ts:280` is skipped.
- **D9. No shim change in TC1.** `query_collection`'s description says "$0.05 flat per call by default", which stays
  true for private collections. Public pricing and the free allowance reach agents through `search_talks` and its
  description in TC3. The house collection id is not published before TC3.

### 8.2 Files
| File | Change |
|---|---|
| `database/migrations/019_public_collections.sql` (+ `019_public_collections.down.sql`) | `channels.visibility TEXT NOT NULL DEFAULT 'private'` with CHECK `('private','public')`, added `IF NOT EXISTS` and the constraint guarded idempotently. `collection_query_events` table (§8.3). |
| `database/init.sql` | the same, mirrored (never init.sql alone) |
| `scripts/validate-migration-019.sh` (added in build, R3) | throwaway Docker Postgres harness for §8.6 |
| `src/db/models/Channel.ts` | `visibility` attribute |
| `src/db/models/CollectionQueryEvent.ts` (new) | model; v1 code imports it lazily (`await import`) so suites that mock config/db do not break |
| `src/services/pricing/pricingService.ts` | `publicQueryUsdMicros` (default 20_000, env `PRICE_PUBLIC_QUERY_USD`, same parsing as `PRICE_QUERY_USD`), `publicQueryFee(config)`, and `queryFeeFor(channel, config)` |
| `src/services/programmaticApiKey/authorization.ts` | `authorizeCollectionQuery` (D2) |
| `src/services/v1/publicAllowance.ts` (new) | `peekFree(caller)`, `consumeFree(caller)` (Lua, D4), `refundFree(caller)`, `ipHash(ip)`; fail closed |
| `src/services/v1/publicQueryEvents.ts` (new) | `recordPublicQueryEvent(...)`; failures are logged, never thrown |
| `src/services/v1/v1QueryService.ts` | flat billing takes the bill-to user and the fee from `queryFeeFor`; free path skips the debit; D6 snippet cap; D5 check; event write for public collections |
| `src/api/controllers/v1/v1CollectionController.ts` | `queryCollection` uses `authorizeCollectionQuery`; passes the caller identity |
| `src/api/controllers/v1/v1ForwardAuthController.ts`, `src/api/middlewares/v1SpendPreGate.ts` | on `POST /v1/collections/{id}/query` for a public collection with free allowance remaining (peek), skip `checkQueryBudget`; everything else unchanged |
| `src/api/middlewares/x402Payment.ts` | `priceQuery` returns the public fee for a public collection. Keyless free branch before `sendPaymentRequired` (8.4). |
| `src/api/middlewares/x402PaidRequest.ts` | skip the ownership 403 (`:280`) when the collection is public; the "no completed video" 409 stays; the query bills the payer at the public fee (the credit equals the price) |

`authorizeChannelAccess`, the resolver, `widgetService` naming and `nameGuardrail.test.ts` are not touched.

### 8.3 `collection_query_events`
Columns:
- `id UUID PK DEFAULT uuid_generate_v4()`
- `collection_id UUID NOT NULL REFERENCES channels(id) ON DELETE CASCADE`
- `caller_kind TEXT NOT NULL CHECK (caller_kind IN ('key','payer','anon'))`
- `user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL` (the keyed account or the payer's shadow user)
- `api_key_id UUID NULL REFERENCES programmatic_api_keys(id) ON DELETE SET NULL`
- `payer_address TEXT NULL`
- `ip_hash TEXT NULL`: sha256 hex of the client IP. **It is pseudonymous, not anonymous**, because the IPv4 space is
  small enough to reverse.
- `outcome TEXT NOT NULL CHECK (outcome IN ('free','paid','uncharged','failed'))`. 'uncharged' is the existing overshoot
  policy: answered, fee not collectable.
- `fee_usd_micros BIGINT NOT NULL DEFAULT 0`
- `x402_payment_id UUID NULL REFERENCES x402_payments(id) ON DELETE SET NULL`
- `created_at TIMESTAMPTZ NOT NULL DEFAULT now()`

Indexes: `(collection_id, created_at)`, `(user_id)`, `(ip_hash)`.

One row per public-collection query that reaches the query service (answered or failed). Requests refused at a pre-gate
(rate limit, 402) are not rows in TC1. The `ip_hash` is recorded for every caller kind, so TC5 can link a keyless free
caller to a later payer from the same IP. Private collections write nothing.

### 8.4 Keyless free branch (x402 path, no `PAYMENT-SIGNATURE`)
For an eligible collection query:
1. Validate the body first; a bad body → 400 as today.
2. Load the collection. If it is **public** and has ≥1 completed video:
   - `consumeFree({ ip })`. If it succeeds, answer through `v1QueryService.query` with free billing and the
     anonymous caller (`caller_kind 'anon'`, `ip_hash`). Bill-to is none; nothing is debited. Return 200.
   - Otherwise send the normal 402 at the public price.
3. Private or not ready → today's behaviour.

**Client IP:** `req.ip` (`app.set('trust proxy', 1)`) behind the x402 route's APISIX `real-ip`. The builder confirms in a
unit test that `req.ip` is the last `X-Forwarded-For` hop under that setting. **Not verified:** that this is the real
caller and not a gateway or shim address on the live MCP → shim → APISIX → app chain. If it were the shim, every keyless
MCP caller would share one 3/day counter. That is TC1 live check 3.

### 8.5 Tests (jest `--maxWorkers=2`)
- **Authorization matrix** for `authorizeCollectionQuery`: owner and non-owner × private and public; key with and
  without `query` scope; allowlisted key on a public collection; `ct_` principal → 403; missing or malformed id → 404;
  `kind='channel'` → 404.
- **Regression:** `POST /v1/query`, `GET /v1/videos/:id/transcript`, `GET /v1/channels/:id/sources`,
  `GET /v1/sources/:id` and `GET /v1/jobs/:id` by a non-owner on a public collection all still → 404.
- **Billing:**
  - a non-owner paid query debits the caller $0.02 and leaves the owner's wallet untouched
  - a private collection still debits `channel.userId` $0.05
  - the x402 payer is credited and debited the same 20_000 micros
  - `PRICE_PUBLIC_QUERY_USD` override and invalid values handled like `PRICE_QUERY_USD`
- **Allowance:**
  - the 21st keyed call in a day is paid
  - two keys of one user share the counter
  - the IP limit is 3
  - the global cap stops both kinds
  - a counter rollback when either side is over
  - a refund on query failure
  - **Redis down → paid** (keyed: budget check runs; keyless: 402)
  - 0 disables a tier
  - the day key rolls at UTC midnight
- **Pre-gates:** forward-auth and `v1SpendPreGate` let an empty-wallet caller through only when the target is public and
  allowance remains. A private target or an exhausted allowance → today's 402.
- **x402:**
  - a public query without a signature is answered free while allowance remains, with no `PAYMENT-REQUIRED` and no
    `PAYMENT-RESPONSE`
  - when exhausted: a 402 at 20_000
  - signed on public: settles and answers with no ownership 403
  - signed on private by a non-owner: the 403 before settle still holds
  - the paid-half re-price (`x402PaidRequest.ts:179`) matches the public 402
- **Sessions:** a supplied `session_id` on public → 400; private unchanged.
- **Snippets:** public cut at ≤400 chars on a word boundary with "…"; short ones untouched; private unchanged.
- **Events:** one row per outcome (free, paid, uncharged, failed) with the right caller fields; none for private; an
  insert failure never fails the answer.
- **Response:** `usage.fee_usd` "0" or "0.02"; `usage.free` present only when free.
- `nameGuardrail.test.ts` green, unchanged.

### 8.6 Migration validation (throwaway Docker Postgres only)
1. A fresh DB from the new `init.sql`: `visibility` defaults to 'private'; the table, indexes and CHECKs exist.
2. The previous release: `init.sql` at 905b658, then the runner applies 019. Same end schema, compared with
   `pg_dump --schema-only` of the two.
3. 019 applied twice is a no-op (idempotent).
4. `019 .down.sql` reverses it and 019 re-applies cleanly.

Record the commands and outputs in the handoff. Never against a real database.

### 8.7 Done when
- Every 8.5 test passes.
- Root bar at least as good as 905b658: lint 0 errors (warnings ≤1168), tsc 0, jest no new failures over 2058/13/0 plus
  the new tests.
- The 8.6 migration checks pass in both orders.
- Committed on `feat/tc1-public-collections` (not pushed).
- Handoff to the reviewer with the head hash, the bar numbers, the migration evidence and anything not verified.

### 8.8 Deploy and live checks (owner-gated, after review)
- **Deploy:** api-service image, with migration 019 via the init container. No APISIX, shim or chat-copilot change.
- **Making the pilot collection public** is a one-row `UPDATE channels SET visibility='public' WHERE id=…`, run by the
  owner on the real database after deploy.
- **Live checks:**
  1. A second account's key queries it: 20 free, then $0.02 from that account. The house wallet is unchanged. Event
     rows are written.
  2. A keyless MCP `query_collection`: 3 free answers, then a payment-required result at $0.02.
  3. Two different client IPs get separate keyless counters.
  4. A non-owner's `get_transcript` on a talk in the collection → 404.

### 8.9 TC1 rulings on the builder's handoff (planner, 2026-10-21; head cce552a)
I verified the head read-only: cce552a is one commit on 905b658 (`git merge-base --is-ancestor`), 30 files, rag-widget
only, with no mcp-shim path. `authorizeChannelAccess` is unchanged, and `authorizeCollectionQuery` matches D2.

- **R1 (code change). `usage.fee_usd` on a free answer is `"0.00"`, not `"0"`.**
  - Every outcome uses the one formatter, `microsToUsdString(feeCharged)`: free "0.00", uncharged "0.00", paid "0.02".
    `usage.free: true` alone marks a free answer.
  - This supersedes D7's literal `"0"`, which was my wording. The lead preferred one format, and a client that parses
    the field should never see two shapes for zero.
  - Code: `v1QueryService.ts:274` (at cce552a) becomes `fee_usd: microsToUsdString(feeCharged)`. Update the three test
    expectations that assert `'0'` (`x402Payment.public.test.ts:56`, `v1QueryService.public.test.ts:111,183`).
  - Goes back to the builder before the reviewer clears.
- **R2 (no change). The 400-character cap includes the ellipsis.**
  - `capSnippet` slices to `max − 1` and appends the single character "…", so a cut snippet is ≤400 characters in all.
    That is the intended reading of D6.
- **R3 (doc only).** `scripts/validate-migration-019.sh` is added to the §8.2 file list. It is the throwaway Docker
  Postgres harness for §8.6: both orders, idempotence, down/up. It touches no real database.

**Still unverified:** live check 3, whether `req.ip` is the real keyless caller on the MCP → shim → APISIX → app chain.
The unit test (`trustProxyClientIp.test.ts`) covers only the Express `trust proxy 1` behaviour.

**R1 done at e8351dc, verified by the planner (read-only):**
- e8351dc is one commit on cce552a: `v1QueryService.ts` plus the three test files, +6/−6. Line endings are unchanged
  (all LF before and after).
- `fee_usd: microsToUsdString(feeCharged)` applies to every outcome. `chargePublic` leaves `feeCharged = 0` on a free
  answer, so a free answer reads "0.00".
- Builder's bar: tsc 0, lint 0/1168, jest 2159/13/0 (not re-run by the planner).
- Handed to review-reviewer.

**Reviewer clearance:** review-reviewer cleared TC1 at **e8351dc**. The artifacts were committed docs-only by the builder at
**4db4d02**: 7 files under `docs/review/tc1/`, one commit on e8351dc, no other path; the planner verified this
read-only.
- **Reviewer's fresh gates on e8351dc:** lint 0/1168, tsc 0, jest 2159/13/0, build 0.
- **Migration:** the harness ran 46 PASS on throwaway Postgres.
- **Allowance Lua:** run on a real `redis:7-alpine`, including 16 concurrent callers against a global limit of 5.
- **Transcript regression:** a non-owner's transcript request on a public collection → 404.
- **Open for the owner's live checks:** live check 3 (`req.ip` on the MCP chain). The lead mirrors the OpenAPI changes
  (`usage.free`, `fee_usd`, public pricing, the session_id 400).

### 8.10 Lead close (2026-10-21)
TC1 closed at code head **e8351dc** (`feat/tc1-public-collections`, rag-widget; reviewer artifacts docs-only at 4db4d02; not pushed).
- Reviewer cleared e8351dc: lint 0/1168, jest 2159/13/0, tsc 0, build 0, migration 019 46 PASS (fresh, psql, compiled runner, down/up),
  real-Redis atomic/concurrent/refund check, transcript-on-public 404 proof (`docs/review/tc1/01-review-reviewer.md`).
- Lead independent run on the shared tree at e8351dc: tsc 0; lint 0 errors / 1168 warnings; jest 125 suites passed, 1 skipped;
  2159 passed / 13 skipped / 0 failed. Migration not re-run by the lead (builder and reviewer both ran it in throwaway containers).
- Not verified: the keyless caller IP on the live MCP → shim → APISIX → app chain (§8.8 live check 3).
- Deploy (owner-gated): api-service image + migration 019. Stacks on top of the undeployed 2026-10-20 release. Lead updates
  `openapi-v1.yaml` (public pricing, `usage.free`, `session_id` 400 on public) when it ships.

## §9 TC0 pilot run (lead, on the owner's instruction, 2026-10-22)

- The owner created the Talks API key (read, write, query) and saved it to `~/llmx-pilot/.talks-key` (mode 600). The lead uses it only as `$(cat …)`; it is never printed. The owner asked to keep it for the full run.
- Webshare **before: 2.01 GB**, read by the owner at about 20:56Z. Proxy quiet (no in-flight ingest jobs or processing videos).
- Quote `qt_rbqL5XaxtlHseEsFARs1HiG2`: **$6.34, 634 billed minutes, 20 accepted, 0 rejected**; wallet $13.16.
- **Collection `4282d397-a7f1-4e9f-bd3a-cdb4fc81887f`** "Conference Talks 2026" on the LLMExpert Talks account. TC1 flips this same collection public; no rename, no re-ingest. Its `collection_token` is in `~/llmx-pilot/collection.json` (mode 600).
- Job `377274b5-cc40-4843-afca-7071902c8dfc` accepted 20:57:05Z, status `processing`.

### §9.1 TC0 result (2026-10-22)

- Job `377274b5` **completed** at 21:04:44Z: 20/20 ready, 0 rejected, 0 credited; $6.34 charged; Talks wallet now $6.82.
- **Transcript sources:** captions 18, whisper 2. Both Whisper talks are Code with Claude ("Beyond the basics with Claude Code" 47.3 min, "What's new in Claude Code" 24.9 min). 626.5 min total.
- **Webshare:** 2.01 GB → **2.20 GB** (the owner's reading after about 21:20Z), so **≈190 MB** for 20 talks (±10 MB from the 0.01 GB display). No other video activity in the window (DB check).
- **Against the model:** the §3 model for this exact mix (18 captions talks, 554 caption-min, 72 whisper-min) gives ≈94 MB. Measured is **≈2× the model**.
  - About 9.5 MB per talk and 0.30 MB per minute overall.
  - If the Whisper part matches the model (≈37 MB), a captions talk costs ≈8.5 MB against 3.2 MB modelled.
- **Full-ingest re-projection** (494 talks, ≈13,550 min):

  | Method | Projection |
  |---|---|
  | per minute (0.30 MB/min) | ≈4.1 GB |
  | per talk (9.5 MB) | ≈4.7 GB |
  | by component (captions 8.5 MB/talk, 10% whisper minutes at 0.45 MB/min) | ≈4.4 GB |

  **≈4.1–4.7 GB**, above TC2's 3.5 GB stop rule.
- The caption coverage was 90% against an assumed 95%. Code with Claude may be a Whisper-heavy source (its 56 talks ≈1,580 min ≈0.7 GB if all fall back).
- **Owner decision needed before TC2:** scope, cap, or a bandwidth fix (see the lead's report).

### §9.2 Owner decision after TC0 (2026-10-22)

- "No need to worry with the webshare GB usage, we have 10GB of usage available. Let's go ahead and do the full extract so we can publish the offering on the MCP registry."
- **The 3.5 GB stop rule is lifted.** Projection is 4.1–4.7 GB; Webshare showed 2.20 GB used of the 10 GB plan. The lead still halts the run and reports if usage nears the plan's remaining ≈7.8 GB. No bandwidth-fix work before the ingest.
- **Go for TC2:**
  - curation CSV via an in-cluster Data API run;
  - the `talk_metadata` migration, **renumbered to 021** (020 is the #34 wallet);
  - the loader;
  - the full ingest. The ingest run itself and the admin credit (≈$136 list-price debit to the Talks wallet) are confirmed with the owner at run time.
- TC3 (`search_talks`, 0.3.0) and TC4 (the registry) follow, as planned. Every deploy and publication still needs the owner's word.

## §10 TC2 build plan: talk metadata, curation and the full-ingest tooling (planner, read-only at rag-widget `25090a4`, 2026-10-22 21:2xZ)

**Lean, as the lead asked:** a migration, two in-cluster scripts, one local ingest script, and tests. TC3 (`search_talks`, 0.3.0) is next.
This refines §2 TC2. Where they differ, this wins.

### 10.1 Facts that change §2 TC2

- **The migration number is 021.** The last on `main` is `020_wallet_usd_micros` (§9.2).
- **The pilot's 20 talks are already in collection `4282d397-a7f1-4e9f-bd3a-cdb4fc81887f`.** Re-ingesting is a hard stop, so the ingest
  skips them explicitly. `accept()` also treats in-collection videos as free (`ingestJobService.ts:710-712`); that is a backstop, not
  the mechanism.
- **Price:** ingest is $0.01/min since #16, so ≈13,550 min ≈ **$136 list** to the Talks wallet (at $6.82 after TC0). The admin
  credit is owner-confirmed at run time (§9.2).
- **"Runs in-cluster with the pod's `YOUTUBE_API_KEY`" (§6 Q6)** means the curation code must be **in the image**: `src/scripts/`,
  compiled like `x402-reconcile-credit.ts`, not `scripts/`. The same applies to the metadata upsert, which needs the DB.
- **Three §3 playlist IDs are truncated** (13 characters, where real IDs are 34): AI Engineer World's Fair `PLDyBmFH9HlVc…`, Google Cloud
  Next `PLFZU5nT4APFA…`, OpenAI DevDay `PLVE0XvC14ML8…`. The other six look complete. These can't be guessed.

### 10.2 Decisions

1. **Migration `021_talk_metadata.sql`** (idempotent, mirrored in `init.sql`, with a `.down.sql`):
   `talk_metadata(video_id UUID PK REFERENCES videos(id) ON DELETE CASCADE, collection_id UUID NOT NULL REFERENCES channels(id) ON DELETE
   CASCADE, conference TEXT NOT NULL, conference_slug TEXT NOT NULL, year SMALLINT NOT NULL, speakers TEXT[] NOT NULL DEFAULT '{}',
   event_label TEXT, created_at, updated_at)`.
   - Indexes: `(collection_id, conference_slug, year)`, and a GIN index on `speakers`.
   - Validated in throwaway Docker Postgres both ways: fresh `init.sql`, and 020 → 021 then rerun. `nameGuardrail.test.ts` stays green.
2. **The source config, `src/scripts/talks/sources.ts`:** one entry per §3 source: `{conference, conference_slug, year, event_label?,
   take, playlistId?, channelHandle?, titleContains?}`.
   - An entry has either a full `playlistId`, or a `channelHandle` + `titleContains` that the curate script resolves through the Data API
     (`channels?forHandle` → `playlists?channelId`, matching on the title). This covers the three truncated IDs **without guessing**.
   - Every resolved playlist's id and title are printed, for the reviewer of the CSV.
   - AGNTCon + MCPCon gets an entry with `take: 0` until its channel is confirmed (§6 Q5).
3. **`src/scripts/talks-curate.ts`** (compiled; read-only; run by the lead with `kubectl exec … node dist/scripts/talks-curate.js > 2026.csv`, after
   deploy):
   - It uses `playlistItems` and `videos` (part `snippet,contentDetails,statistics`), with the key from the pod env. **It never prints the
     key.**
   - It applies §6 Q5:
     - drop anything under 10 minutes;
     - drop titles matching keynote or highlight patterns;
     - drop unavailable or private items;
     - rank by views and take `take` per source.
   - **It writes every candidate**, with a `selected` column and a `reason` (`short`, `keynote`, `highlight`, `below_take`,
     `unavailable`), so the review can override.
   - **Columns:** `youtube_id, selected, reason, conference, conference_slug, year, event_label, title, speakers, url, published_at,
     duration_seconds, views`.
   - **Speakers:** parsed best-effort by each source's title/description pattern (fixtures per source). Empty when unknown, fixed by hand
     in review.
   - Data API quota: about 2k units, well under the daily quota.
   - **The reviewed CSV goes into the platform repo at `docs/talks/2026.csv`, committed by the lead after the owner or lead review.** It
     holds public titles and URLs only.
4. **`scripts/talks/ingest.ts`** (local, runs on the lead's machine against `https://llmexpert.io/v1`, like TC0; the key is read from
   `~/llmx-pilot/.talks-key` and never printed):
   - It reads the CSV (`selected = true`).
   - It **lists the collection's existing sources** (`GET /v1/channels/<id>/sources`) **and skips those `youtube_id`s**, the pilot 20 and any
     earlier batch. That makes reruns safe.
   - **Dry-run by default:**
     - per conference: talks, minutes, billed minutes, the quote total;
     - **a proxy estimate at the TC0 measurement (0.30 MB/min, plus 9.5 MB per talk as the high case)**;
     - and `sufficient_funds` from `/v1/quote`.
   - **`--apply`** submits one `add_sources` job **per conference** (each ≤ 500; explicit URLs are never filtered), at standard quality, in
     §3 order. Then it polls each job to completion before the next, printing counts and `transcript_source` mix per job.
   - `--conference <slug>` runs one source at a time, so the lead can read Webshare between batches and halt near the plan's remaining
     ≈7.8 GB (§9.2).
   - It **stops** on `sufficient_funds: false` or any job `failed`. It never retries a paid job by itself.
5. **`src/scripts/talks-metadata.ts`** (compiled; run with `kubectl exec -i … node dist/scripts/talks-metadata.js --collection <id> [--apply] <
   docs/talks/2026.csv`):
   - It reads the CSV on stdin and, for each selected row, finds the `videos` row in that collection by `youtube_id`.
   - It **upserts** `talk_metadata`, idempotently (`ON CONFLICT (video_id) DO UPDATE`).
   - **Dry-run by default.** It reports matched / missing (not yet ingested) / updated counts, and runs again after each batch.
   - Rows for the pilot 20 come from the same CSV (they are in it as `selected`).
   - It never touches a video outside the given collection.
6. **What TC2 does not include:** no `/v1` route, no chat-copilot or mcp-shim change (TC3), no Qdrant re-tagging, no refresh cron (TC6).

### 10.3 Tests (jest `--maxWorkers=2`)

- **sources:** config validation (either a `playlistId`, or `channelHandle` + `titleContains`).
- **curate:**
  - selection fixtures for each Q5 rule and the `take` cut;
  - speaker parser fixtures per source;
  - CSV round-trip and escaping (titles with commas or quotes);
  - the Data API mocked;
  - the key never logged.
- **ingest:**
  - existing sources skipped (fixture with the pilot ids);
  - dry-run totals;
  - one job per conference;
  - stops on insufficient funds or a failed job;
  - `--conference` filter;
  - the key read from the file and never printed.
- **metadata:** the upsert is idempotent (run twice, same rows), missing videos are counted not created, and other collections are untouched.
- **The migration in both orders** (Docker validation script, as for 020).
- **Bar:** jest full run 0 failed; lint 0 errors, ≤ 1102 warnings; tsc 0; build 0, with the two `src/scripts` compiled into `dist/scripts/`.

### 10.4 Run order after review (lead, each step owner-gated where §6/§9.2 say)

1. **Deploy** the image and migration 021 (the owner's word).
2. **Curate** in-cluster → the CSV. The lead and owner review it (the three resolved playlists, selections, speakers) → commit it to
   `docs/talks/2026.csv`.
3. **Admin credit** to the Talks wallet ≥ the dry-run quote (owner).
4. **Ingest** batches with `--apply --conference …`, reading Webshare between batches.
5. **Metadata upsert** (`--apply`).
6. **Report:** talks ingested, minutes, the captions/Whisper mix, and the proxy GB used.

**Branch:** `feat/tc2-talk-metadata` off rag-widget `origin/main` @ `25090a4`.
**Paths:** `database/migrations/021_*`, `database/init.sql`, `src/scripts/talks-curate.ts`, `src/scripts/talks-metadata.ts`, `src/scripts/talks/*`,
`scripts/talks/ingest.ts`, `scripts/validate-migration-021.sh`, and tests.

### 10.5 Lead ack (2026-10-22 21:13Z), with one change

- **One Webshare reading before the whole run and one after; none per conference.** The owner lifted the cap. The lead halts only if
  usage nears the plan's remaining room.
- **Effect on the ingest script:** `--apply` with no `--conference` runs **every conference in sequence**: one job per conference, each
  polled to completion, with **no pause or prompt between batches**. `--conference` stays as an option for a rerun or a partial run.
  It still stops on insufficient funds or a failed job.
- §10.4 step 4 reads: ingest all batches with one `--apply`, with Webshare read before and after.

### 10.6 TC2 builder head `da97d46`: planner verification (read-only, 2026-10-22 21:5xZ)

- `25090a4` is an ancestor of `da97d46`, which is one commit with 16 files (+1904/−0). **All files are in §10's path list.** There is no `/v1`
  route, and no chat-copilot, mcp-shim or Qdrant change.
- **Builder notes:**
  1. **Accepted for TC2:** `validate-migration-021.sh` "order R" records 001–020 as applied (the production state) before running the
     runner.
     - **A pre-existing defect, outside TC2:** the builder reports that replaying *all* migrations over a fresh `init.sql` **fails from 020**.
       `init.sql` does not seed `schema_migrations` (`migrate.ts:36,62-66` creates the table empty), so **a brand-new environment** (init.sql,
       then the init container's `migrate`) would replay 001–020 and fail at 020.
     - Production is unaffected: 020 is recorded as applied.
     - #34's validation covered fresh `init.sql` and "previous release + 020", but not "fresh `init.sql` + full replay".
     - **Tracked as GitHub #45** (lead, 21:48Z: also covers 016 and 018, plus a validator case). The fix is either 020 made replay-safe over a fresh schema, or
       `init.sql` seeding `schema_migrations` for the migrations it already contains.
  2. **Accepted:** `@googlecloudevents` is the builder's guess for the Google Cloud Events handle, unverified. **Curate stops and lists
     candidates if it's wrong**; nothing is guessed into an id. The lead confirms at the curate run.
  3. **Accepted:** Code with Claude is two source entries (SF 19, London 37) under one `conference_slug`, matching §3.
- **Not verified by me:** the bar, and 021's both-orders run (the reviewer's).

### 10.7 TC2 reviewer clearance and artifacts (planner record, 2026-10-22 21:5xZ)

- **Cleared by review-reviewer at `d0a7e29`.**
  - **MF1 fix on `da97d46`:** 3 files (`scripts/talks/ingest.ts` and 2 tests). The quote and the `add_sources` payloads now build the watch
    URL from the **validated `youtube_id`, never the CSV `url`**, so the pilot-skip key and the paid input are the same video.
  - Artifacts are committed docs-only at `dd2b479`. Ancestry `da97d46` → `d0a7e29` → `dd2b479` holds, and nothing outside `docs/review/` changed.
- **Gates:**
  - Reviewer at `da97d46`: jest 2621 / 13 / 0, lint 0 / 1102, tsc and build 0.
  - **Migration 021 validated** (fresh, upgrade, runner, constraints, idempotency, cascade, down/up).
  - A real-Postgres metadata upsert: inserted one, and a rerun wrote zero.
  - The delta at `d0a7e29` was a focused proof (13/0, tsc 0) by the lead's grant. The builder reports the full run at 2624/13/0, not
    independently repeated.
- **Not verified:** real YouTube, the Data API handle and playlist resolution (incl. the unverified `@googlecloudevents`), the reviewed
  CSV, and the paid ingest. These are run-time gates for the lead and owner (§10.4/10.5). The fresh-init replay defect is #45.
- **Deploy (the lead's):** the image (with `dist/scripts/talks-*`) plus **migration 021**, on the owner's word. Then the §10.4 run order.

### §10.8 Lead's runs: TC2 and the combined release stack (2026-10-22 ~22:3xZ)

- **TC2 at `d0a7e29`:**
  - eslint 0 / 1102; tsc 0; jest 165 + 1 skipped suites, 2624 / 13 / 0; build 0
  - `validate-migration-021.sh`: ALL CHECKS PASSED (fresh, baseline+psql, baseline+compiled runner, pg_dump, shape, seeded, idempotency, cascade, rollback)
- **`release/stack-2026-10-22` @ `6f851c0`** = `25090a4` + #43 @ `49388b2` + TC2 @ `dd2b479`, both `--no-ff`, clean, no other changes:
  - eslint 0 / 1100; tsc 0; jest 171 + 1 skipped suites, **2678 passed / 13 skipped / 0 failed**; build 0
  - 021 validator ALL PASSED
- The deploy is this stack: api-service image plus migration 021, via the init container. Waiting on the owner's word.

### §10.9 Stack deployed; the curate run found a wrong premise (2026-10-22 22:12Z)

- **Deployed** `release/stack-2026-10-22` @ `6f851c0` (#43 + TC2):
  - live image `sha256:958cd158f3c5…`; rollback `api-service:pre-stack-1022` = `sha256:31226333889c…`
  - DB backup `/root/backups/pre-stack-1022.dump` (1.9 MB)
  - init container: "Migration 021 applied successfully"; `talk_metadata` exists with 0 rows; `schema_migrations` tops out at 021
  - billing/config 200; 0 error lines
- **Curate in-cluster** stopped at its first source: AI Engineer WF matched 4 playlists.
- **The lead's read-only Data API check** (in-pod key, never printed) shows the "truncated" ids in §3 **are real**. YouTube issues 13-character `PL…` ids:

  | Source | Playlist id | Title | Videos |
  |---|---|---|---|
  | AI Engineer WF | `PLDyBmFH9HlVc` | "AIE World's Fair 2026 Complete Playlist" | 392 |
  | Google Cloud Next | `PLFZU5nT4APFA` | "Google Cloud Next '26" (@googlecloudevents) | 159 |
  | OpenAI DevDay | `PLVE0XvC14ML8` | "DevDay 2026" | 8 |

  These match §3's ids and counts exactly. `sources.ts`'s `PLAYLIST_ID` check (PL + 32) is the wrong premise.
- **Fix (builder, small):**
  - accept the 13-character `PL…` form;
  - pin the three sources to these ids;
  - have curate report every source problem in one pass instead of stopping at the first;
  - `--help` must not run the script.
- The rest of the run order (CSV review, credit, ingest, metadata) waits on that fix, an image-only redeploy.

### 10.10 Planner on §10.9 (2026-10-22 22:1xZ)

- **The wrong premise was mine.** §10.1 called the three 13-character ids "truncated", and §10.2 had the builder enforce `PL` + 32. YouTube
  issues 13-character `PL…` ids, and the Data API confirms all three with §3's exact counts. **I concur with the lead's fix.**
- **One refinement for the builder's fix:** don't replace one fixed length with another. Accept a **format** check only, e.g.
  `^PL[A-Za-z0-9_-]{11,40}$`, and let **existence** be proven by the Data API. Curate already resolves every playlist and prints its
  title and count, and an unknown id is reported as a source problem in the same one-pass report.
- **The `channelHandle` + `titleContains` path stays** as an option, but none of the §3 sources needs it now that all ids are pinned.
- **Lesson recorded:** I treated an unverified format assumption as a fact, and turned it into a validation rule.
- **Fix verified at `d10a10e`** (read-only): one commit on `6f851c0` (`release/stack-2026-10-22`, live), 5 files:
  - `talks-curate.ts`, `talks/curate.ts` and `talks/sources.ts`, plus 2 tests;
  - `PLAYLIST_ID = /^PL[A-Za-z0-9_-]{11,40}$/` (format-only, §10.10);
  - the three sources pinned to `PLDyBmFH9HlVc`, `PLFZU5nT4APFA` and `PLVE0XvC14ML8`.
  - An unknown id is reported in the one-pass problem list (builder). The `--help` behaviour is per §10.9 (builder-reported).
  - With the reviewer. The redeploy is image-only (the lead's).
- **Cleared by review-reviewer at `d10a10e`.** The artifacts are docs-only at `31f569f`; ancestry holds and nothing outside `docs/review/`
  changed.
  - Every source with `take > 0` resolves before any item or video reads, and failures accumulate into one report (no CSV, exit 1).
  - `--help`/`-h` print usage before any validation, key use or fetch.
  - All five TC2 suites pass, **72 / 0**, by the reviewer's focused run.
  - **Next (the lead's):** an image-only redeploy, then rerun curate per §10.4.

### §10.11 Redeploy and curate run (2026-10-22 22:3xZ)

- **Redeployed** `31f569f` (the playlist-id fix): image-only, rolling. Rollback `api-service:pre-tc2-playlists` = `sha256:958cd158f3c5…`. billing/config 200.
- **Curate:**
  - Every source resolved: 1675 candidates, **491 selected**. Ids and titles match §3.
  - **Defect:** piped stdout is cut at 64 KiB, because `talks-curate.ts:85` calls `process.exit()` while stdout is a pipe. Workaround: write to a file inside the pod, then `cat` it out.
  - Fix later: `process.exitCode`.
  - The full CSV (383,013 bytes) is at `~/llmx-pilot/curate/2026.csv`.
- **Selection summary:**

  | Conference | Talks | Minutes |
  |---|---|---|
  | AI Engineer World's Fair | 120 | 2914 |
  | AI Engineer Europe | 60 | 3598 |
  | KubeCon EU | 70 | 2103 |
  | Cloud Next | 60 | 2436 |
  | Microsoft Build | 50 | 2178 |
  | PyCon US | 40 | 1587 |
  | Google I/O | 30 | 993 |
  | Code with Claude | 53 | 1477 |
  | DevDay | 8 | 167 |
  | **Total** | **491** | **17,456 (≈17,701 billed)** |

  §3 estimated ≈13,550 minutes.
- **Review findings (owner decisions):**
  1. **Livestream marathons slipped through the keynote filter:** AIE "Singapore Day 2" (568 min), two AIE Europe keynote streams (551 and 549 min), Build "Day 2 LIVE" (400 min) and Build LIVE104 (148 min). That's ≈2,216 min. The lead recommends excluding them.
  2. **Speakers are empty for 257 of 491 talks:** every Cloud Next, Build, I/O, Code with Claude and DevDay row (their sources use `speakerPattern: 'none'`), plus some KubeCon and PyCon rows. Conference and year filters work; speaker search would not, for those talks.
  3. **Two pilot talks are not selected** (`9ebYq4cbjIY` OpenFeature, `x-5sKEClzlM` Firebase), as `below_take`. They are already in the collection; the lead recommends selecting them so they get metadata.

### §10.12 Owner review, credit and the full ingest start (2026-10-22 23:1xZ)

- **Owner approved** the three §10.11 recommendations:
  - drop the 5 livestream marathons (marked `selected=false`, `reason=keynote`);
  - fill speakers later;
  - select the 2 pilot talks.
- Reviewed CSV `~/llmx-pilot/curate/2026.reviewed.csv`: **488 selected, 15,306 min**. To be committed to rag-widget `docs/talks/2026.csv` by the builder.
- **Dry run:** 468 to ingest in 9 jobs (20 already in, skipped), 14,916 billed min, **$149.16**, proxy ≈4.3 GB. Nothing charged.
- **Credit** (owner's "yes"): ledger row `adjustment`, +$160.00, idempotency key `owner-credit-talks-tc2-2026-10-22`, with `users.balance_usd_micros` incremented in the same transaction. `/v1/usage` shows `wallet_usd` 166.820136.
- **Webshare before: 2.2 GB** (owner). `--apply` started at about 23:15Z; log `~/llmx-pilot/curate/ingest-apply.log`.

### §10.13 Full ingest and metadata done (2026-10-23 01:51Z)

- `--apply` ran 23:15Z → 01:51Z (≈2h36m). 9 jobs, **468 completed, 0 failed, 0 rejected, $0.00 credited**; $149.16 charged. Talks wallet is now $17.66.

  | Conference | Captions / Whisper |
  |---|---|
  | AIE WF | 116 / 1 |
  | AIE Europe | 54 / 1 |
  | KubeCon | 65 / 3 |
  | Cloud Next | 58 / 1 |
  | Build | 45 / 1 |
  | PyCon | 38 / 0 |
  | **Google I/O** | **12 / 16** |
  | **Code with Claude** | **26 / 24** |
  | DevDay | 7 / 0 |

- **Collection 4282d397 now holds 488 talks:** captions 439 (13,845 min), whisper 49 (1,461 min). Overall 90% captions; Google I/O and Code with Claude are the Whisper-heavy sources.
- **Metadata** (`talks-metadata.js --apply`, CSV via stdin in-pod): insert 488, 0 missing, 0 ambiguous. Speakers are present for 234 / 488 rows (AIE WF 115/120, AIE Europe 57/57, KubeCon 39/71, PyCon 23/40; the rest 0), as expected from §10.11.
- **Waiting:** the owner's Webshare "after" reading (before was 2.2 GB); the builder commits the reviewed CSV to rag-widget `docs/talks/2026.csv`.

### §10.14 Measured proxy use for the full ingest (owner's Webshare reading, 2026-10-23)

- Webshare **2.2 GB → 6.05 GB = 3.85 GB** for 468 talks (14,680 min). That is ≈8.2 MB per talk and ≈0.26 MB per minute, against the §10.12 projection of ≈4.3 GB.
- Google I/O and Code with Claude (40 of the 47 Whisper fallbacks) carried the audio-download share.
- Remaining on the 10 GB plan: ≈3.95 GB. That covers the AI Career starter (≈3.6 GB at these rates) only narrowly; flag it at that run.
- Branches pushed (owner's word): `feat/issue43-media-upload-all`, `feat/tc2-talk-metadata`, `release/stack-2026-10-22`, `fix/tc2-playlist-ids`. rag-widget `main` moved to `31f569f` (= live). The shared tree is on main.

## §11 TC3 build plan: a reusable house-collection search, with `search_talks` first (planner, read-only at rag-widget `31f569f` = live = `origin/main`, 2026-10-23 19:3xZ)

This refines §2 TC3 so that the AI Career collection (`AI_CAREER_COLLECTION_PLAN.md`, #47) reuses it rather than duplicating it. Where it
differs from §2 TC3, this wins.

### 11.1 Facts at `31f569f`

- **The collection query path:** `POST /v1/collections/:id/query` (`v1Routes.ts:80`) → `v1CollectionController.queryCollection` (`:366-387`) →
  `v1QueryService.query({route:'collection', caller})` (`:205-265`) → `widgetService.executeQuery` → chat-copilot
  `POST /chats/{chatId}/messages` with `{input, contextId, variables:[messageType, systemPrompt]}` (`widgetService.ts:266-276`).
- **Public behaviour to reuse (TC1):**
  - `publicQueryUsdMicros` 20,000 (`pricingService.ts:61,169-175`);
  - the free allowance in `publicAllowance.ts` (20 per user, 3 per IP, 500 global);
  - `collection_query_events` (`v1QueryService.ts:319`);
  - the 400-character snippet cap (`:115-118,506`);
  - single-turn (`publicCollection.ts:13`).
- **The path regexes a new route must join:**
  - `publicAllowance.COLLECTION_QUERY_PATH` (`:151`), used by `v1SpendPreGate.ts:33-34` and `v1ForwardAuthController.ts:117-118`;
  - `x402Payment.ts:104` plus `eligibility()` (`:118-123`) and `priceQuery` (`:240-261`), and `x402PaidRequest.ts:180,274-288`;
  - the Bazaar `discoveryFor` (`:62-76`);
  - `/.well-known/x402` (`x402WellKnownController.ts:28-33`);
  - APISIX `v1-x402-pay.json`: `uris` (`:4-7`) and the `uri` regex (`:23`).
- **chat-copilot:**
  - `Ask.Variables` (`webapi/Models/Request/Ask.cs:8-25`);
  - `ChatPlugin.cs:291-295` → `KernelMemoryRetriever.QueryMemoriesAsync` (`:70`) → `SearchTranscriptCollectionAsync` (`:249-283`), which searches
    with a `null` document filter (`:268-273`; the extension `KernelMemoryClientExtensions.cs:82-137`);
  - **the tag is `content_id`** (`TranscriptImportController.cs:311`). Its value is `videos.id` (UUID) since T0, but **older imports may carry
    the 11-character YouTube id** (`v1QueryService.ts:385-387`).
- **Talks data:**
  - 488 talks in `4282d397-a7f1-4e9f-bd3a-cdb4fc81887f`, with `talk_metadata` for all 488 (§10.13);
  - speakers present for 234 / 488 (AIE WF, AIE Europe, KubeCon and PyCon only).
- **mcp-shim is at 0.2.4,** with 13 tools; the payable set is `transcribe`, `query_collection`.

### 11.2 Decisions

1. **The endpoint is `POST /v1/search/{slug}`** with `{question, filters?}`, and the first slug is `talks`.
   - A **server-side house-collection registry** (`src/services/search/houseCollections.ts`) maps `slug → {collectionId (from env,
     TALKS_COLLECTION_ID for talks), adapter}`.
   - An unknown slug gives 404.
   - **The AI Career collection later adds one registry entry, one adapter and one MCP tool.** There is no new route and no new billing code.
   - A slug, not a UUID: tools and public docs stay readable, and `search_talks` maps 1:1 to `/v1/search/talks`.
2. **Adapter contract** (`src/services/search/adapters/*.ts`), the only collection-specific code:
   - `filterFields`: the names, types and allowed values;
   - `validate(filters)`: a 400 that lists the valid values (e.g. an unknown conference lists the slugs);
   - `resolve(filters) → {videoIds: uuid[], youtubeIds: string[]} | null`: `null` means no filter given;
   - `facets(videoIds) → Map<videoId, object>`: per-citation metadata.

   **The talks adapter:**
   - filters `talk_metadata` on `conference_slug =`, `year =`, and `speaker ILIKE` against any `unnest(speakers)` element;
   - facets are `{conference, year, speakers, event_label}`.
3. **Search = a collection query with a restriction.** The search controller:
   1. resolves the slug;
   2. validates the filters;
   3. runs `adapter.resolve`;
   4. **if a filter was given and matched nothing:** 200 `{answer: null, citations: [], matched: 0}`, **no charge, no free unit used**;
   5. otherwise calls the **same** `v1QueryService.query` path as the collection query, with a new optional
      `restrictContentIds: string[]`;
   6. each citation gains `facets` from the adapter.
   - **Everything else is inherited unchanged:** public pricing ($0.02), the free allowance, events, the snippet cap, single-turn
     (no `session_id`), the scope `query`, and idempotency.
   - **The restriction list is both ids for each video** (`videos.id` and `youtube_id`), because of the old-import tag fact.
   - **The response** is the collection query's shape plus `matched` (the number of videos after filtering; `null` when there is no filter)
     and `citations[].facets`.
4. **The house collection must be `visibility = 'public'`.** The lead confirms `4282d397` is public before the live check. If it is
   private, the search answers like a private collection: 403 for a non-owner.
5. **The rag-widget → chat-copilot hand-off:** one more `variables` entry, `contentIds` (a JSON array string), **sent only when
   restricted**. If it is absent, chat-copilot behaves as today.
6. **chat-copilot** (the §6 Q3 owner-approved change; additive):
   - `ChatPlugin` reads `contentIds` and passes it to `QueryMemoriesAsync`.
   - `SearchTranscriptCollectionAsync` then searches with `filters = ids.Select(id => MemoryFilters.ByTag("content_id", id))` (Kernel
     Memory ORs the list) **instead of** the null filter, keeping the same `minRelevance` and limit.
   - Only the transcript search is restricted; chat memories are unchanged.
   - The agent route (`AgentMemoryPlugin.cs:210-230`) is **not** changed: the API doesn't use it.
   - An empty list never reaches chat-copilot (rule 3.4).
   - Cap the list at 2,000 ids, and refuse with a clear error above that.
7. **Payment and edges:**
   - `x402Payment` gets a `search` eligibility kind (slug → collection → the public fee).
   - `priceQuery` handles it, and so does `x402PaidRequest`'s pre-validation, where an invalid filter is a 400 **before** any 402.
   - `publicAllowance`'s path matcher and the two callers (`v1SpendPreGate`, `v1ForwardAuthController`) recognise `/v1/search/:slug`.
   - The Bazaar input example; `/.well-known/x402` lists `/v1/search/talks`.
   - **APISIX `v1-x402-pay.json`:** `uris` adds `"/v1/search/*"`, and the `uri` regex becomes
     `^/v1/(transcribe|collections/[^/]+/query|search/[^/]+)/?$`. `v1-api.json` is unchanged (`/v1/*`).
   - The x402 header test gets a `/v1/search/talks` row (< 3 KiB).
8. **mcp-shim 0.3.0:**
   - **The `search_talks` tool:**
     - `POST /search/talks`, `payable: true`, scope `query`;
     - input `question` (1–4000), with optional `conference` (enum of the 9 slugs in the description; the server validates), `year`
       (integer) and `speaker` (string), mapped to `filters`;
     - **the description:** the 9 conferences, that answers cite the video URL + `start_seconds`, $0.02 or free daily allowance, and
       **that speaker search covers about half the talks**.
   - The version moves in all six places (§11.1 list).
   - **Tests:** 14 tools, the payable set adds `search_talks`, the protocol name list, the T4 lists, auth wording, the README table and the
     `server.json` description.
   - **No registry publish** (TC4, owner).
9. **Riders, small and in scope:**
   - **(a)** the curate stdout fix: `talks-curate.ts:85`, `process.exit(code)` → `process.exitCode = code`, plus a test that a large output
     isn't truncated. The AI Career collection needs it.
   - **(b)** commit the reviewed CSV to rag-widget `docs/talks/2026.csv` from the lead's `~/llmx-pilot/curate/2026.reviewed.csv` (public
     titles and URLs only; §10.13's open item). The lead copies it into the tree for the builder; **the builder never reads `~/llmx-pilot`
     beyond that file.**

### 11.3 Tests

**rag-widget:**
- the registry: unknown slug 404;
- the talks adapter: each filter, combinations, `ILIKE` on speakers, unknown conference 400 with the list, empty match;
- an empty match gives 200 `answer:null` with no charge and no free unit;
- a restricted query passes both ids for each video to chat-copilot;
- the unfiltered query sends no `contentIds`;
- `facets` on the citations;
- the public fee and free allowance, keyed and keyless;
- events;
- the snippet cap;
- `session_id` refused;
- x402: 402 for `/v1/search/talks`, a filter 400 before the 402, a paid answer, the header < 3 KiB, `/.well-known` lists it;
- the APISIX route test (`tests/unit/kubernetes/x402Edge.test.ts`) for the new uri and regex;
- the curate rider: no truncation.

**chat-copilot** (`integration-tests`):
- `contentIds` absent behaves as today;
- present: the filter list is built, with ORed tags on `content_id`;
- malformed JSON is ignored, with a warning, as absent;
- the cap.

**mcp-shim:** the tool's schema → body mapping, payable, x402 pass-through, the version, and the counts.

**Bars:**
- rag-widget: the standard bar (jest full run 0 failed, lint 0 errors, ≤ 1102 warnings, tsc 0, build 0);
- mcp-shim: build, lint and test;
- chat-copilot: `dotnet build` with no new warnings over its recorded bar (memory: chat-copilot warning bar; diff against a base
  build), and the integration tests green.

### 11.4 Branches, deploy and live checks

- **Branches:**
  - rag-widget (with mcp-shim): `feat/tc3-search` off `origin/main` @ `31f569f`;
  - chat-copilot: `feat/tc3-content-filter` off chat-copilot `origin/main` @ `a414185`. **The lead confirms that's the live chat-copilot
    head; if not, use the live one.**
- **Deploy (the lead's, on the owner's word):**
  1. chat-copilot-webapi first: it's additive, absent is today's behaviour;
  2. then api-service and mcp-shim;
  3. then re-run the APISIX configure Job.
  - No migration.
- **Live checks:**
  - keyed and keyless `search_talks` with and without filters;
  - a conference filter returns only that conference's talks;
  - an unknown conference gives 400;
  - an empty match is free;
  - a cited URL opens at `start_seconds`;
  - the free unit, then paid;
  - `get_transcript` on a curated talk by a non-owner still gives 404.
- **The AI Career reuse is proven by construction:** a second registry entry and adapter only, sketched in `AI_CAREER_COLLECTION_PLAN.md`.

### 11.5 Lead answers (2026-10-23 19:26Z)

1. **The chat-copilot base is confirmed:** live is #15's `2ecad64` (deployed 10-19), and `origin/main` `a414185` = `2ecad64` + docs only. Branch
   off `a414185`.
2. **Collection `4282d397` is `private` today.** Flipping it to `public` is a publication step: **the lead does it at the TC3 deploy, on the
   owner's word**, not before.
   - For the build: **tests must not assume the house collection is public.** Fixtures cover both:
     - private: the owner's key gets the answer, a non-owner gets 403;
     - public: the full public behaviour.
   - §11.2 rule 4 stands as written.
3. **The CSV rider:** **the builder copies** `~/llmx-pilot/curate/2026.reviewed.csv` (488 selected) into rag-widget `docs/talks/2026.csv`
   itself. The lead doesn't edit the rag-widget tree. That one file is the only thing under `~/llmx-pilot` the builder reads (the key
   files there stay untouched).

### 11.6 TC3 builder heads: planner verification (read-only, 2026-10-23 19:5xZ)

- **rag-widget `970c64d`:** `31f569f` is an ancestor; 46 files (+3532/−75). mcp-shim `SERVER_VERSION = '0.3.0'`, and no `0.2.4` remains outside
  the lock file.
- **chat-copilot `eb67258`:** `a414185` is an ancestor; 5 files (+344/−8): `ChatController.cs`, `ChatPlugin.cs`, the new `ContentIdFilter.cs`,
  `KernelMemoryRetriever.cs`, and the tests `integration-tests/ContentIdFilterTests.cs`.
  - When `contentIds` is present, the transcript search is
    `SearchAsync(query, collectionName, filter: null, filters: BuildFilters(ids), minRelevance: <same threshold>, limit: -1)`.
  - When it is absent, the code is **the unchanged `SearchMemoryAsync` path**.
- **Departures from §11 wording, all accepted:**
  1. **Each `content_id` filter also carries today's chat-id tag condition** (`ByTag(TagChatId, null)`, exactly as the unrestricted
     `SearchMemoryAsync` builds it). Kernel Memory ORs a separate `filter` with the `filters` list, so the condition goes inside each
     OR branch. That keeps the restricted search's semantics equal to today's, plus the content restriction.
  2. **A private non-owner gets 403** (§11.5). The keyless x402 path, unsigned, quotes the private fee (402), and the signed half refuses
     with 403 **before settle**, so no money moves. **This is the collection query's existing behaviour at `31f569f`**
     (`priceQuery` prices by visibility; `x402Payment.ts:268`), inherited as §11.2 says. It only applies until the lead flips the
     collection public at deploy.
  3. **The shim's `conference` is a string whose description lists the slugs,** not a zod enum, with a drift test against the server list.
     The server validates either way (§11.2.8).
  4. **`TALKS_COLLECTION_ID` is added to `gcp-config` and the api-service env** (the §11.2.1 config, as a k8s manifest change). It is
     **applied by the lead at deploy**.
- **Not verified by me:** the bars (rag-widget, mcp-shim, chat-copilot `dotnet` warnings), which are the reviewer's.

### 11.7 TC3 reviewer clearance and artifacts (planner record, 2026-10-23 19:5xZ)

- **Cleared by review-reviewer at rag-widget `970c64d` and chat-copilot `eb67258`.** The artifacts are docs-only at rag-widget `f18f953`
  (`docs/review/tc3/`, 2 files). `970c64d` is an ancestor, and nothing outside `docs/review/` changed.
- **Gates, run by the reviewer:**
  - **rag-widget:** lint 0 errors / 1100 warnings; jest 2768 / 13 / 0 (177 suites, 1 skipped); tsc 0; build 0.
  - **mcp-shim:** build and lint 0; 85 / 0.
  - **chat-copilot:** `dotnet build` 0 errors / **564 warnings** (the recorded bar). The builder's git-archive baseline at `a414185` has the
    same 564 by file and code; the reviewer did not repeat that comparison. Integration tests 100 / 1 skipped / 0 failed.
- **Confirmed:**
  - filters are validated before the x402 challenge;
  - an empty match returns before the nonce claim or settlement;
  - answered searches use the same query service;
  - each OR branch keeps the existing `chatid = null` condition;
  - the legacy `youtube_id` is forwarded alongside the UUID;
  - the CSV has 1,675 rows with 488 selected and a clean credential scan;
  - no migration and no registry publish.
- **Not verified:** **real Qdrant filter semantics.** The lead's live conference-filter check is required. Also the live deploy, the
  collection's public flip, the OpenAPI mirror, and the registry 0.3.0 publish (TC4, owner).
- **Deploy (the lead's, on the owner's word), in this order:**
  1. chat-copilot-webapi;
  2. api-service with `TALKS_COLLECTION_ID`;
  3. mcp-shim 0.3.0;
  4. re-run the APISIX configure Job;
  5. flip `4282d397` to public;
  6. the §11.4 live checks.

### §11.8 Lead's independent run for TC3 (2026-10-23 ~20:1xZ)

- rag-widget `970c64d`: eslint 0 / 1100; tsc 0; jest 177 + 1 skipped suites, **2768 passed / 13 skipped / 0 failed**; build 0.
- mcp-shim: jest 85 / 85; `SERVER_VERSION` '0.3.0'.
- chat-copilot `eb67258`: dotnet build 0 errors / 564 warnings (= bar); integration tests 100 passed / 1 skipped / 0 failed.
- The reviewer's legacy-id concern is resolved: the adapter returns both ids.
- Not verified before deploy: real Qdrant filter semantics. The live conference-filter check is the proof.
- Deploy per §11.7. Rag-widget from `f18f953` (= `970c64d` plus docs); chat-copilot from `eb67258`.
- Waiting on the owner's word for the deploy and the public flip of 4282d397.

### §11.9 TC3 deployed; live check FAILED: conference filter not applied (2026-10-23 ~20:4xZ)

**Deployed** (owner's word "deploy TC3"):
- chat-copilot `eb67258` → api-service `f18f953` → mcp-shim 0.3.0.
- `TALKS_COLLECTION_ID` was added by targeted `kubectl patch` of `gcp-config` plus `set env`. **Not** `apply -k`: the overlay also carries a `youtube-video-transcriptor` `YTDLP_PROXY_CHAIN` env from the parked #3 work, which was not applied.
- The APISIX `apisix-config` ConfigMap was applied alone, and the configure Job re-run: 6 routes applied.
- Rollbacks `:pre-tc3` for all three images; config snapshots in the lead's scratchpad.
- **4282d397 stays PRIVATE.** The public flip is withheld.

**Live check:** the Talks key, `POST /v1/search/talks` `{"question":"How should you evaluate AI coding agents?","conference":"ai-engineer-worlds-fair"}`, returned 200 in 9.3 s; $0.02 charged to the Talks wallet. Two failures:
1. **The filter is not applied.** Of 5 citations, 2 are AIE WF; the others are `google-io` ("Build core skills to thrive as an AI-era developer"), `code-with-claude` ("Where code meets court…") and `ai-engineer-europe` ("The Production AI Playbook…"). The response's `matched` is `null`.
2. **The citations lack the TC3 fields.** Each has only `type`, `source_id`, `title` and `snippet`: no conference, year, speakers, url or start_seconds.

The chat-copilot log shows a normal `SearchMemoriesAsync` for contextId 4282d397, with no sign of a contentIds restriction.

Sent back to planner and builder as a rework with this evidence. Existing paths are unaffected; the new route stays deployed, private.

### 11.10 Diagnosis of the §11.9 live failure, and rulings (planner, 2026-10-23 21:3xZ; read-only at `970c64d`, plus the lead's evidence `~/llmx-pilot/s1.json`)

**Failure 1, "the filter is not applied": the request shape, then an open question.**
- The live call sent `{"question":…, "conference":"ai-engineer-worlds-fair"}`, with `conference` at the **top level**. The endpoint's body is
  `{question, filters?}` (`searchService.ts:45-60`): `validateSearchBody` returns `filters: b.filters`, which is undefined here.
- **The top-level `conference` was silently ignored**, so the adapter got no filter, `resolve` returned `null`, and the search ran
  unrestricted. That is exactly `matched: null` (`:154`) and the mixed conferences. The MCP tool builds `filters` (§11.2.8); the curl
  didn't.
- **So the real Qdrant filter has not been exercised live yet.** chat-copilot's log shows no restriction because rag-widget sent none
  (`contentIds` is sent only when restricted, §11.2.5).
- **The defect on our side, ruled (R-a):** unknown top-level fields are **refused with 400**, naming the allowed keys (`question`,
  `filters`) and, for a known filter name sent at the top level, saying "put it in `filters`". A silent ignore must never turn a
  filtered, paid request into an unfiltered one. The same applies to unknown keys inside `filters`; the adapter already validates
  those.

**Failure 2a, "no facets": undetermined; it needs two read-only facts.**
- `runSearch` always asks the adapter for facets (`:141-152`) and, **on error, logs a warning and returns the answer without facets**
  (`:145-146`). The talks adapter's facet SQL (`adapters/talks.ts:116-137`) joins `talk_metadata` to `videos` on
  `tm.collection_id = :collectionId AND v.channel_id = :collectionId` and matches `v.id::text IN (:ids) OR v.youtube_id IN (:ids)`.
- For the cited ids (e.g. `0a7b29c2-2f2a-444e-9465-900681d802ab`), either the query threw (the log says so) or no row matched.
- **The lead's read-only checks:**
  1. api-service logs around 20:4xZ for `v1 search 'talks': facets unavailable`;
  2. `SELECT tm.video_id, tm.collection_id, v.channel_id FROM talk_metadata tm JOIN videos v ON v.id = tm.video_id WHERE tm.video_id IN
     ('0a7b29c2-2f2a-444e-9465-900681d802ab','02ef32b2-eaa2-47c3-b397-2c62cdebcd84','f55bb33c-f1b9-4c13-9fbf-cf93df819025');`
- **Ruling (R-b):** a facet failure is still non-fatal to a paid answer. But it gets a **test against real Postgres** (the TC2 metadata
  test harness): seed `talk_metadata` and `videos` as the ingest does, and assert that facets resolve for cited ids. Whichever check above
  shows the cause, the builder fixes it and the test covers it.

**Failure 2b, "no url or start_seconds": inherited from the collection query, and also wrong for TC3.**
- `mapCitations` takes `url` only from chat-copilot's `contentUrl` or a parsed `URL:` import header (`v1QueryService.ts:~440-450`).
- These passages begin `Spoken Words:`, with **no import header**, and evidently no `contentUrl`, so every citation has no url and no
  start.
- **This is not TC3-specific:** `query_collection` on this collection most likely returns the same. The lead can confirm with one
  owner-key `/v1/collections/4282d397…/query`, read-only apart from the $0.02.
- §1d's "citations already carry what `search_talks` needs" was verified for header-carrying imports, **not for this collection's
  captions-path chunks.** That premise was wrong for this collection.
- **Ruling (R-c), applies to every video citation, not just search:**
  - a video citation whose video row is resolved **always** gets `url = https://www.youtube.com/watch?v=<youtube_id>` when no http(s)
    url came back;
  - **`start_seconds`/`end_seconds`** come, in order, from the import header, then the chunk's `start_time`/`end_time` tags if chat-copilot
    returns them (CitationSource, `TranscriptImportController.cs:309-320`), then the existing transcript-cache R6 lookup;
  - `&t=` only when a start is known.
- **The test the lead asked for:** a fixture built from **one real Qdrant point** of collection `4282d397` (its payload tags and text exactly
  as stored) and **the real chat-copilot citation JSON** for it. The lead captures both read-only:
  - a Qdrant scroll with limit 1 on that collection;
  - the citation array from one chat-copilot response;
  - saved to `~/llmx-pilot/tc3-fixture/` with no secrets.

  The builder then asserts that the mapping yields url, start and facets from that real shape. **No guessing at tag names.**

**The live re-check, before any code (the lead, read-only plus $0.02):** repeat the call with the documented shape,
`{"question":"How should you evaluate AI coding agents?","filters":{"conference":"ai-engineer-worlds-fair"}}`.
- **Expected:** `matched` = the AI Engineer World's Fair talk count (120), and every citation in that conference.
- **If citations still come from other conferences, the chat-copilot `content_id` filter does not work on the real payload.** Then R-d
  applies: the builder fixes it against the real-point fixture (tag name or value format, e.g. how `content_id` is stored), with a test
  of `ContentIdFilter` against that payload.

**Rework scope for the builder (one rework, after the lead's facts):**
- R-a (strict body);
- R-b (the facet cause plus a real-Postgres test);
- R-c (the url/start fallback, plus a fixture from the real point and citation);
- R-d **only if** the corrected live call is still unfiltered.

The collection stays private until the corrected live call passes.

### §11.11 Lead's facts for the TC3 rework (2026-10-23 ~21:3xZ)

- **Correction to §11.9.** My first call sent `conference` at the top level, so it was ignored. Citations **do** carry the enrichment, nested: `facets` {conference, conference_slug, year, speakers, event_label} and `locator` {url with `&t=`, start_seconds, end_seconds}. Example: `https://www.youtube.com/watch?v=03l29gJXpCE&t=1256`. So failure 2 and the planner's (2)/(3) are moot: facets resolve, and url and start are present. The live response is `~/llmx-pilot/tc3-fixture/search-response-filtered.json`.
- **The corrected call** `{"question":"How should you evaluate AI coding agents?","filters":{"conference":"ai-engineer-worlds-fair"}}` → `matched: 120` (the adapter resolves correctly). But the 5 citations are again google-io, code-with-claude, AIE WF ×2 and ai-engineer-europe: the same set as unfiltered. **The Qdrant restriction is not effective: R-d applies.** No `facets unavailable` warning appears in the api logs.
- **Qdrant point shape** (`cc-77b9dde1-…-4282d397-…-default`, scroll limit 1, `~/llmx-pilot/tc3-fixture/qdrant-point.json`):
  - tags include `content_id:4d9e8bc3-…`, `channel_id:4282d397-…`, `content_url`, `start_time`/`end_time`, `content_type:youtube`, `user_id`;
  - **the `content_id` value equals `videos.id`** (checked in the DB).

  So the tag name and value shape match what TC3 sends.
- **chat-copilot logs** for these calls show `AgentMemoryPlugin.SearchMemoriesAsync … contextId: 4282d397` and nothing about a contentIds restriction.
  - Hypothesis for the planner: the restriction was added to a retrieval path the search request does not take (e.g. the KernelMemoryRetriever transcript search), or contentIds is not forwarded from api-service to chat-copilot on this route.
  - Not captured: a raw chat-copilot citation array (needs a direct internal call).

### 11.12 Root cause and rework ruling for TC3 (planner, 2026-10-23 21:3xZ; from the lead's facts in §11.11)

**Facts (the lead's, §11.11):**
- the citations **are** enriched, under `facets` and `locator` (url with `&t=`, start). §11.10's 2a/2b came from misreading the evidence,
  so **R-b and R-c are withdrawn**;
- with the correct `filters` shape, `matched = 120`, but the citations still span other conferences;
- the Qdrant tags carry `content_id = videos.id`, so the shape matches;
- the chat-copilot log shows **only `AgentMemoryPlugin.SearchMemoriesAsync`**.

**Root cause: production runs chat-copilot's agent path, and TC3 restricted only the legacy path.**
- `ChatController.ChatAsync` branches on `UseAgentOrchestration` (`ChatController.cs:171-208` at `eb67258`). When it's on (live), every
  message goes through `ChatCopilotAgent`, whose retrieval is `AgentMemoryPlugin`:
  - the **automatic search before answering** (`ChatCopilotAgent.cs:105,137` → `SearchMemoriesAsync`);
  - the **model-invoked tool** `Memory.SearchMemories`.
  - Its transcript search builds its own empty `new MemoryFilter()` + `SearchAsync` (`AgentMemoryPlugin.cs:208-230`).
- TC3 added the restriction only to `ChatPlugin` → `KernelMemoryRetriever`, the **legacy path, which production doesn't use.**
  `ChatController` validated `contentIds` (`:121-126`), but nothing carried it into the agent.
- **This is my error:** §11.2.6 said "the agent route is not changed: the API doesn't use it". I didn't check the
  `UseAgentOrchestration` branch inside `ChatController`.
- Tests passed because `appsettings.json` has `UseAgentOrchestration: false` (`:29`), so no test exercised the live path.

**Rulings:**
- **R-d, restrict the agent path, server-side and per request:**
  1. `ChatController` parses `contentIds` once (the existing `ContentIdFilter`) and hands the list to the agent for **this request
     only** (e.g. an optional argument to `ChatAsync`, or set on the per-request agent or plugin instance the factory creates). The
     builder picks the mechanism; it must be request-scoped, with **no shared or static state**.
  2. `AgentMemoryPlugin.SearchTranscriptCollectionAsync` uses that restriction: one `MemoryFilter().ByTag("content_id", id)` per id, ORed through
     `filters`, mirroring the agent path's existing empty filter. The same threshold and limit apply. When it's absent, the behaviour is
     unchanged.
  3. **The model-facing `SearchMemories` signature does not gain a content-ids parameter.** The model must never be able to widen or drop
     the restriction. The plugin enforces it whatever arguments the model passes.
  4. Both the automatic search and every model-invoked search are restricted (they share the plugin instance). The chat-memory searches
     (`SearchMemoryTypeAsync`) are not.
  5. **Keep** the legacy `ChatPlugin`/`KernelMemoryRetriever` restriction, so the flag-off path stays correct too.
- **R-a stays:** rag-widget refuses unknown top-level body fields with 400, pointing to `filters`. The lead's first call showed how
  easily a filter is dropped silently.
- **Tests (chat-copilot `integration-tests`):**
  - **with `UseAgentOrchestration = true`:**
    - a request with `contentIds` → the automatic search's `SearchAsync` receives the ORed `content_id` filters (a mocked
      `IKernelMemory` capturing the call);
    - a model-invoked `SearchMemories` with arbitrary arguments → still restricted;
    - no `contentIds` → today's empty filter;
    - two concurrent requests, one restricted and one not → no leak between them;
  - **with it false:** the existing legacy tests stay;
  - **a fixture from the lead's real point (`~/llmx-pilot/tc3-fixture/`, copied into the test project without secrets):** the filter's
    tag name and value match the stored point's `content_id` exactly.
- **Bars:** chat-copilot `dotnet build` with no new warnings over 564 (a base diff), integration tests green. rag-widget: the standard
  bar (for R-a).
- **The live re-check (lead):** the corrected call → `matched = 120` and **all** citations `conference_slug = ai-engineer-worlds-fair`.
  Repeat with `year` and a known speaker. The public flip waits for this.

**Branches:** continue `feat/tc3-content-filter` (chat-copilot, on `eb67258`) and `feat/tc3-search` (rag-widget, on `970c64d`/`f18f953`).

### 11.13 TC3 rework heads: planner verification (read-only, 2026-10-23 21:3xZ)

- **chat-copilot `8e557f8`:** `eb67258` is an ancestor; one commit, 7 files (+438/−4):
  - `AgentMemoryPlugin.cs`, `ChatCopilotAgent.cs`, `AgentChatController.cs`, `ChatController.cs`, `ContentIdFilter.cs`;
  - tests: `AgentContentIdRestrictionTests.cs`, plus the fixture `Fixtures/tc3-qdrant-point.json` (a raw Qdrant scroll response:
    `result`/`status`/`time`; no credential patterns found).
  - The restriction is held in the plugin instance's `_restrictedContentIds`.
  - The transcript search sends `filter = restriction is null ? new MemoryFilter() : null` and `filters = restriction is null ? null :
    BuildAgentFilters(restriction)`.
  - **The model-facing `SearchMemoriesAsync(query, chatId, userId, contextId)` signature is unchanged**, as R-d.3 requires.
- **A departure from R-d.2's wording, accepted (it is the correct reading):**
  - a restricted search sends **no** `filter`, rather than the agent path's existing empty `MemoryFilter`;
  - Kernel Memory ORs a lone `filter` into `filters`, and an empty filter matches everything, so keeping it would cancel the
    restriction;
  - unrestricted searches keep today's empty filter.
- **rag-widget `34adc8f`:** `f18f953` is an ancestor; one commit, 4 files (+41/−4): R-a, unknown top-level body fields refused.
- **Not verified by me:**
  - that the plugin instance is per request (the builder's design; the reviewer confirms, including the concurrency no-leak test);
  - the bars;
  - **the live re-check, which is the proof.**

### §11.14 TC3 rework cleared; lead's checks (2026-10-23 21:4xZ)

- **Reviewer** (queue `qitem-20261023213614-74cdbe26`; no review files were written this round, so its evidence is this row):
  - rag-widget `34adc8f`: lint 0 / 1100; jest 2771 / 13 / 0; tsc and build 0.
  - chat-copilot `8e557f8`: 0 errors / 564 warnings; integration 108 / 1 / 0; the real-point agent test passes.
  - The controller-plus-real-point combination was not unit-tested. The lead ruled the live re-check covers it.
- **Lead:**
  - chat-copilot `8e557f8`: build 0 / 564; tests 108 / 1 / 0; `TheAgentPathAgainstTheRealStoredPointCitesOnlyTheRestrictedTalk` passes alone.
  - rag-widget `34adc8f`: search suites 63 / 63; tsc 0.
- **Deploy heads:** chat-copilot `8e557f8` and api-service from rag-widget `34adc8f`; mcp-shim unchanged (0.3.0 live). Waiting on the owner's word.

### §11.15 TC3 rework deployed; live re-check PASSED (2026-10-24 ~18:3xZ)

- **Deployed** (owner's word "redeploy TC3"):
  - chat-copilot `8e557f8`, rollback `chat-copilot-webapi:pre-tc3r` = `sha256:c8a53b0d2856…`;
  - api-service from rag-widget `e1a479f`, rollback `api-service:pre-tc3r` = `sha256:a61b38d762e5…`;
  - `TALKS_COLLECTION_ID` present; mcp-shim 0.3.0 unchanged.
- **Live checks** (Talks key, collection still private; $0.02 each):
  - `filters.conference=ai-engineer-worlds-fair` → matched 120, **5 of 5 citations AIE WF**, each with `locator.url` carrying `&t=` (e.g. `watch?v=03l29gJXpCE&t=1256`).
  - `filters.speaker="Angie Jones"` → matched 1; the citation is her talk.
  - `filters.conference=kubecon-eu, year=2026` → matched 71; the citation is the KubeCon KEDA talk.
  - A filter with no match → 200 `answer:null`, `citations:[]`, `fee_usd "0.00"` (free).
  - A top-level `conference` → 400, telling the caller to send it inside `filters` (R-a).
  - An unknown conference → 400 listing the 9 valid slugs.
  - An unfiltered question → PyCon free-threading talks (the unrestricted path works).
- **Logs:**
  - chat-copilot only shows the usual BYOK "No API key found for provider openai" lookups for other users (pre-existing; falls back to the platform key);
  - api-service shows one transient startup Redis "rate limiter failing OPEN" warning.
- **Public flip of 4282d397:** waiting on the owner's word.

### §11.16 Collection 4282d397 flipped PUBLIC; public paths verified (2026-10-25 19:19Z)

- Owner's word "make it public". `UPDATE channels SET visibility='public' … WHERE visibility='private'` → 1 row (was private).
- **Keyless, no payment** (the lead's IP): calls 1–3 answered free (`fee_usd "0.00"`, `free: true`, matched 71 for kubecon-eu, citations all kubecon-eu); call 4 → **HTTP 402** with an x402Version 2 document on `eip155:8453` (Base). The 3-per-IP daily allowance and the paywall both work.
- **Non-owner keyed** (gannsystems key through the MCP `search_talks` tool, conference=ai-engineer-worlds-fair): free within the 20-per-account allowance, matched 120, all 5 citations AIE WF with `locator.url` (`&t=`) and facets.
- **Non-owner transcript**: `get_transcript` on 03l29gJXpCE in 4282d397 → 404 "Channel … does not exist" (existence hidden; reads stay owner-only).
- `/.well-known/x402` lists `POST /v1/search/talks` on Base mainnet alongside transcribe and collection query.
- TC3 is done. Open: TC4 listings (owner-gated), the openapi path, and the pushes.

## §12 TC4 listings (2026-10-29)

### §12.1 Registry 0.3.0 published (2026-10-29 20:05Z)

- Owner's word in chat: publish 0.3.0 with the Talks-first description (`TALKS_LISTINGS.md` §1 main proposal).
- rag-widget `chore/registry-listing-0.3.0` (PR #87, off `main` at `ab8080c`): `server.json` `description` → `Cited Q&A over 2026
  conference talks and YouTube videos. $0.02/query, free daily tier, key or x402.` (99 chars). `mcp-publisher validate` passes.
- `mcp-publisher login dns --domain llmexpert.io` with the existing apex key, then `publish`: `io.llmexpert/transcription 0.3.0`.
- Read-only check: `curl "https://registry.modelcontextprotocol.io/v0/servers?search=io.llmexpert"` → 0.3.0 `active`, `isLatest`,
  published 2026-10-29T20:05:09Z; 0.2.0, 0.2.1 and 0.2.3 still `active` (immutable).
- Facts at the same check: the collection has **488** talks (the doc's "490" alternatives were not used); the live price is the
  `PRICE_PUBLIC_QUERY_USD` default, $0.02.

### §12.2 State of the other listings (2026-10-29)

- **Glama: already listed** at `https://glama.ai/mcp/connectors/io.llmexpert/transcription`, ingested from the registry (0.2.3 text
  at the check; 0.3.0 should replace it on Glama's next ingest). **Unclaimed.** `TALKS_LISTINGS.md` §3 step 1 (add a connector) is
  not needed; what remains is the claim: the owner takes the token from the claim page and adds TXT `_glama-claim` at Namecheap.
- **Smithery: closed.** Owner's submit failed at Connect with 403 "Updating servers has been removed" (namespace forced to `gannhometech`).
  Smithery shuts down its connection services 2026-10-31 and stays only as a directory (`smithery.ai/future`); no listing made.
- **Glama claim:** the first TXT was created as `_glama-claim.llmexpert.io.llmexpert.io` (Namecheap appends the domain); Host must be
  `_glama-claim`. Fixed; the TXT resolves on 8.8.8.8, 1.1.1.1, 9.9.9.9 and the Namecheap authoritative servers.
- **Glama: claimed (2026-10-29).** Owner verified ownership. The connector page now carries the 0.3.0 description and no
  claim prompt.
- **TC4 done**: registry 0.3.0 and Glama (claimed) live; Smithery closed; PulseMCP paused (picks up from the registry).
- **PulseMCP:** not re-checked; paused as of 10-25.

## §13 TC6 plan: keep the talks current (planner, 2026-10-30; read-only at rag-widget `main` `f1613b1`)

**Owner's word (2026-10-29):** "these talks will go out of popularity quickly so we need a way to discover new talks continuously
and upload them." Owner decisions, the same day:

| Question | Decision |
|---|---|
| Automation | **Manual first, auto later.** Weekly runs by hand; a CronJob only after a clean month (the original TC6 rule). |
| Old talks | **Keep them, rank fresh first.** Nothing is retired; search favours recent and trending talks. |
| Weekly cap | **About 40 talks a week** (≈ $13 list price and ≈ 0.33 GB of proxy data at the §10.13/§10.14 rates). |
| Discovery | **A watch list plus new playlists.** The watched channels' new event playlists are picked up automatically; new *channels* are only suggested. |

### 13.1 Facts at `f1613b1`

- **The list of conferences is hard-coded in three places.** The search filter (`TALK_CONFERENCES`, built from `sources.ts`'s `take > 0`
  entries in `src/services/search/adapters/talks.ts:18`), the MCP tool (`TALK_CONFERENCE_SLUGS` in `mcp-shim/src/tools.ts:78`, and the
  description's "about 490 curated 2026 conference talks"), and `openapi/openapi-v1.yaml` (~:682). A newly discovered conference would
  be **rejected by the filter (400)** until a release, and the tool text dates every week.
- **`talk_metadata` has no date or popularity:** `conference, conference_slug, year, speakers, event_label` only. The curate CSV has
  `published_at` and `views`, but they are never stored.
- **Selection is by total views** (`curate.ts:125`). That favours old talks: a talk two weeks old can't compete with one five months old.
- **Ingest runs from the lead's laptop** (`scripts/talks/ingest.ts`, key in `~/llmx-pilot/.talks-key`). A CronJob later needs it in-cluster.
- **Search can restrict up to `MAX_RESTRICTED_IDS` = 2000 videos**, and ranks purely by vector relevance in chat-copilot.
- **Budget:** the Talks wallet held $17.66 after the full ingest (§10.13), about one week at the cap. About 3.95 GB of Webshare data
  remained (§10.14), shared with the AI Career starter (≈ 3.6 GB). At about 1.4 GB a month for Talks, the plan needs a bigger Webshare tier
  within about a month, whichever runs first.
- **Upcoming:** KubeCon NA (Nov 9–12) and re:Invent (Nov 30–Dec 4) each post hundreds of talks; GitHub Universe (Oct 28–29) and the
  AI Engineer NYC per-talk cuts are due now.

### 13.2 Decisions

1. **Migration (the next free number at build time; 022 is reserved for AC's `house_item_metadata`):** add to `talk_metadata`
   `published_at TIMESTAMPTZ`, `view_count BIGINT`, `views_refreshed_at TIMESTAMPTZ`, `source_playlist_id TEXT`. Index
   `(collection_id, published_at DESC)`. Backfill the 488 rows from `docs/talks/2026.csv` (`published_at`, `views`) through the existing
   `talks-metadata.js` upsert. Idempotent, mirrored in `init.sql`, with a `.down.sql`, validated in throwaway Docker Postgres both ways.
2. **The watch list, `src/scripts/talks/watch.ts`:** one entry per channel, `{channelHandle, eventPattern, conference, conference_slug,
   minMinutes?}`.
   - `eventPattern` is a regex over playlist titles that captures the event and the year. Example: CNCF
     `KubeCon \+ CloudNativeCon (North America|Europe|India|Japan|China) (\d{4})` → `kubecon-na` / `kubecon-eu`…, year from the title.
   - **A new playlist on a watched channel that matches its `eventPattern`** is picked up automatically, with the slug and year derived.
     That is the decision above. A matching playlist that maps to an **unknown slug** is still taken, and flagged in the report so the
     slug can be corrected before it spreads.
   - **New channels are never added by the job.** The report lists unwatched channels seen in the candidates' metadata (for
     example, a collaboration upload) as suggestions.
   - The existing `sources.ts` entries become the seed watch list: ~12 channels (CNCF, AI Engineer, Google Cloud, Microsoft, PyCon US,
     Google for Developers, Anthropic, OpenAI, plus AWS events, GitHub and AGNTCon once their channels are confirmed).
3. **The score is views per day, not views:** `score = view_count / max(age_days, 2)`, over candidates published within the last 60
   days. Same filters as §6 Q5: drop anything under 10 minutes, keynotes and highlight clips, and unavailable items. Already-ingested
   `youtube_id`s are skipped. The top 40 overall win, not 40 per conference, so a big event is limited by popularity, not by quota. A
   per-conference floor of 3 keeps a small event from being shut out by KubeCon.
4. **`src/scripts/talks-refresh.ts` (compiled, in-cluster; `kubectl exec … node dist/scripts/talks-refresh.js`):** one run does
   discover → score → select → (optional) ingest → metadata → stats → report.
   - **Dry-run by default:** prints the selection CSV (same columns as `2026.csv`, plus `score` and `source_playlist_id`), the quote
     total, `sufficient_funds`, and the proxy estimate at 8.2 MB per talk. Nothing is written.
   - **`--apply`** submits one `add_sources` job per conference through `/v1` from inside the cluster, using the Talks key from a new
     k8s Secret (`talks-refresh-key`; it never appears in a log, the CSV or a doc). It polls each job to completion before starting the
     next, then upserts `talk_metadata` for the completed talks. It reuses `ingest.ts`'s guards: it **stops** on `sufficient_funds: false`
     or any `failed` job, and never retries a paid job.
   - **Hard caps, enforced in code, overridable only by flags:** `--max-talks 40`, `--max-usd 15`, `--max-proxy-gb 0.35`. It stops at
     the first cap reached.
   - **`--stats-only`** refreshes `view_count` for every talk in the collection (`videos.list`, 50 per call: 488 talks ≈ 10 quota units)
     and writes nothing else. Every `--apply` also runs it.
   - **Quota:** discovery (`playlists.list` + `playlistItems.list` per watched channel) plus `videos.list` for candidates is well under
     1k units per run, against 10k a day.
   - **The report** (stdout, then pasted into this doc by the lead): talks added per conference, captions/Whisper mix, $, proxy
     estimate, new playlists picked up, unknown slugs, suggested channels, and the wallet balance after the run.
   - `docs/talks/2026.csv` stays the record. Each run appends its selected rows to `docs/talks/<year>.csv`, committed by the lead.
5. **The conference list comes from the data (rag-widget api-service + mcp-shim):**
   - The talks adapter validates `filters.conference` against `SELECT DISTINCT conference_slug FROM talk_metadata WHERE collection_id =
     $1`, cached for 5 minutes, instead of `sources.ts`. An unknown slug is still a 400, listing the current slugs.
   - The mcp-shim's `search_talks` stops listing the slugs and the count. It says "a conference slug, as returned in `facets`" and "a
     curated, weekly-updated set of recent conference talks". That makes **mcp-shim 0.3.1**, and a registry 0.3.1 publish on the
     owner's word (the server description can stay).
   - `openapi-v1.yaml` drops the `enum` and points to the facets.
6. **Fresh first, in two steps:**
   - **Step 1, TC6 (rag-widget only):** a `since` filter (`published_at >=`, ISO date) through the existing restriction path; `published_at`
     and `view_count` on every citation and in `facets`; and **a default freshness restriction when the caller gives no date filter.**
     The search restricts to the 2000 most recent talks. With 488 talks today that is every talk, so it has no effect until the
     collection passes 2000, about 9 months at 40 a week. It is in place so the cap never cuts relevance silently.
   - **Step 2, TC7 (chat-copilot; planned after a month of TC6 data):** a re-rank inside retrieval. chat-copilot fetches more candidates
     (for example topK × 3) and orders them by `relevance × (1 + w · freshness)`, where freshness blends age and views per day from the
     citation tags, before generation. `w` is set by an eval on fixed questions, so fresh talks win ties without burying the best
     answer. Ordering citations after generation is **not** enough, because the answer is already written from the original order.
7. **What TC6 does not include:** no CronJob (owner decision after the manual month, §13.4), no retirement of old talks, no broad
   YouTube keyword search, no chat-copilot change (TC7).

### 13.3 Tests (jest `--maxWorkers=2`)

- **Watch:** `eventPattern` fixtures per channel (real playlist titles, including 2027 and an unknown event); slug and year derivation;
  a non-matching playlist is ignored; a matching playlist with an unknown slug is taken and flagged.
- **Score and selection:** views per day with the 2-day floor; the 60-day window; the filters; skipping already-ingested ids; the global
  top 40 with the per-conference floor of 3; a deterministic tie-break on `youtube_id`.
- **Caps:** each cap stops the run before the first job over it; `sufficient_funds: false` stops; a failed job stops without a retry.
- **Dry run:** writes nothing (DB and `/v1` mocks assert no writes and no `add_sources`).
- **Migration:** both validation orders; the backfill matches 488 of 488.
- **Search:** an unknown slug is a 400 listing the DB slugs; a new slug becomes valid without a deploy (cache expiry); `since` restricts;
  `published_at` and `view_count` appear on citations and facets; the default freshness restriction is a no-op under 2000 talks.
- **mcp-shim:** the description no longer contains a slug list or a count (a snapshot assert).

### 13.4 Run order and owner gates

1. **Build and review** TC6 (rag-widget: migration, `watch.ts`, `talks-refresh.ts`, adapter and openapi changes; mcp-shim 0.3.1).
2. **Deploy** (owner's word): api-service image + migration + backfill; mcp-shim 0.3.1. Registry 0.3.1 publish (owner's word).
3. **Credit:** an admin credit grant to the Talks wallet (owner's word; at least $60 covers a month at the cap). **Webshare:** the owner
   reads the remaining data before the first `--apply`, and before each AC batch.
4. **Weekly, by hand, for four weeks:** the lead runs the dry run and posts the selection and the report. `--apply` runs on the owner's
   word in chat. The report goes into §13.5 here, one subsection per week.
5. **After four clean runs** (no failed jobs, caps respected, no wrong slugs), the owner decides on a weekly CronJob that runs
   `--apply` with the same caps and posts the report somewhere the owner reads (the plan doc or email; owner's choice then).
6. **About a month of TC6 data, then TC7** (the chat-copilot re-rank), planned separately.

**Timing:** if TC6 is built and deployed in the first week of November, the first `--apply` (around Nov 6) picks up GitHub Universe and the
AI Engineer NYC cuts. The KubeCon NA videos should land during the run of Nov 13 or Nov 20, and re:Invent's in early December.
