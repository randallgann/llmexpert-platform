# T1 baseline, phase split, and phase-1 plan

Recorded by plan-planner@llmexpert on 2026-10-16 for packet
`qitem-20261016222841-14229b56135bacb0` (T1-P0). Source of truth for scope:
`docs/milestones/TRANSCRIPTION_API_PLAN.md`, section "T1" and "Findings to carry into T1–T2".

## 1. Baseline on rag-widget `main`

| Item | Value |
|---|---|
| Repo | `/Users/rgann/source/llmexpert-platform/rag-widget` |
| Commit | `74c9aa9` (`main`, working tree clean) |
| Node | `v22.23.3` |
| npm | `10.9.9` |
| Date | 2026-10-16 |

### Tests

Command: `npx jest --ci` (identical to `npm test`, whose script is `jest`).

```
Test Suites: 1 skipped, 69 passed, 69 of 70 total
Tests:       13 skipped, 885 passed, 898 total
Snapshots:   0 total
Time:        33.668 s
```

- Failing test files: **none**. Failing tests: **0**.
- Skipped: 1 suite, 13 tests. Files containing `describe.skip`/`xdescribe` (one is the whole skipped suite, the others contribute skipped cases):
  `tests/integration/api/controllers/channelController.test.ts`,
  `tests/integration/services/youtube/fetcher.test.ts`,
  `tests/integration/services/youtube/videoFetcher.test.ts`.
- Exit code 0.

### Lint

Command: `npm run lint` (`eslint . --ext .ts,.tsx`).

```
✖ 1168 problems (0 errors, 1168 warnings)
```

- Errors: **0**. Warnings: 1168, all `@typescript-eslint/no-explicit-any`.
- Exit code 0.

### Note on the expected numbers

The rig culture note said "3 failing tests, ~40 lint errors on main". That is stale: at `74c9aa9`
main is fully green with zero lint errors. The pass bar for every T1 phase is therefore:
**0 failing tests, 0 lint errors, and no new `no-explicit-any` warnings above 1168.** The 3
skipped files above stay skipped; nothing in T1 touches them.

### Environment note for builders

Docker Desktop was **not running** when the baseline was taken (`docker ps` failed). The migration
validation in every phase needs a throwaway Postgres container, so the builder must start Docker
Desktop (`open -a Docker`, then wait for `docker ps` to succeed) before the validation step. That is
a local action, not a deploy.

## 2. Proposed T1 phase split (one branch per phase, off `main`)

