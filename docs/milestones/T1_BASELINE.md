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