The lead suggested three phases. The code supports four: the dashboard "Developer API key" work is
a separate surface (React + the key-creation endpoint's scope validation) that build and review can
finish independently of the `/v1` routes, and it is required before any customer can ingest.

| Phase | Branch | Content | Why it is its own phase |
|---|---|---|---|
| **P1** | `feat/t1-schema-resolver-pricing` | Migrations 015 + 016 (+ init.sql mirror, `.down.sql`, Docker validation script), model fields (`Channel.kind`, new `Video` columns, `IngestJob` model, `TokenTransaction` `'ingest'`), `ContextOrigin` + `'collection'`, `urlResolver.ts`, `pricingService.ts`, unit tests. | Pure schema + pure logic. No routes, no behaviour change for existing callers. Everything is unit-testable without the network. |
| **P2** | `feat/t1-ingest-metering` | `ingestJobService.ts` (limits, expansion, job state machine, `quote_id` Redis cache, per-video rejections, Video row creation + existing Pub/Sub publish), `tokenTrackingService.debitUsd` + refund path + `credited_usd_micros`, `costGovernance.checkIngestBudget`, `v1ForwardAuthController` `requiredScopeFor`/`isSpendingRoute` additions. Unit tests: job state machine, debit idempotency, budget 402 body. | The money path. Reviewable on its own because it has no HTTP surface yet. |
| **P3** | `feat/t1-collections-api` | `controllers/v1/v1CollectionController.ts`, routes in `v1Routes.ts` (`/v1/collections*`, `/v1/transcribe`, `/v1/quote`, `/v1/jobs/{id}`, `/v1/collections/{id}/query`), `addVideoSource` accepts URLs, problem+json 402 with the quote, OpenAPI update handed to the lead. Controller unit tests. | Thin façade over P1 + P2. Live verification from the plan ("a key transcribes one video plus `@handle` with `max_videos=3`…") happens after this phase deploys. |
| **P4** | `feat/t1-developer-keys` | Dashboard mints write-scope, all-collections "Developer API" keys: `ProgrammaticApiKeys.tsx` plus whatever server-side scope restriction backs it. | Separate surface; can run in parallel with P3 once P2 is merged. Needs App.tsx/SPA/ingress only if a new page is added (prefer extending the existing component so none are needed). |

Ordering: P1 → P2 → P3; P4 after P2 (parallel with P3 is fine). Each phase is "done" per the culture
rule (tests + lint at or better than the baseline above, migrations validated both orders, committed on
its branch) before the lead issues a deploy checklist. P1 and P2 ship no user-visible change, so the
lead may choose to deploy them together with P3.

### Deviations found in the code (flagged, not improvised)

1. **`token_transactions.transaction_type` is `VARCHAR(50)` with a CHECK constraint, not a Postgres
   enum.** The plan words migration 016 as `ALTER TYPE … ADD VALUE 'ingest'`. The intent (allow an
   `'ingest'` transaction type) is unchanged; the DDL becomes drop-and-recreate of the CHECK. The
   constraint is unnamed in `init.sql`, so its auto-generated name is
   `token_transactions_transaction_type_check`; the migration must `DROP CONSTRAINT IF EXISTS` that
   name and re-add it with the same name. Mechanical, so P1 proceeds; the lead should amend the plan
   wording.
2. **The migration-014 origin CHECK lives on `knowledge_contexts.origin`**, not on `channels`. The
   plan's "origin CHECK" is that constraint (also unnamed → `knowledge_contexts_origin_check`).
3. **`fetchVideoDetails` already requests `part=snippet,contentDetails,statistics,status`**, which
   returns `snippet.liveBroadcastContent` (`live` / `upcoming` / `none`), but
   `src/services/youtube/types.ts` does not declare that field. P1 adds it to the type; no extra
   API call is needed to reject live/upcoming videos.
4. **`transcript_cache` does not exist until T2**, so the P1 `videos.transcript_cache_id` column is
   added **without** a foreign key. T2's migration adds the FK.

### Pricing — RESOLVED by the owner 2026-10-16

Standard $0.10/min, whisper $0.25/min, query $0.05 flat, and the token multiplier is dropped for
`/v1/collections/{id}/query` (flat fee only). P1 may land these as the real defaults in `pricingService.ts`
instead of placeholders; P2 `debitUsd` still needs the micros→tokens conversion; P3 bills the flat fee only.

#### Original open question (kept for context)

`PRICE_QUERY_USD` and the per-minute ingest rates are unset anywhere today; the only pricing constant
is `V1_USD_PER_1K_TOKENS` (default 0.316) in `costGovernance.ts`, which is what produced the observed
$9.31 query debit. It bites in:

- **P1** `pricingService.ts` reads `PRICE_INGEST_STANDARD_USD_PER_MIN`, `PRICE_INGEST_WHISPER_USD_PER_MIN`,
  `PRICE_QUERY_USD` from env. P1 ships with clearly marked placeholder defaults so dev and tests run;
  the unit tests pass the rates in explicitly and do not depend on the defaults.
- **P2** `debitUsd` must convert USD micros to wallet tokens. The only existing conversion is
  `tokensToUsd` (USD = tokens / 1000 × `V1_USD_PER_1K_TOKENS`); the inverse of that is what P2 will use
  unless the human says otherwise.
- **P3** query billing is "flat fee plus existing token metering". With the current token metering a
  single query already costs ~$9; adding a flat fee on top makes this worse. The human must set
  `PRICE_QUERY_USD` and decide whether `/v1/collections/{id}/query` keeps the token multiplier before
  P3 deploys.

The `k3s` overlay env for these keys is a lead/human item at deploy time.

## 3. Phase-1 plan: `feat/t1-schema-resolver-pricing`

### Objective

Land the T1 schema (migrations 015 and 016, mirrored in `init.sql`, validated both orders in a
throwaway Docker Postgres), the matching Sequelize model fields, the `'collection'` context origin, and
two pure, unit-tested services: `src/services/youtube/urlResolver.ts` and
`src/services/pricing/pricingService.ts`. No routes, no controllers, no behaviour change for any
existing caller. Done means: committed on the branch with tests green, lint at 0 errors and ≤1168
warnings, `nameGuardrail.test.ts` and `collectionNameRegression.test.ts` green, and the migration
validation script passing.

### Assumptions

- Branch `feat/t1-schema-resolver-pricing` off `main` at `74c9aa9`. Never commit to `main`, never push.
- Deviations 1–4 above are accepted as mechanical. If anything else in the code contradicts a plan
  decision, stop and tell intake-lead.
- Docker Desktop is started locally by the builder for the validation script. No real database is
  touched; the script creates and destroys its own `postgres:15` container, like
  `scripts/validate-migration-014.sh`.
- Pricing defaults are the owner-decided numbers (standard 0.10/min, whisper 0.25/min, query 0.05 flat; decided 2026-10-16). Rates are still read from env at call time so the k3s overlay can override them.
- Collection names are never built in this phase. `kind='collection'` is a channel attribute;
  naming stays in `knowledgeContextResolver.ts` (KC-1 rule). `origin` stays provenance-only.

### Files to touch

**Migrations** (`rag-widget/database/`)

- `migrations/015_collections_ingest_jobs.sql` (idempotent; header format of 013/014):
  - `ALTER TABLE channels ADD COLUMN IF NOT EXISTS kind VARCHAR(20) NOT NULL DEFAULT 'channel' CHECK (kind IN ('channel','collection'))`; index `idx_channels_user_kind ON channels(user_id, kind)`.
  - `ALTER TABLE knowledge_contexts DROP CONSTRAINT IF EXISTS knowledge_contexts_origin_check; ADD CONSTRAINT knowledge_contexts_origin_check CHECK (origin IN ('channel','widget','demo','document','collection'))`.
  - `CREATE TABLE IF NOT EXISTS ingest_jobs` with: `id UUID PK`, `user_id UUID NOT NULL FK users ON DELETE CASCADE`, `channel_id UUID NOT NULL FK channels ON DELETE CASCADE` (the collection), `status VARCHAR(20) NOT NULL CHECK (status IN ('expanding','queued','processing','completed','partial','failed'))`, `quality VARCHAR(10) NOT NULL DEFAULT 'standard' CHECK (quality IN ('standard','whisper'))`, `language VARCHAR(16)`, `videos_requested INT NOT NULL DEFAULT 0`, `videos_accepted INT NOT NULL DEFAULT 0`, `videos_rejected INT NOT NULL DEFAULT 0`, `videos_completed INT NOT NULL DEFAULT 0`, `videos_failed INT NOT NULL DEFAULT 0`, `billed_minutes INT NOT NULL DEFAULT 0`, `price_usd_micros BIGINT NOT NULL DEFAULT 0`, `credited_usd_micros BIGINT NOT NULL DEFAULT 0`, `api_key_id UUID FK programmatic_api_keys ON DELETE SET NULL`, `x402_payment_id UUID` (no FK until T3), `quote_id VARCHAR(64)`, `idempotency_key VARCHAR(255)`, `rejected JSONB NOT NULL DEFAULT '[]'`, `error TEXT`, `created_at/updated_at/completed_at TIMESTAMPTZ`. Indexes on `(user_id)`, `(channel_id)`, `(status)`; partial `UNIQUE (user_id, idempotency_key) WHERE idempotency_key IS NOT NULL`.
  - `ALTER TABLE videos ADD COLUMN IF NOT EXISTS` ×6: `transcript_cache_id UUID` (no FK, see deviation 4), `ingest_job_id UUID REFERENCES ingest_jobs(id) ON DELETE SET NULL`, `source_youtube_channel_id VARCHAR(64)`, `source_youtube_channel_title VARCHAR(255)`, `language VARCHAR(16)`, `transcript_source VARCHAR(16) CHECK (transcript_source IN ('captions','whisper'))`. Index `idx_videos_ingest_job_id`.
  - `COMMENT ON COLUMN channels.kind` stating it is a façade discriminator and never a naming input.
- `migrations/015_collections_ingest_jobs.down.sql`: drop the videos columns, drop `ingest_jobs`, restore the origin CHECK without `'collection'`, drop `channels.kind` (and its index).
- `migrations/016_token_transactions_ingest.sql`: `ALTER TABLE token_transactions DROP CONSTRAINT IF EXISTS token_transactions_transaction_type_check; ADD CONSTRAINT token_transactions_transaction_type_check CHECK (transaction_type IN (<existing eight>, 'ingest'))`; `ADD COLUMN IF NOT EXISTS ingest_job_id UUID REFERENCES ingest_jobs(id) ON DELETE SET NULL`; index `idx_token_transactions_ingest_job_id`.
- `migrations/016_token_transactions_ingest.down.sql`: drop the column and index, restore the eight-value CHECK.
- `init.sql`: mirror every change inline (channels `kind`, knowledge_contexts CHECK at line ~1118, token_transactions CHECK at line ~347 plus `ingest_job_id`, the videos columns, the `ingest_jobs` table placed after `programmatic_api_keys` so its FK resolves). Never edit `init.sql` without the matching migration.
- `scripts/validate-migration-015-016.sh`, modelled on `validate-migration-014.sh` (same "never touches a real DB" header, own container name `migtest015`): order A = fresh `init.sql`; order B = `git show main:database/init.sql` + 015 + 016 via `node dist/database/migrate.js migrate` (or the equivalent psql apply if the runner needs env the script sets); assert `pg_dump --schema-only` of `channels`, `videos`, `ingest_jobs`, `token_transactions`, `knowledge_contexts` is identical across A and B; assert a second apply rewrites zero rows and leaves `schema_migrations` unchanged; assert `.down.sql` for 016 then 015 restores the main schema; insert one `token_transactions` row with `'ingest'` to prove the CHECK accepts it and one with `'bogus'` to prove it still rejects.

**Models** (`rag-widget/src/db/models/`)

- `Channel.ts`: add `kind: 'channel' | 'collection'` attribute (default `'channel'`), column `kind`.
- `Video.ts`: add `transcriptCacheId`, `ingestJobId`, `sourceYoutubeChannelId`, `sourceYoutubeChannelTitle`, `language`, `transcriptSource` (all nullable).
- `TokenTransaction.ts`: add `'ingest'` to `TransactionType`; add `ingestJobId: string | null`.
- New `IngestJob.ts`: Sequelize mapping of `ingest_jobs` with the status/quality unions as TS types; associations to `User`, `Channel`, `ProgrammaticApiKey`. Register it wherever the other models are initialised/associated.
- `src/services/context/knowledgeContextResolver.ts:115`: `ContextOrigin` gains `'collection'`. Nothing else in the resolver changes.

**Services**

- New `src/services/youtube/urlResolver.ts`:
  - `parseYouTubeUrl(input: string): ParsedYouTubeUrl` returning a discriminated union: `{kind:'video', videoId}` | `{kind:'channel', channelId}` | `{kind:'handle', handle}` | `{kind:'playlist', playlistId}` | `{kind:'invalid', reason}`. Hostname allowlist: `youtube.com`, `www.youtube.com`, `m.youtube.com`, `youtu.be`. Video forms delegate to `extractVideoId` (`videoFetcher.ts:300`) and validate the 11-char id (`/^[A-Za-z0-9_-]{11}$/`); `/shorts/<id>` and `/live/<id>` are also video forms. `/@handle` and a bare `@handle` → handle; `/channel/UC…` (24 chars, `UC` prefix) → channel; `?list=` → playlist (a `watch?v=&list=` URL is a **video**, not a playlist). `/c/…` and `/user/…` → invalid with reason `unsupported_channel_url`. Non-allowlisted hosts and unparsable strings → invalid. Never throws.
  - `resolveChannel(parsed, opts: {apiKey, maxVideos, maxDurationSeconds, fetch?}): Promise<ResolvedChannel>` where `ResolvedChannel = {channelId, channelTitle, videos: ResolvedVideo[], rejected: RejectedVideo[]}`. Uses `fetchChannelByHandle` / `fetchChannelById` (`fetcher.ts`) → `getUploadsPlaylistId` → `fetchPlaylistVideos` paged, stopping once `maxVideos` ids are collected → `fetchVideoDetails` in batches of 50 → per-video filter: `canProcessVideo(privacyStatus, 'public')` false → `private`; `snippet.liveBroadcastContent` `live`/`upcoming` → that reason; parsed ISO-8601 duration > `maxDurationSeconds` → `too_long`; missing details → `not_found`. `RejectedVideo = {videoId, reason}`. `ResolvedVideo = {videoId, title, durationSeconds, publishedAt, sourceChannelId, sourceChannelTitle}`.
  - `resolveVideos(videoIds[], opts)` applying the same per-video filter to explicit ids (used by P2 for `url`/`urls[]`).
  - Add `liveBroadcastContent?: 'live' | 'upcoming' | 'none'` to the snippet type in `src/services/youtube/types.ts`. Use `logger`, not `console`, in the new file (the existing youtube files use `console`; do not refactor them here).
- New `src/services/pricing/pricingService.ts` (pure, no imports from db/redis):
  - `loadPricingConfig(env = process.env): PricingConfig` → `{standardUsdPerMinMicros, whisperUsdPerMinMicros, queryUsdMicros}` from `PRICE_INGEST_STANDARD_USD_PER_MIN`, `PRICE_INGEST_WHISPER_USD_PER_MIN`, `PRICE_QUERY_USD`, with the owner-decided defaults (2026-10-16): standard `0.10` USD/min, whisper `0.25` USD/min, query `0.05` USD flat. These are real defaults, not placeholders.
  - `billableMinutes(durationSeconds): number` = `max(1, ceil(seconds/60))`.
  - `priceIngest(items: {youtubeId, durationSeconds, alreadyInCollection: boolean}[], quality, config): IngestQuote` → `{billedMinutes, priceUsdMicros, lines: {youtubeId, minutes, usdMicros, free: boolean}[]}`. Duplicate `youtubeId`s within one request are counted once; `alreadyInCollection` lines are free; cached-vs-fresh is not a pricing input (same price).
  - `queryFee(config): number` (USD micros).
  - All money is integer micros; no floats leave the module.

**Tests** (`rag-widget/tests/unit/…`, jest roots already include `tests/`)

- `tests/unit/services/youtube/urlResolver.test.ts`: a table-driven `parseYouTubeUrl` suite (≥20 rows: every accepted form, `watch?v=&list=` precedence, bad host, `/c/`, `/user/`, non-URL garbage, 10/12-char ids, `youtu.be/<id>?t=30`); `resolveChannel` with an injected fake `fetch` returning canned YouTube JSON: respects `maxVideos` across page boundaries, batches details by 50, rejects private/live/upcoming/too-long with the right reason, handle-not-found path.
- `tests/unit/services/pricing/pricingService.test.ts`: rounding (59 s → 1 min, 60 s → 1, 61 s → 2), minimum 1 minute for 0/undefined duration, dedupe within a request, `alreadyInCollection` free, standard vs whisper rate, `loadPricingConfig` parses env strings and falls back to defaults, integer micros only.
- `tests/unit/db/models/`: extend an existing model test (or add one) asserting `TokenTransaction` accepts `transactionType: 'ingest'` and `Channel.kind` defaults to `'channel'`.
- Existing guards that must stay green: `nameGuardrail.test.ts`, `collectionNameRegression.test.ts`, `channelService.contextIdentity.test.ts`.

### Commands

```bash
cd /Users/rgann/source/llmexpert-platform/rag-widget
git checkout -b feat/t1-schema-resolver-pricing main
npm run build                                   # emits dist/database/migrate.js used by the validation script
npm test -- tests/unit/services/youtube/urlResolver.test.ts tests/unit/services/pricing/pricingService.test.ts
npm test                                        # full suite: expect 0 failures, same 1 skipped suite
npm run lint                                    # expect 0 errors, ≤1168 warnings
open -a Docker && until docker ps >/dev/null 2>&1; do sleep 2; done
bash scripts/validate-migration-015-016.sh      # throwaway postgres:15 only
git add -A && git commit                        # on the branch; no push
```

### Verification (what "done" is)

1. `npm test`: 0 failing tests; suite count 70+ with the same single skipped suite; the new resolver and pricing suites present and passing.
2. `npm run lint`: 0 errors; warnings ≤ 1168 (no new `any`).
3. `scripts/validate-migration-015-016.sh` passes: schema identical for fresh `init.sql` vs `main` `init.sql` + 015 + 016; re-apply is a no-op; down migrations restore the `main` schema; `'ingest'` accepted, `'bogus'` rejected by the CHECK.
4. `grep -rn "cc-" src/services/youtube/urlResolver.ts src/services/pricing/` returns nothing (no collection-name construction outside the resolver).
5. `git diff main --stat` shows only the files listed above plus the two test files and the validation script. No changes under `chat-copilot/` or `youtube-video-transcriptor/`, no `.env*` files.
6. Builder reports verbatim test/lint summaries and the validation script's final lines; anything not run is reported as not run.

### Handoff notes for build-builder

- Read `database/migrations/014_knowledge_contexts.sql` and `scripts/validate-migration-014.sh` first; copy their conventions (header block, "never touches a real DB" banner, idempotency guards).
- The `token_transactions` CHECK is unnamed in `init.sql`; confirm the auto-generated name in the Docker container with `\d token_transactions` before relying on it in 016. If Postgres named it differently, use `DO $$ … $$` to look it up from `pg_constraint` rather than hard-coding.
- `fetchVideoDetails` returns ISO-8601 durations (`PT1H2M3S`); `channelService.ts` already parses that somewhere; reuse rather than re-implement.
- Keep `urlResolver.ts` free of DB access and `pricingService.ts` free of everything but env parsing, so P2 can compose them inside a transaction.
- Do not touch `ProgrammaticApiKeys.tsx`, `v1Routes.ts`, `v1ForwardAuthController.ts`, or `costGovernance.ts` in this phase; they belong to P2/P3/P4.
- If `IngestJob` needs a place in a central model registry (`src/db/models/index.ts` or wherever associations are wired), follow the `KnowledgeContext` model's example.
- On completion: hand the branch name, commit SHA, and the verbatim verification output to review-reviewer via the queue, and copy intake-lead.

## 4. Carry-forward items from P1 (for P2 planning)

Reported by build-builder 2026-10-16 at P1 handoff (`feat/t1-schema-resolver-pricing` @ `d62bbdc`):

- **Playlist expansion is not implemented.** `parseYouTubeUrl` recognises `?list=` playlists, but
  `resolveChannel` handles only `@handle` and `/channel/UC…`. The plan's source contract accepts
  `url|urls[]|channel_url(s)`; P2 must decide whether a playlist URL is accepted (expand via
  `fetchPlaylistVideos` with the same per-video filter and `max_videos` cap) or rejected per source with
  reason `unsupported_source`. Lead's default: accept it, since the fetcher path already exists.
- `src/services/youtube/types.ts` already declared `liveBroadcastContent`; deviation 3 above needed no change.

## 5. Phase-2 plan: `feat/t1-ingest-metering` (drafted 2026-10-16 against P1 @ `d62bbdc`; hand off only after P1 passes review)

### Objective

Make an ingest submission chargeable and trackable end to end, with no HTTP surface yet: expand
sources into videos (P1 resolver, plus playlists), quote with the P1 pricing core, enforce the limits,
charge the wallet at accept time inside the job transaction, create the Video rows and publish them
through the existing pipeline, refund per-video failures, and teach the forward-auth and budget layers
about the new spending paths. Done means: unit tests for the job state machine, debit idempotency,
refund idempotency, limits and the 402 body pass; the full suite is at or better than the baseline;
nothing under `/v1` behaves differently for existing callers; committed on the branch, no push.

### Assumptions

- Branch `feat/t1-ingest-metering` is **stacked on the P1 branch head after rework**
  (`feat/t1-schema-resolver-pricing`), not on `main` and not on `d62bbdc`: P1 does not merge to main
  until the T1 deploy, and P3 stacks on P2 (lead decision 2026-10-16, section 6). P1's exports are the contract: `parseYouTubeUrl`,
  `resolveVideos`, `resolveChannel`, `UrlResolveError`, `priceIngest`, `loadPricingConfig`,
  `IngestJob` model.
- Playlists are accepted (lead's decision 2026-10-16): a playlist URL expands through
  `fetchPlaylistVideos` with the same per-video filter and the per-channel cap.
- USD to wallet tokens: the wallet is denominated in tokens; the only existing conversion is
  `tokensToUsd` in `costGovernance.ts` (USD = tokens / 1000 × `V1_USD_PER_1K_TOKENS`, default 0.316).
  P2 uses its exact inverse, `usdMicrosToTokens = ceil(usdMicros / (USD_PER_1K_TOKENS × 1000))`,
  rounding **up** to whole tokens, so $0.10/min ≈ 317 tokens/min at the default rate. No new wallet
  currency is introduced. `ingest_jobs.price_usd_micros` is the source of truth; tokens are derived
  at debit time and never stored as the price (lead decision, section 6).
- Redis is used only for the `quote_id` cache. Redis down: `/v1/quote` still returns a price with
  `quote_id: null`; accept without a `quote_id` re-expands and re-prices (same price, deterministic).
  Never fail open on the budget check (existing policy).
- Collections are channels with `kind='collection'`; P2 does not create them (P3 does). The service
  takes a `Channel` row and asserts `kind === 'collection'` or an ordinary channel for the
  `addVideoSource`-accepts-URLs path.
- No Pub/Sub message format changes. Each accepted video goes through
  `videoProcessorService.queueVideosForProcessing([id])` exactly as `v1IngestionService.addVideoSource`
  does today.

### Files to touch

**Resolver addition** (`src/services/youtube/urlResolver.ts`, P1 file)

- `resolvePlaylist(parsed: {kind:'playlist'}, opts: ResolveChannelOptions): Promise<ResolvedVideos>`:
  `fetchPlaylistVideos(playlistId)` paged until `maxVideos` ids, then the same `fetchVideoDetails`
  batches and per-video filter as `resolveChannel`. `sourceChannelId/Title` come from each video's
  own snippet. Unit-test with a fake fetch.

**New `src/services/ingest/ingestJobService.ts`**

- Types: `IngestSourceInput = {url?: string, urls?: string[], channel_url?: string, channel_urls?: string[], max_videos_per_channel?: number, quality?: IngestQuality, language?: string}`;
  `ExpandedSources = {videos: ResolvedVideo[], rejected: RejectedSource[]}` where `RejectedSource = RejectedVideo | {source: string, reason: InvalidUrlReason | ResolveErrorCode}`.
- `limits()` reads env with defaults from the plan: `INGEST_MAX_VIDEO_SECONDS=14400`,
  `INGEST_DEFAULT_VIDEOS_PER_CHANNEL=25`, `INGEST_MAX_VIDEOS_PER_CHANNEL=200`, `INGEST_MAX_CHANNELS_PER_JOB=10`,
  `INGEST_MAX_VIDEOS_PER_JOB=500`, `INGEST_MAX_MINUTES_PER_JOB=3000`.
- `expandSources(input, limits): Promise<ExpandedSources>`: parse every source with `parseYouTubeUrl`
  (invalid → rejected with reason, never throws); `video` → `resolveVideos`; `channel`/`handle` →
  `resolveChannel`; `playlist` → `resolvePlaylist`; cap channels+playlists at `maxChannelsPerJob`
  (over-cap sources rejected `too_many_channels`); dedupe by `videoId` across sources; cap at
  `maxVideosPerJob` (`job_video_cap`), then total billable minutes at `maxMinutesPerJob`
  (`job_minute_cap`, drop newest-last). `UrlResolveError.youtube_unavailable` → rethrow as 503
  problem; `channel_not_found` → rejected source.
- `quote(channel, input): Promise<Quote>`: `expandSources` → mark `alreadyInCollection` by one
  `Video.findAll({where:{channelId, youtubeId: In(ids)}})` → `priceIngest` → `{quote_id, videos_accepted,
  videos_rejected, billed_minutes, price_usd_micros, lines, expires_at}`. Cache
  `{channelId, userId, quality, language, videos, rejected, priceUsdMicros, billedMinutes}` in Redis at
  `v1:quote:<keyId>:<quote_id>` with a 900 s TTL (`INGEST_QUOTE_TTL_SECONDS`). `quote_id` is
  `qt_` + 24 random base62 chars.
- `accept(principal, channel, input | {quote_id}, idempotencyKey?): Promise<IngestJob>`:
  1. Resolve the expansion: from the quote cache (must match `keyId`, `channelId`) or by calling
     `expandSources` + pricing again.
  2. `checkIngestBudget(principal, priceUsdMicros)` (below). Deny → throw `problems.paymentRequired`
     with the quote as problem-body extension fields (`quote_id`, `price_usd`, `billed_minutes`).
  3. One Sequelize transaction: `IngestJob.create(status:'expanding' → 'queued', counts, billedMinutes,
     priceUsdMicros, apiKeyId, quoteId, idempotencyKey, rejected)`; `tokenTrackingService.debitUsd(...)`
     with the same `transaction`; `Video.bulkCreate` for accepted videos with `ingestJobId`,
     `sourceYoutubeChannelId/Title`, `language`, `selectedForProcessing: true`, `processingStatus:
     'pending'`, skipping `alreadyInCollection` ids. Commit.
  4. After commit: `queueVideosForProcessing(newVideoIds)`; videos that fail to queue are marked
     `failed` with `processingError` and go through the refund path below; job status → `processing`
     (or `failed` if nothing queued, with full refund).
  5. Idempotency: `IngestJob.findOne({where:{userId, idempotencyKey}})` before step 3 returns the
     existing job unchanged (the partial UNIQUE index from 015 is the backstop under races; catch the
     unique-violation and re-read).
- `onVideoTerminal(videoId, status: 'completed'|'failed', error?)`: no-op unless
  `video.ingestJobId` is set. In one transaction with `IngestJob` row-locked (`FOR UPDATE`): increment
  `videosCompleted` or `videosFailed`; on `failed`, compute the video's line price from
  `billableMinutes(video.durationSeconds)` × the job's quality rate and call
  `tokenTrackingService.refundIngest(...)` (below) once, guarded by an existing-refund lookup
  (`TokenTransaction.findOne({where:{ingestJobId, transactionType:'refund', description: 'ingest-refund:'+videoId}})`);
  add to `creditedUsdMicros`. When `videosCompleted + videosFailed === videosAccepted`: status →
  `completed` (0 failed), `partial` (some), `failed` (all); set `completedAt`.
- `getJob(principal, jobId)` for P3: owner check only.

**Billing** (`src/services/billing/tokenTrackingService.ts`)

- `debitUsd(userId, usdMicros, description, apiKeyId, ingestJobId, transaction)`: locks the user row
  (`FOR UPDATE`) on the caller's transaction, converts with `usdMicrosToTokens`, deducts trial first then
  paid exactly like `consumeTokensWithMultiplier`, creates a `TokenTransaction` with
  `transactionType:'ingest'`, `tokens:-n`, `apiKeyId`, `ingestJobId`, `description`. Insufficient
  balance → throws a typed `InsufficientBalanceError` so `accept` rolls back and returns 402.
  Idempotent per job: if a `TokenTransaction` with `ingestJobId` and `transactionType:'ingest'` already
  exists, return it without deducting. Does not broadcast until the caller commits (return a
  `postCommit` hook or let `accept` call `broadcastBalanceUpdate`).
- `refundIngest(userId, usdMicros, ingestJobId, videoId, transaction)`: increments the balance by the
  same conversion, creates `transactionType:'refund'`, `ingestJobId`, `description:'ingest-refund:'+videoId`.
  `refundTokens` stays as is for existing callers.
- Export `usdMicrosToTokens` from `costGovernance.ts` next to `tokensToUsd` so both directions share
  `USD_PER_1K_TOKENS`.

**Budget** (`src/services/programmaticApiKey/costGovernance.ts`)

- `checkIngestBudget(principal, usdMicros): Promise<BudgetCheckResult>`: runs the same three checks
  as `checkQueryBudget`, then additionally requires `tokenBalance + trialTokensRemaining >=
  usdMicrosToTokens(usdMicros)` (`wallet_exhausted` with the shortfall in `detail`) and, when a per-key
  period budget exists, `consumed + tokens <= tokenBudgetPeriod` (`key_budget_exhausted`). After a
  successful debit, `accept` calls the existing `recordSpendInRedis(keyId, tokens)`.

**Forward auth** (`src/api/controllers/v1/v1ForwardAuthController.ts`)

- `requiredScopeFor`: `POST /v1/collections/{id}/query` → `'query'` (alongside `/v1/query`,
  `/v1/chat`); `POST /v1/quote` → `'read'` (free); every other new POST stays `'write'`.
- `isSpendingRoute`: add `POST /v1/collections`, `POST /v1/collections/{id}/sources`,
  `POST /v1/transcribe`, `POST /v1/collections/{id}/query`. **Not** `/v1/quote`, **not** `GET /v1/jobs/{id}`.
  The gateway pre-gate keeps calling `checkQueryBudget` (it has no price yet); the exact
  `checkIngestBudget` runs in the controller after the quote (P3). Document this two-stage gate in the
  function comment.

**Status sinks** (two call sites, each one line plus an import)

- `src/services/processing/videoProcStatusSubscriber.ts` `updateVideoStatus`: after the row update,
  if the mapped status is `failed` or `completed`, call `ingestJobService.onVideoTerminal(videoId, status, error)`.
- `src/services/transcription/transcriptMemoryService.ts` `updateVideoStatus` (line ~1228): same call
  for `completed` and `failed`. Both wrapped in try/catch + `logger.error`; a job-accounting failure
  must never block the pipeline or the WebSocket broadcast.

**Tests** (`tests/unit/…`)

- `tests/unit/services/ingest/ingestJobService.test.ts`: `expandSources` with mocked resolver
  functions (dedupe across sources, channel cap, video cap, minute cap, invalid URLs become rejected
  sources, `youtube_unavailable` → 503); `quote` cache hit vs miss and `keyId`/`channelId` mismatch;
  `accept` happy path creates job + videos + one `'ingest'` transaction and queues; insufficient
  balance → 402 and nothing persisted; same `idempotencyKey` returns the same job; `onVideoTerminal`
  state machine table (0 failed → `completed`, some → `partial`, all → `failed`; refund exactly once per
  video even when called twice; ignored for videos with no `ingestJobId`). Use `sequelize-mock`-free
  style the repo already uses in `tests/unit/services/programmaticApiKey/*` (jest mocks of models).
- `tests/unit/services/billing/tokenTrackingService.test.ts`: extend with `debitUsd` (trial-first,
  insufficient → throws, idempotent per job) and `refundIngest`.
- `tests/unit/services/programmaticApiKey/costGovernance.test.ts`: `checkIngestBudget` four outcomes
  and `usdMicrosToTokens` round-trip with `tokensToUsd`.
- `tests/unit/api/controllers/v1ForwardAuthController.test.ts` (exists under `tests/unit/api/controllers/`):
  extend the scope/spending tables for the new paths.
- `tests/unit/services/youtube/urlResolver.test.ts`: add `resolvePlaylist` cases.

### Commands

```bash
cd /Users/rgann/source/llmexpert-platform/rag-widget
git checkout -b feat/t1-ingest-metering feat/t1-schema-resolver-pricing   # stacked on the reworked P1 head
npm test -- tests/unit/services/ingest tests/unit/services/billing tests/unit/services/programmaticApiKey tests/unit/api/controllers/v1ForwardAuthController.test.ts tests/unit/services/youtube/urlResolver.test.ts
npm test            # 0 failures, same single skipped suite
npm run lint        # 0 errors, no new warnings above the P1 count
git add -A && git commit   # no push
```

No migration in this phase (015/016 already carry every column P2 needs), so no Docker validation.
If the builder finds a column missing, that is a plan deviation: stop and escalate rather than add a
migration ad hoc.

### Verification (what "done" is)

1. `npm test` 0 failures; the five test files above present and passing.
2. `npm run lint` 0 errors; warnings not above the count P1 left.
3. `grep -rn "cc-" src/services/ingest/` returns nothing; `nameGuardrail.test.ts` green.
4. `git diff <base> --stat` touches only: `urlResolver.ts`, new `src/services/ingest/ingestJobService.ts`,
   `tokenTrackingService.ts`, `costGovernance.ts`, `v1ForwardAuthController.ts`, the two status-sink
   files, and tests. No routes, no controllers other than forward-auth, no `init.sql`.
5. Existing `/v1/channels/*/sources` behaviour unchanged (its tests still pass untouched).
6. Builder reports verbatim test/lint summaries and says what was not run.

### Handoff notes for build-builder

- Read `v1IngestionService.addVideoSource` first; `accept` is that function generalised to N videos
  with the charge in front. Keep the orphan-row cleanup idea: anything that fails to queue is refunded,
  not left pending.
- The wallet row lock pattern is in `consumeTokensWithMultiplier` (`User.findByPk(..., {transaction,
  lock: transaction.LOCK.UPDATE})`). Reuse it; do not open a second transaction inside `debitUsd`.
- `refundTokens` must stay untouched; it has other callers.
- `problems.paymentRequired(detail)` in `problemDetails.ts` may not accept extension fields; if not, add
  an optional `extensions` object parameter rather than a new helper.
- Status sinks: the one-line calls must be fire-and-forget safe. If `ingestJobService` imports the
  models that `transcriptMemoryService` imports, watch for an import cycle; break it by importing the
  service lazily inside the function if needed.
- Open question to carry to P3, not solve here: the gateway pre-gate cannot know the price, so a key
  with a near-empty wallet passes the gateway and gets 402 from the controller. That is acceptable and
  documented; do not try to move pricing into forward-auth.

## 6. Lead decisions for P2 (2026-10-16)

- **USD→tokens:** use the exact inverse of `tokensToUsd` (`V1_USD_PER_1K_TOKENS`, 0.316). No new wallet
  currency. Round **up** to a whole token so the wallet is never undercharged; `ingest_jobs.price_usd_micros`
  is the source of truth and the token figure is derived from it at debit time. Refunds use the same
  conversion on the per-video share.
- **Budget gate:** two-stage as proposed. The gateway pre-gate only checks scope/spending-route; the exact
  `checkIngestBudget` runs in the controller after the quote and returns 402 with the quote in the problem
  body. `/v1/quote` is free and `/v1/jobs/{id}` is not a spending route.
- **Branch base:** P1 is not merged to `main` until the T1 deploy (plan execution notes: deploy, verify,
  then merge). So P2 **stacks on the P1 branch head after rework** (`feat/t1-schema-resolver-pricing`, not
  the pre-rework `d62bbdc`). P3 stacks on P2. At deploy time the lead merges P1→P2→P3 into `main` in order.

## 7. P1 closed (2026-10-16)

Accepted by intake-lead at `59ada13` on `feat/t1-schema-resolver-pricing` (commits `d62bbdc`, `59ada13`).
Reviewer evidence: `rag-widget/docs/review/t1-p1/01-review-reviewer.md` (rework) and
`02-rereview-reviewer.md` (clearance). Independent: 977 pass / 13 skip / 0 fail; lint 0 errors / 1168
warnings; build exit 0; Docker migration validation 32 PASS. Not pushed, not merged, not deployed.
The `02-rereview-reviewer.md` addendum was committed by the builder as `f4e0a97` (docs only). **P1 branch head
for P2 to stack on: `f4e0a97`.** Note: `repro.cjs` exits 1 on the fixed code by design (it treats the now-expected
rejection as an error); the Jest regression tests are the pass proof.

## 8. Phase-4 plan: `feat/t1-developer-keys` (drafted 2026-10-16 against P1 @ `f4e0a97`; hand off only after P2 passes review)

### Objective

Let a dashboard user mint a **Developer API key**: scopes `query`, `read`, `write`, `allChannels: true`,
so the key can create collections and ingest through `/v1` (P3) without a pre-created channel. Today
the only place that mints `/v1` keys is the per-widget `ProgrammaticApiKeys.tsx`, which hard-codes
`['query','read']` and one channel. Done means: a new "Developer API keys" section on
`/settings/account` lists, creates (key shown once) and revokes such keys; the per-widget component is
unchanged; a jsdom test and a service test pin the contract; suite and lint at or better than the bar;
committed on the branch, no push.

### What the code already does (so P4 stays small)

- `programmaticApiKeyService.createKey` already accepts `scopes` from `VALID_SCOPES = ['query','read','write']`
  and `allChannels: true` with empty `channelIds` (`programmaticApiKeyService.ts:20,110-118`).
  `POST /api/keys` (`programmaticKeyController.createKey`) passes both through. **No server schema or
  validation change is needed to mint the key.** The restriction is purely in the React component.
- `GET /api/keys` returns `scopes` and `allChannels` per key; `DELETE /api/keys/:id` revokes.
- `/settings/*` is already in the SPA fallback (`app.ts:386`), in `kubernetes/ingress.yml` and in
  `overlays/production/ingress-prod.yaml`. Adding a section to the existing `/settings/account` page
  therefore needs **no** App.tsx route, no SPA entry and no ingress change. That is why P4 extends
  `settings/account.tsx` instead of adding a `/developer` page.

### Assumptions

- Branch `feat/t1-developer-keys` stacked on the P2 branch head after review (P4 depends on P2 only at
  runtime; the lead chose the stacking order so T1 deploys as one chain). If the lead prefers it on
  `f4e0a97`, the plan is unchanged.
- "All collections" = `allChannels: true`. Collections are channels with `kind='collection'`, so an
  all-channels principal reaches them with no change to `authorizeChannelAccess`. **P3 must verify**
  that `authorizeChannelAccess` does not filter by `kind` (it is a P3 verification item, not P4 work).
- Rate limit default stays 60/min as in the widget component; the form exposes it. Expiry is
  optional and uses the controller's existing `expiresAt` handling.
- Existing channel-scoped keys keep excluding `write`; the widget component is not touched.

### Files to touch

**Frontend**

- New `src/views/settings/components/DeveloperApiKeys.tsx` (props: `authenticatedFetch`). Built from
  `widgets/components/ProgrammaticApiKeys.tsx`'s list/create/reveal/revoke flow, with these differences:
  - lists only keys where `allChannels === true` (from `GET /api/keys`); channel-scoped keys are shown
    with a one-line pointer to their widget page, not listed here;
  - create posts `{ name, scopes: ['query','read','write'], allChannels: true, channelIds: [],
    rateLimitPerMinute, expiresAt? }`;
  - the create modal states plainly what the key can do: "query and read every channel and collection
    you own, create collections, and ingest videos that are billed to your wallet";
  - reveal-once banner and copy button as in the widget component; revoke with inline confirm;
  - scope badges show all three scopes and an amber "all channels" badge.
- `src/views/settings/account.tsx`: render `<DeveloperApiKeys authenticatedFetch={authenticatedFetch} />`
  as a new `Heading level={3}` section "Developer API keys" between "Token & Billing Status" and
  "Login History", with a `Text` line linking to the `/v1` docs path once P3 publishes it (plain text
  "See the API reference" for now; no dead link).
- `src/components/DashboardLayout.tsx`: no new nav item. (`Settings` already routes to `/settings/account`.)
- Shared helper: lift `formatDate` and the `ProgrammaticKeyData` type into
  `src/views/shared/programmaticKeys.ts` and import it from both components, so the two views cannot
  drift. Nothing else in the widget component changes.

**Backend**

- `src/api/controllers/programmaticKeyController.ts` `createKey`: no behaviour change. Add one
  `logger.info` with `{ userId, allChannels, scopes }` when a key with `write` + `allChannels` is minted
  (audit trail; the `programmatic_api_keys_audit` table already records creation if it does today;
  builder confirms and does not duplicate).
- `src/services/programmaticApiKey/programmaticApiKeyService.ts`: no change. The test below pins
  the contract so a future tightening of `VALID_SCOPES` or `allChannels` fails loudly.

**Tests**

- `tests/unit/components/developerApiKeys.test.tsx` (jsdom project, pattern from
  `widgetsEmptyState.test.tsx`): A. renders only `allChannels` keys from a mocked `/api/keys`; B. create
  posts exactly the body above and shows the revealed key once; C. create error surfaces the server
  `message`; D. revoke calls `DELETE /api/keys/:id` after confirm and refreshes the list.
- `tests/unit/services/programmaticApiKey/programmaticApiKeyService.test.ts`: extend with "write +
  allChannels + empty channelIds is accepted" and "unknown scope is rejected with 400" (the second
  likely exists; keep one assertion, don't duplicate).
- `tests/unit/api/controllers/`: if a `programmaticKeyController` test exists, add the write+allChannels
  pass-through case; otherwise skip (service test covers it).

### Commands

```bash
cd /Users/rgann/source/llmexpert-platform/rag-widget
git checkout -b feat/t1-developer-keys feat/t1-ingest-metering   # P2 head 8a40ba4 (passed review, artifacts committed)
npm test -- tests/unit/components/developerApiKeys.test.tsx tests/unit/services/programmaticApiKey
npm test            # 0 failures, same single skipped suite
npm run lint        # 0 errors, no new warnings
npm run build       # webpack bundle must build (public/js/bundle.js); server tsc clean
git add -A && git commit   # no push
```

No migration, no Docker validation, no ingress change in this phase.

### Verification (what "done" is)

1. `npm test` 0 failures; the jsdom test present and passing.
2. `npm run lint` 0 errors; warnings not above the P2 count.
3. `npm run build` exits 0 (both the server `tsc` and the webpack bundle).
4. `git diff <base> --stat` touches only: the new component, `settings/account.tsx`, the shared helper,
   the widget component's import lines only, `programmaticKeyController.ts` (one log line), and tests.
   No `App.tsx`, no `app.ts`, no ingress files.
5. Manual check the builder reports (local `npm run dev`, logged in): the section renders on
   `/settings/account`; creating a key returns an `llm_live_…` key shown once; `GET /api/keys` lists it
   with `allChannels: true` and all three scopes; revoking removes it. Report "not run" if not run.
6. Live check after the T1 deploy (lead's checklist, not P4's gate): the minted key passes forward-auth
   for `POST /v1/collections` (P3) with scope `write`.

### Handoff notes for build-builder

- Read `widgets/components/ProgrammaticApiKeys.tsx` top to bottom first; the new component is the same
  flow with the scope/channel policy inverted. Do not generalise the widget component with flags; two
  small components beat one with modes.
- `settings/account.tsx` is ~580 lines and fetches profile, billing and login history on mount. Keep the
  new section self-contained (its own loading/error state) so a `/api/keys` failure cannot blank the
  page.
- The jsdom test must mock `@heroicons/react/16/solid` exactly like `widgetsEmptyState.test.tsx` does,
  or the icons will fail to render under ts-jest.
- If `programmaticKeyController` already writes an audit row on create, do not add a second log of
  the same event; one line in the audit is the trail.

## 9. Lead decisions on P2 deviations (2026-10-16, `feat/t1-ingest-metering` @ `97fe92f`)

The builder listed 14 deviations in the review packet. Lead rulings:

- **Deviation 1 (recount counters from Video rows): the recount is right, the side effect is not.** A
  job must never read `completed` while any accepted video has not finished its memory import. From the
  customer's side `completed` means "I can query this now"; a transcript that is not yet in Qdrant fails
  that. Requirement for P2 clearance: a video counts as completed only at its final terminal (after memory
  import), and the job stays `processing` until then. If the Video row has no marker that distinguishes
  "transcribed" from "imported", add the minimal one (or treat transcriptor-completed as non-terminal for
  the job). Reviewer verifies with a test: transcriptor completed → job still processing; import completed →
  job completed; import failed → partial + refund.
- **Deviation 3 (refunds credit paid balance even for trial debits):** accepted for parity with the
  existing `refundTokens`; failures are infrastructure-side so a customer cannot farm it. Carried to the plan's
  risks list. Fix together with the wallet bucket model later, not in T1.
- Deviations 2, 4–14: accepted as mechanical. Note for P3: the quote shape in deviation 12 is the API contract
  the controller renders; the lead will mirror it into OpenAPI from the P2 code, not from the plan text.
- Residual risks accepted as listed (mocked DB/Redis/Pub/Sub; N publishes per job; `PT<seconds>S` durations).
- **Deviation 1 fix approved in advance:** transcriptor hook reports only `failed`; only the memory import
  can report `completed`; the recount treats a video as completed only after the import marker, not on
  `processingStatus`. Accepted risk (not T1 scope): if the import never runs after a successful
  transcription, the job stays `processing` with no timeout. A stale-job sweep is a T2/ops item; record
  it in the plan's risks.
- **Reviewer findings at 97fe92f (rework packet, all three blocking):** (a) the section-9 completion
  blocker reproduced; `processingStage` exists but both status paths write `completed`, so it is not a
  durable import marker yet. (b) Postgres period consumption ignores `ingest` transactions, so with Redis
  down or the spent key full, ingest is still allowed past the period cap. (c) A quote cached at $0.10/min
  is debited at $0.25/min after a price-config change; the plan requires the accepted price to equal the
  quote, so the debit must use the cached quote's `price_usd_micros`, never the live rate.
- **P2 rework at `58da34c`:** transcriptor `completed` on an ingest video is stored as `processing`; only
  the memory import stores `completed` and an imported row is never overwritten. Key period spend counts
  ingest debits net of refunds. A cached quote charges its own price list. Side effect for the lead's
  OpenAPI pass: `/v1/usage` token totals now include ingest spend. Builder reports two repro lines still
  show the old result and attributes it to the script's fakes; the reviewer adjudicates that independently.
- **Re-review of `58da34c`:** reviewer adjudicated the repro discrepancy independently. The budget
  repro's fake was wrong (did not evaluate `Op.or`); the builder's fix is correct. Cached pricing and
  period accounting are clear. One real race remains: the transcriptor sink reads `processing`, the
  import commits `completed`, then the transcriptor's stale `video.update` overwrites the imported row.
  A stale `failed` message can even mark an imported video failed and refund it (200000 micros in the
  test). Rework: the status write must be an atomic conditional update (never overwrite an imported
  row), proven by the reviewer's deterministic tests over both real sinks.
- **Race fix at `a7dbed7`:** ingest video status writes are conditional (`WHERE status <> 'completed'`);
  0 rows updated means no refund and no broadcast. Builder proved the atomicity in a throwaway
  `postgres:15` (guarded write waited on the row lock and updated 0 rows; the old write overwrote
  completed with failed). The reviewer's in-memory fake ignores the WHERE, so the reviewer must adjudicate
  against the real path (fix the fake or re-run the Postgres proof).

## 10. P2 closed (2026-10-16)

Accepted by intake-lead at `a7dbed7` on `feat/t1-ingest-metering` (commits `97fe92f`, `58da34c`, `a7dbed7`,
stacked on P1 `f4e0a97`). Reviewer evidence: `rag-widget/docs/review/t1-p2/01..03-*.md` plus the corrected
race harness. Independent: 1104 pass / 13 skip / 0 fail; lint 0 errors / 1168 warnings; build exit 0;
`repro.cjs` exit 0. Race proof: reviewer's predicate-evaluating harness over both real sinks (7 cases) and
the builder's throwaway-Postgres interleaving; together they cover sink logic and row-lock semantics. No
schema change. Not pushed, not merged, not deployed. The builder committed the final review artifacts as `8a40ba4` (docs only).
**P2 head for P3 and P4 to stack on: `8a40ba4`.** Merge order at deploy: P1 → P2 → P3 → P4
(P4 rebases onto P3 if needed; they touch disjoint files).
Accepted limitations carried: trial→paid refund parity; Redis budget overstatement after a refund until TTL
reseed; no timeout when the memory import never runs.

## 9. Phase-3 plan: `feat/t1-collections-api` (drafted 2026-10-16 against P2 @ `8a40ba4`; hand off when P4 is through review or the builder is idle; disjoint files from P4)

### Objective

Expose P2 over HTTP as the `/v1` collections façade from the plan: create/list/get collections, quote,
add sources (any URL), one-shot transcribe, job status, collection query at a flat fee, URL support on
the existing channel source route, and ingest spend in `/v1/usage`. Done means: controller unit tests
and an integration pass in the existing `tests/integration/api/controllers/v1Api.test.ts` style are green;
the full suite and lint are at or better than the bar; the OpenAPI change list below is handed to the
lead; committed on the branch, no push. Live verification (one video plus an `@handle` with
`max_videos=3`, debit equals quote, cited cross-channel query, forced failure credits back) is the
lead's post-deploy checklist, not this phase's gate.

### Assumptions and contract rulings (rulings 1–3 accepted by the lead 2026-10-16, section 11)

- Branch `feat/t1-collections-api` stacked on `feat/t1-ingest-metering @ 8a40ba4`. P4 touches only
  `src/views/**`, one controller log line and tests; P3 touches none of those files.
- **Ruling 1, `collection_token`:** the plan's `POST /v1/transcribe` response includes
  `collection_token`, but `collection_tokens` is created by T3's migration 017. P3 **omits**
  `collection_token` from the T1 response and OpenAPI marks it as added in T3. If the lead wants it
  in T1, that is a new migration and a plan change, not a P3 improvisation.
- **Ruling 2, list filtering:** `GET /v1/channels` today lists every owned channel. P3 filters it to
  `kind='channel'` and `GET /v1/collections` to `kind='collection'`, so a collection never appears as a
  channel. Item getters do not filter by kind: `GET /v1/channels/{id}` keeps working for a collection
  id (contract unchanged), `GET /v1/collections/{id}` returns 404 for a plain channel.
- **Ruling 3, quote without a collection:** `POST /v1/quote` and `POST /v1/transcribe` run before a
  collection exists. P2's `ingestJobService.quote(principal, channel, input)` needs a `Channel`. P3
  makes `channel` optional in `quote` (no "already in collection" dedupe, cache stores `channelId:
  null`) and lets `accept` consume a `channelId: null` cached quote into any collection the principal
  owns. This is a bounded edit to a P2 file; the P2 tests must stay green.
- Flat-fee query: `/v1/collections/{id}/query` charges `queryFee()` ($0.05) once per call and **no
  token multiplier** (lead decision, section 6). `/v1/query` is unchanged.
- `authorizeChannelAccess` does **not** filter by `kind` (verified at `authorization.ts:29`: lookup
  is by id and owner only). P3 adds a test pinning that an `allChannels` key reaches a
  `kind='collection'` channel; no change to the helper.
- `collection_token`, x402, captions and cache are out of scope (T2/T3).

### Files to touch

**New `src/api/controllers/v1/v1CollectionController.ts`**

- `createCollection` (`POST /v1/collections`, scope `write`, body `{title}`): clone of
  `v1WriteController.createChannel` with `kind: 'collection'`, `config.createdVia: 'v1'`, and
  `ensureKnowledgeContext(..., origin: 'collection')`. Same single transaction (channel row, registry
  row, FK, `ApiKeyChannel` allowlist entry when not `allChannels`). 201 `mapCollection(channel, 0)`.
  Name building stays in `collectionName(ref, 'default')` from the resolver.
- `listCollections` (`GET /v1/collections`, scope `read`): `v1ChannelController.listChannels` with
  `where.kind = 'collection'`; same keyset pagination.
- `getCollection` (`GET /v1/collections/{id}`, scope `read`): `authorizeChannelAccess(principal, id,
  'read')`, then 404 unless `kind === 'collection'`.
- `quote` (`POST /v1/quote`, scope `read`, free, no idempotency, no spend pre-gate): body is
  `IngestSourceInput` plus optional `collection_id`; when present, authorize it with `write` (the
  caller is about to ingest there). Returns `ingestJobService.quote(...)` as-is: the `IngestQuote`
  interface in `ingestJobService.ts:85` **is** the wire shape (`quote_id, videos_accepted,
  videos_already_in_collection, videos_rejected, billed_minutes, price_usd_micros, price_usd, lines[],
  rejected[], expires_at`). 200.
- `addSources` (`POST /v1/collections/{id}/sources`, scope `write`): authorize `write`, body
  `AcceptInput` (`url|urls[]|channel_url|channel_urls[]|quote_id, max_videos_per_channel, quality,
  language`), `idempotencyKey = req.header('Idempotency-Key')`, call `ingestJobService.accept`. 202
  `mapJob(job)` (below). 402 comes from the service with `quote_id, price_usd, price_usd_micros,
  billed_minutes` as problem extensions (already implemented at `ingestJobService.ts:443-454`).
- `transcribe` (`POST /v1/transcribe`, scope `write`): body = `addSources` body plus optional
  `title` (default `Transcription <ISO date>`). Create the collection exactly as `createCollection`,
  then `accept`. If `accept` throws after the collection was created, delete the empty collection
  (own transaction) and rethrow, so a 402 leaves nothing behind. 202 `{collection_id, ...mapJob(job)}`;
  no `collection_token` (ruling 1).
- `getJob` (`GET /v1/jobs/{id}`, scope `read`): `ingestJobService.getJob`; null → 404. 200 `mapJob`.
- `queryCollection` (`POST /v1/collections/{id}/query`, scope `query`): authorize `query`, require
  `kind === 'collection'`, validate body like `postQuery` (`question`, `session_id`, `stream`), call
  `v1QueryService.query({..., billing: 'flat'})`. Response shape identical to `/v1/query` plus
  `usage.fee_usd: "0.05"`.

**`src/api/controllers/v1/mappers.ts`**

- `mapCollection(channel, videoCount)` = `mapChannel` plus `kind: 'collection'`.
- `mapJob(job: IngestJob)`: `{job_id, collection_id, status, quality, language, videos: {requested,
  accepted, rejected, completed, failed}, billed_minutes, price_usd, price_usd_micros,
  credited_usd, credited_usd_micros, rejected: job.rejected, error, created_at, updated_at,
  completed_at}` using `microsToUsdString`.

**`src/api/controllers/v1/v1ChannelController.ts`**: `listChannels` adds `where.kind = 'channel'` (ruling 2).

**`src/api/controllers/v1/v1WriteController.ts`**: `validateCreateSourceBody` accepts `url` as an
alternative to `youtube_video_id`; `parseYouTubeUrl(url)` must yield `kind: 'video'`, otherwise 400
with message "channel, handle and playlist URLs are ingested through POST /v1/collections/{id}/sources".
Then the existing `addVideoSource(channel, videoId)` path, unchanged.

**`src/services/v1/v1QueryService.ts`**: `V1QueryParams.billing?: 'tokens' | 'flat'` (default
`'tokens'`). In `'flat'` mode skip `consumeTokensWithMultiplier`; instead `tokenTrackingService.debitUsd`
the `queryFee(loadPricingConfig())` micros with `transactionType: 'consumption'`, `description: 'v1
collection query <channelId>'`, `apiKeyId`, `ingestJobId: null`, inside its own short transaction, then
`recordSpendInRedis(keyId, tokens)`. Insufficient balance after the answer was produced: log and return
the answer (same overshoot policy as today). `usage` gains `fee_usd` in flat mode.

**`src/services/billing/tokenTrackingService.ts`**: `debitUsd` gains an optional
`transactionType: 'ingest' | 'consumption'` (default `'ingest'`) and tolerates `ingestJobId: null`; the
per-job idempotency check applies only when an `ingestJobId` is given. P2 tests stay green.

**`src/services/ingest/ingestJobService.ts`** (ruling 3 only): `quote(principal, channel | null,
input)`; `cacheQuote` stores `channelId: channel?.id ?? null`; `accept` allows a cached quote whose
`channelId` is null to be consumed into any collection owned by `principal.ownerUserId`, and keeps
rejecting a mismatch when the cached `channelId` is non-null.

**`src/api/controllers/v1/v1UsageController.ts`**: add an `ingest` block for the key and window:
`{jobs, billed_minutes, price_usd, credited_usd}` from `IngestJob` aggregates where `apiKeyId =
principal.keyId` and `createdAt` in the window. `tokens_consumed` already includes ingest debits and
refunds (P2 changed `getPeriodConsumption`); state that in the OpenAPI description.

**`src/api/routes/v1Routes.ts`** (order matters: static paths before `:id`):

```ts
router.post('/quote', postQuote);                                              // free, scope read
router.post('/transcribe', v1Idempotency, v1EdgeSpendPreGate, transcribe);
router.get('/collections', listCollections);
router.post('/collections', v1Idempotency, v1EdgeSpendPreGate, createCollection);
router.get('/collections/:collectionId', getCollection);
router.post('/collections/:collectionId/sources', v1Idempotency, v1EdgeSpendPreGate, addSources);
router.post('/collections/:collectionId/query', v1Idempotency, v1EdgeSpendPreGate, queryCollection);
router.get('/jobs/:jobId', getJob);
```

Forward-auth already knows every one of these paths (P2). No APISIX route change: `/v1/*` is one route.

**Tests**

- `tests/unit/api/controllers/v1CollectionController.test.ts` (mock `ingestJobService`,
  `v1QueryService`, models): create → 201 with `kind: 'collection'` and a `knowledge_contexts` row
  with `origin: 'collection'`; list filters by kind both ways; get 404 on a plain channel; quote passes
  the body through and never calls the spend gate; addSources forwards `Idempotency-Key` and maps the
  job; 402 from the service carries the quote extensions; transcribe deletes the empty collection when
  accept throws; getJob 404 on other owner; queryCollection calls with `billing: 'flat'` and 404s on a
  plain channel; **an `allChannels` principal reaches a `kind='collection'` channel through
  `authorizeChannelAccess`**.
- `tests/unit/services/v1/v1QueryService.test.ts` (new or extend if one exists under
  `tests/unit/services`): flat mode debits exactly `queryFee` once and never calls
  `consumeTokensWithMultiplier`; tokens mode unchanged.
- `tests/unit/services/billing/tokenTrackingService.test.ts`: `debitUsd` with `transactionType:
  'consumption'` and null job.
- `tests/unit/services/ingest/ingestJobService.test.ts`: quote with `channel: null`; accept consuming a
  null-channel quote; mismatch still rejected; **and (lead's addition) a null-channel quote consumed into
  a collection that already holds one of the quoted videos charges less than or equal to the quoted
  price** (the already-present video is free at accept, never billed above the quote).
- `tests/integration/api/controllers/v1Api.test.ts`: add the route table (auth, scope, 404 shapes) for
  the eight routes, following the file's existing pattern.
- `tests/unit/api/controllers/v1ForwardAuthController.test.ts`: already covers the paths; no change.

### OpenAPI change list for the lead (`openapi/openapi-v1.yaml`)

1. New tag `Collections`; schemas `Collection` (= `Channel` + `kind: collection`), `IngestSourceInput`,
   `IngestQuote` (fields exactly as `ingestJobService.ts:85-96`), `IngestJob` (fields as `mapJob`),
   `RejectedSource` (`{videoId, reason}` | `{source, reason}`; reasons: `private, live, upcoming, too_long,
   not_found, job_video_cap, job_minute_cap, invalid URL reasons, channel_not_found, too_many_channels`).
2. Paths: `GET/POST /v1/collections`, `GET /v1/collections/{id}`, `POST /v1/collections/{id}/sources`
   (202 `IngestJob`), `POST /v1/collections/{id}/query` (same request/response as `/v1/query`, plus
   `usage.fee_usd`), `POST /v1/quote` (200 `IngestQuote`), `POST /v1/transcribe` (202 `IngestJob` +
   `collection_id`; **no** `collection_token` until T3), `GET /v1/jobs/{id}`.
3. 402 on `/v1/collections`, `/v1/collections/{id}/sources`, `/v1/transcribe`,
   `/v1/collections/{id}/query`: problem+json with extensions `quote_id, price_usd, price_usd_micros,
   billed_minutes`.
4. `POST /v1/channels/{id}/sources`: request accepts `url` (video URL only) as an alternative to
   `youtube_video_id`; channel/handle/playlist URLs → 400.
5. `GET /v1/channels`: description notes it lists `kind=channel` only.
6. `GET /v1/usage`: new `ingest {jobs, billed_minutes, price_usd, credited_usd}` block;
   `tokens_consumed` description notes it includes ingest debits net of refunds.
7. Pricing section: standard $0.10/min, whisper $0.25/min, collection query $0.05 flat with no token
   multiplier; `/v1/query` keeps token metering. Limits: video ≤ 4 h, ≤ 25 videos per channel by
   default (max 200), ≤ 10 channels, ≤ 500 videos, ≤ 3000 minutes per job; quote valid 15 minutes.
8. Idempotency-Key documented on the four write routes.

### Commands

```bash
cd /Users/rgann/source/llmexpert-platform/rag-widget
git checkout -b feat/t1-collections-api feat/t1-ingest-metering   # 8a40ba4
npm test -- tests/unit/api/controllers/v1CollectionController.test.ts tests/unit/services/ingest tests/unit/services/billing tests/integration/api/controllers/v1Api.test.ts
npm test            # 0 failures, same single skipped suite
npm run lint        # 0 errors, no new warnings over 8a40ba4
npm run build       # server tsc clean
git add -A && git commit   # no push
```

No migration, no Docker validation, no ingress or APISIX change.

### Verification (what "done" is)

1. `npm test` 0 failures; the new/extended tests above present and passing, P2's `ingestJobService`
   and `ingestCompletionFlow` suites still green after the ruling-3 edit.
2. `npm run lint` 0 errors; warnings not above the 8a40ba4 count.
3. `grep -rn "cc-" src/api/controllers/v1/` returns nothing; `nameGuardrail.test.ts` green.
4. `git diff feat/t1-ingest-metering --stat` touches only the files listed above plus tests; nothing
   under `src/views/`, no `init.sql`, no migrations, no `kubernetes/`.
5. Route order check: `GET /v1/collections` is registered before `/collections/:collectionId`.
6. Builder reports verbatim test/lint/build summaries and says what was not run; rulings 1–3 are
   applied as written unless the lead changed them in the packet.

### Handoff notes for build-builder

- Start from `createChannel` and `postQuery`; every P3 controller is one of those two with the P2
  service in the middle. Do not re-implement expansion, pricing or budget checks in the controller.
- The 402 body is produced by the service, not the controller; the controller just lets it propagate
  to `problemErrorHandler`.
- `transcribe` cleanup: the collection create and the accept are separate transactions by design
  (accept commits the charge). Delete the empty collection in a `finally`-style path only when accept
  threw; never when it returned a job.
- Flat-fee query: produce the answer first, charge after (same overshoot policy as `/v1/query`); the
  pre-gate already refused empty wallets at the edge.
- If `v1Api.test.ts` boots the app with real middleware, follow its existing mocking of
  `programmaticApiKeyService.verifyKey`; do not add a second harness.

## 11. Lead rulings for P3 (2026-10-16)

1. **`collection_token` on `POST /v1/transcribe`: omit in T1.** `collection_tokens` is T3's migration 017;
   adding a response field later is additive and non-breaking. OpenAPI documents it as "added in T3". The
   plan's T1 bullet is amended to match (sequencing inconsistency inside the plan, not a design change).
2. **Kind filtering: planner's default accepted.** `GET /v1/channels` lists `kind=channel`;
   `GET /v1/collections` lists `kind=collection`. The channel item getter is left untouched (plan: "keep
   `/v1/channels/*` unchanged") and so serves a collection id; the collection item getter 404s a plain
   channel. Documented in OpenAPI.
3. **Quote before a collection exists: accepted** as a bounded P2-file edit (`quote()` takes an optional
   channel; `accept()` may consume a null-channel cached quote into any owned collection). P2's tests stay
   green; the accept-time "already in collection" re-check (P2 deviation 9) still bounds the price. Add one
   test: null-channel quote consumed into a collection that already holds one of the videos charges less,
   never more, than the quote.

## 12. P4 handed to review (2026-10-16)

`feat/t1-developer-keys` @ `a97c8cc` on `8a40ba4`. Frontend only. Builder reports 1111 pass / 0 fail,
lint at baseline, build OK. **Not run:** the manual `npm run dev` walkthrough (needs `.env`, a DB and
Auth0); a jsdom test covers the flow instead. The lead carries "mint a Developer API key in the deployed
dashboard and use it on `/v1/collections`" into the deploy checklist's live checks.

## 13. P4 closed (2026-10-16)

Accepted by intake-lead at `a97c8cc` on `feat/t1-developer-keys` (on P2 `8a40ba4`). Reviewer evidence:
`rag-widget/docs/review/t1-p4/01-review-reviewer.md`. Independent: 1111 pass / 0 fail; lint baseline;
build pass. **Limit of proof:** no authenticated browser or dev-server run by anyone; real key issuance,
revocation and a minted write key reaching the P3 routes are proven only on the deployed system (live
checks). Review artifact committed as `334acb5` (docs only). **P4 head: `334acb5`.** Not pushed, merged or deployed.

## 14. P3 in review (2026-10-16, `feat/t1-collections-api` @ `44a066b` on `8a40ba4`)

Builder: 1153 pass / 0 fail, lint baseline, build OK; one out-of-packet file (`microsToUsdString` moved
to `pricingService.ts`, +7 pure lines, to keep the ingest graph out of every `/v1` path) accepted by the lead.
Reviewer findings (rework): (1) idempotent replay of a persisted job makes `transcribe` create a new empty
collection and return its id with the old `job_id`; (2) `accept` can throw after commit, and `transcribe`
then destroys the charged collection, cascading videos and the job. Fix: replay returns the original
collection; destroy only a collection that was never accepted (pre-commit failure); post-commit work is kept.
- **OpenAPI mirrored by the lead** (commit `e708fbf` on `docs/t1-in-progress`): all 8 change-list items,
  shapes taken from the P3 code at `44a066b` (`mapJob`, `mapCollection`, `IngestQuote`, `IngestQuoteLine`,
  `RejectedSource`, the 402 `quoteBody`, `usage.ingest`, `fee_usd`). Parses; no dangling `$ref`s. Status
  codes and list ordering verified against the controller. Re-check after P3 rework only if a shape changes.
- **P3 rework packet** sent by the reviewer to the builder: cleanup-after-commit (MUST-FIX), wrong replay
  collection (HIGH). Independent 1153 pass / 13 skip, lint baseline, build pass.
- **P3 rework at `c8cd43d`:** accept cannot throw after commit; transcribe deletes its collection only
  when verified empty under a row lock; same-key replays and race losers return the original job and
  collection, loser cleans up its unused collection. New real-controller suite (4 of 5 fail on old code).
  Builder: 1161 pass / 0 fail, lint baseline. No response-shape change (mappers untouched), so OpenAPI stands.

## 15. P3 closed; T1 code complete (2026-10-16)

Accepted by intake-lead at `c8cd43d` on `feat/t1-collections-api` (head `9d81600` with review artifacts).
Reviewer evidence: `rag-widget/docs/review/t1-p3/01-*.md`, `02-rereview-reviewer.md`. Independent: 1161 pass /
13 skip / 0 fail; lint baseline; build pass; repro exit 0. No wire-shape change, OpenAPI stands.

Merge chain (all unpushed): P1 `f4e0a97` → P2 `8a40ba4` → P3 `9d81600`; P4 `334acb5` branches from P2.

## 16. T1 deployed; live-check results (2026-10-17, by intake-lead on the owner's instruction)

Deployed `release/t1` @ `0863726`: `docker build --platform linux/amd64` → image index `sha256:97986273…`,
`k3s-push-image.sh … api-service`; new pod `api-service-bffd67f9f-44b7v` (config digest `…bd6ff8efa50943a`).
Previous image retained on the node as `llmexpert.local/api-service:pre-t1` (`sha256:5fb79049…`) for rollback.
`run-migrations` applied 015 and 016 (`schema_migrations` 03:49:40Z); `\d ingest_jobs` matches the migration.
Health 200; `/v1/channels` without key 401.

Test keys seeded directly for user `42e73aa9` (`t1-live` write/all_channels; `t1-budget` period budget 10),
both deactivated afterwards; plaintexts not stored.

| # | Check | Result | Evidence |
|---|---|---|---|
| 1 | Dashboard key mint on `/settings/account` | pass (owner, 2026-10-17 14:45Z) | key shown once in the UI; `programmatic_api_keys` row `scopes {query,read,write}`, `all_channels=t`, active; `issue` audit row; key authenticates (`GET /v1/usage` 200). Owner to revoke it (pasted in chat) |
| 2 | Quote free + exact | pass | 200, `billed_minutes` = ceil per video, `price_usd` = min × 0.10; wallet 30017 unchanged across 4 quotes |
| 3 | Transcribe 1 video + `@Google` max 3; debit = quote | pass | 202, 4 accepted, 17 min, $1.70; `ingest` row −5380 tokens = ceil(1,700,000/316), job+key set; wallet 30017→24637 |
| 4 | Idempotent replay | pass | same `job_id`/`collection_id`, `X-Idempotency-Replayed: true`, 1 job, 1 collection, 1 debit |
| 5 | Completes only when queryable | pass | `processing` through 1/2/3 of 4 done, `completed` at 03:54:08Z; `GET /jobs` free |
| 6 | Cross-channel collection query | pass | 200, answer cites "Me at the zoo" and a Google video; `fee_usd` "0.05"; `consumption` −159 tokens, no multiplier. Observation: `citations: []` — same on the legacy channel query (pre-existing, not T1) |
| 7 | Forced failure credits back | pass (2026-10-17 14:49Z, owner's key, user `88707cd5`) | age-gated `Tq92D6wQ1mg`: 202, `ingest` −633 tokens ($0.20); transcriptor failed in 6 s ("Sign in to confirm your age"); job `failed`, `credited_usd` 0.20, `refund` +633 on the job, never more than the debit; `/usage` shows price 0.20 / credited 0.20, `tokens_consumed` 0. Observed accepted limitation: debit came from trial tokens, refund landed in paid `token_balance` (trial→paid parity, plan risk list). Earlier attempts `HgzGwKwLmgM` and the 4-video job completed cleanly (no refund) |
| 8 | 402 leaves nothing behind | pass | `t1-budget` key: 402 `application/problem+json` with `price_usd`, `price_usd_micros`, `billed_minutes` (`quote_id` null, no quote supplied); channels/jobs/transactions/wallet counts identical before and after |
| 9 | Usage | pass | `ingest {jobs 2, billed_minutes 21, price_usd 2.10, credited_usd 0.00}`, `queries 2`, `tokens_consumed` 16685 = 5380+1266+159+9880 |
| 10 | Existing surface unchanged | pass | `GET /channels` lists the 2 `kind=channel` rows only; `POST /query` on `cc29b8c3` billed by tokens (1976 actual × 5 = 9880, `openai-gpt4o`) |
| 11 | Logs | pass | no stack traces in 745 lines; one-time warn at the first v1 request: rate limiter failed OPEN while the lazy Redis connection opened (same second); all `v1:rl/spend/quote/idem` keys present afterwards |

Spend during checks: 16685 trial tokens (wallet 30017 → 13332). 2026-10-17: owner authorized merge; `release/t1` fast-forwarded into rag-widget `main` (`0863726`) and pushed
to origin. T1 complete.
