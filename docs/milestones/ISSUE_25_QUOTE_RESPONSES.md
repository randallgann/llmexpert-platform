# Issue #25 — Quote/transcribe responses: silent zero-accept, bare lines, no balance check, unexplained credits

GitHub: randallgann/llmexpert-platform#25. Source: pineywoodsweb agent friction log, confirmed live by the lead 2026-10-20.

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget`. **Branch:** `feat/issue25-quote-responses` off the closed
#26 tip (stack #6 → #8 → #28 → #24 → #26 → #25 → #27, one deploy; owner 2026-10-20).

**Intent.** An agent spending money through the API can tell, from the responses alone, what it is buying, from which
source, whether it can afford it, and why any money came back. Four gaps:

1. **Silent zero-accept (confirmed live).** `POST /v1/quote` with `channel_urls` [@SterlingSky, @GoogleSmallBusiness]
   returns 200, `videos_accepted 0`, `rejected []`. Every input source that yields no usable videos gets a `rejected`
   entry with a reason (`no_eligible_videos`, `channel_not_found`, `youtube_unavailable`, or what the resolver actually
   distinguishes — planner names the set). Whether an all-rejected quote stays 200 or becomes 422: planner proposes,
   keep backward-compatible unless there is a reason not to.
2. **Lines carry only youtubeId.** Each quote line gains `title`, `duration_seconds`, `source` (the input URL it came from)
   and `source_channel_title`, from data the resolver already has (no extra YouTube calls per line if avoidable).
3. **No balance check on quote.** For keyed callers the quote adds `wallet_usd` and `sufficient_funds`. Quote does not
   fail on insufficient funds (transcribe's 402 stays the enforcement point). x402 (keyless) callers: omit both fields.
4. **Credits without a reason.** The job response adds `credits: [{source_id, youtube_id, reason, usd}]` summing to
   `credited_usd`, from the existing refund/credit records (#19 made refunds final-failure only). If the data to build
   it is not stored today, planner says what is missing — escalate before adding a migration.

**Scope:** rag-widget `src/services/v1/v1IngestionService.ts`, `src/services/ingest/ingestJobService.ts`, the URL resolver
it calls, `src/api/controllers/v1/` write/usage controllers + `mappers.ts`, `src/db/models/IngestJob.ts` (read side),
`mcp-shim` quote/job formatting if it reshapes these bodies (planner checks; #28 found the shim forwards verbatim), + tests.
Lead updates `openapi/openapi-v1.yaml` after close. x402 middlewares only if the quote body is built there. Not
chat-copilot, not the transcriptor. Must not touch #27's filter fields (next on the stack).

**Done when:** tests for each of the four; the live repro (two channels with no eligible videos) returns two `rejected`
entries; baseline bar 0 failing / 0 lint errors / no new warnings / tsc 0; mcp-shim tests green if touched.

**Verify slot:** one heavy verify at a time across the rig; ask the lead for the slot.

## 1. Baseline (planner, 2026-10-20 18:40Z; no run from this seat)

Base: the closed #26 tip (stack). Latest recorded root numbers: the lead's #28 close (ISSUE_28 §8): lint 0 / 1168, tsc 0, jest 1974 / 13 / 0;
#24 is shim-only and #26's close will be the true base. Bar: 0 lint errors, no new warnings, tsc 0, 0 failing, no new skips.

## 2. Investigation (planner, read-only)

### 2.1 Gap 1: why the quote is silent
`ingestJobService.expandSources` (`src/services/ingest/ingestJobService.ts:238-327`) adds `{ source, reason }` entries only for an invalid
URL, `too_many_channels`, or a resolver error other than `youtube_unavailable` (`channel_not_found`, `playlist_not_found`). A channel that
resolves but yields nothing produces no entry: `resolveChannel` (`src/services/youtube/urlResolver.ts:313-331`) lists the uploads with
`collectPlaylistIds(..., 'empty')`, which returns `[]` for an empty uploads list **and** for YouTube's 404 on some uploads lists
(`:276-282`). The quote then reads `videos_accepted 0`, `rejected []`: the live repro. Three other ways a source contributes nothing are
also invisible at source level: every listed video rejected per video (those per-video entries do appear, without their source), every
video already taken by an earlier source (first wins, `:283-290`), or every video dropped by the job caps (`:299-316`).
**What the resolver distinguishes:** per video `private | live | upcoming | too_long | not_found` (`:40`); per source the parse reasons
(`InvalidUrlReason`), `channel_not_found`, `playlist_not_found`, `unsupported_kind`; `youtube_unavailable` aborts the whole request as a
503 (kept: a partial expansion would under-quote). Also: `videos_rejected` and the job's `videos.requested/rejected` count **every**
`rejected` entry, source entries included (`:380`, accept `:79-81`), so source entries already inflate a "videos" count today.

### 2.2 Gap 2: lines
`IngestQuoteLine` (`src/services/pricing/pricingService.ts:29-35`) is `{ youtubeId, minutes, usdMicros, free }` and the quote returns it raw.
`ResolvedVideo` (`urlResolver.ts:42-49`) already carries `title`, `durationSeconds`, `sourceChannelTitle` for every accepted video: no
extra YouTube call. The input URL a video came from is not kept: `expandSources` must record it.

### 2.3 Gap 3: balance
`tokenTrackingService.debitUsd` decides affordability as `user.trialTokensRemaining + user.tokenBalance >= usdMicrosToTokens(price)` and
`subscriptionStatus !== 'payment_required'` (`tokenTrackingService.ts:~419-425`); `usdMicrosToTokens` (`costGovernance.ts:63`) rounds up at
`USD_PER_1K_TOKENS`. Quote has the principal: keyed principals carry `ownerUserId`; an x402 principal (`authMode 'x402'`) has none at
quote time (ruling R10). x402's 402 is built from `quote.price_usd_micros`, `videos_accepted`, `billed_minutes`, `quote_id` only
(`x402Payment.ts:212-235`), so additive quote fields do not reach it.

### 2.4 Gap 4: credits — no migration needed
A job is credited in exactly one place: `onVideoTerminal`'s failed branch (`ingestJobService.ts:772-785`), which refunds
`lineMicros = billableMinutes(video.durationSeconds) * round(job.priceUsdMicros / job.billedMinutes)` through `refundIngest`, writing one
`token_transactions` row (`transaction_type 'refund'`, `ingest_job_id`, `description 'ingest-refund:<videoId>'`, `tokenTrackingService.ts:468`)
and adding `lineMicros` to `credited_usd_micros`. Every input to rebuild each credit is stored: the refund rows name the videos, the
video rows hold `durationSeconds`, `youtubeId`, `processingError`, `processingStage`, and the job holds the rate inputs. The reason is
not stored as a code, but the failure text is: `Failed to queue for processing: …` (`accept`, `:178`), `Timed out after N minutes …`
(stale sweep, `staleVideoSweep.ts:131`), import-stage failures (`processingStage` `memory_import` / `generating_embeddings`), and
transcription failures (the worker's error, or the cache's `transcription failed`). **No migration.**

### 2.5 Surfaces
`POST /v1/quote` → `v1CollectionController.postQuote` (`:221-238`) returns the service's quote as is. `GET /v1/jobs/{id}` →
`v1CollectionController.getJob` (`:320-333`) → `mappers.mapJob` (`mappers.ts:53-80`, synchronous). `mapJob` also renders the fresh 202s
(`v1CollectionController.ts:255/288/306/314`, `x402PaidRequest.ts:445`), all with `credited 0` except the idempotent replay at `:288`.
The MCP shim forwards both bodies verbatim (#28 §2): no shim change.

## 3. Decisions (planner)

- **D1 Source-level rejections.** After caps, `expandSources` emits one `{ source, reason }` per expandable source (channel, handle,
  playlist) that contributed **zero** accepted videos, with the first applicable reason:
  `no_videos` (the source listed nothing: empty or 404 uploads list) → `no_eligible_videos` (it listed videos and every one was rejected
  per video; those per-video entries stay too) → `all_duplicates` (every eligible video was already taken by an earlier source) →
  `job_cap` (every eligible video was dropped by the job caps). Existing source reasons are unchanged. `RejectedSource`'s source reasons
  gain these four. When #27 adds a per-video `short` reason, a Shorts-only channel lands in `no_eligible_videos` with no further change.
  Explicit video URLs keep their per-video entries only.
- **D2 Counts.** `videos_rejected`, and at accept `videosRequested` / `videosRejected`, count **per-video** entries only
  (`'videoId' in r`); source entries live only in `rejected[]`. Today's counts treat an invalid URL as a rejected video; that is a
  miscount and the new entries would make it worse ("2 videos rejected" for two empty channels). Existing tests asserting counts with
  source entries change accordingly; the builder names them.
- **D3 Status code.** An all-rejected quote stays **200** with `videos_accepted 0` and the reasons (backward-compatible; the reasons now
  explain it). Unchanged: x402's own 400 "Nothing to transcribe" (`x402Payment.ts:222`) and accept's immediate `failed` job.
- **D4 Lines.** `expandSources` returns each accepted video with `source` (the input string exactly as sent, first source wins;
  explicit URLs too). The quote's lines gain `title`, `duration_seconds`, `source`, `source_channel_title` (snake_case, the packet's
  names; the existing `youtubeId / minutes / usdMicros / free` keys stay as they are for compatibility). The cached quote stores the
  same videos (the extra string is harmless to accept).
- **D5 Wallet (keyed only).** In `quote()`, when `principal.authMode !== 'x402'` and `ownerUserId` is set: one `User.findByPk(ownerUserId,
  { attributes: ['tokenBalance','trialTokensRemaining','subscriptionStatus'] })`; `wallet_usd` = `microsToUsdString` of the available
  tokens converted at `USD_PER_1K_TOKENS` (floor), `sufficient_funds` = exactly `debitUsd`'s rule against `usdMicrosToTokens(price_usd_micros)`.
  x402: both fields omitted. A lookup failure omits both (logged), never fails the quote. Stated limit: a per-key monthly spend cap is a
  separate 402 at transcribe (`checkIngestBudget`) and is not reflected in `sufficient_funds`.
- **D6 Credits.** Factor the refund line into one helper `refundLineMicros(job, durationSeconds)` used by `onVideoTerminal` and the new
  `ingestJobService.jobCredits(job)`, so the sum always equals `credited_usd_micros`. `jobCredits`: `credited 0` → `[]` with no query;
  else the job's refund rows → video ids from the description → one `Video.findAll` → items
  `{ source_id: video.id, youtube_id, reason, detail, usd, usd_micros }`, `reason` by the first match of: error starts
  `Failed to queue for processing` → `queue_failed`; starts `Timed out after` → `timed_out`; stage `memory_import` or
  `generating_embeddings` → `import_failed`; else `transcription_failed`. `detail` = the stored error, cut to 200 characters. A refund
  row whose video row is gone (x402 retention deletes collections) → `{ source_id, youtube_id: null, reason: 'unknown', usd: null }` and a
  warn log; the sum check then cannot hold and the test documents that case.
- **D7 Job body.** `mapJob(job, credits = [])` always emits `credits`. `getJob` and the idempotent replay (`:288`) call `jobCredits` first;
  the fresh 202s keep the default (their `credited` is 0), so `x402PaidRequest.ts` is not edited.
- No ruling needed. Single phase; the builder may commit gaps 1–3 (quote) and gap 4 (job) as two commits on the one branch.

## 4. Phase P1 — builder

Branch `feat/issue25-quote-responses` off the closed #26 tip. Files: `src/services/ingest/ingestJobService.ts`, `src/api/controllers/v1/mappers.ts`,
`src/api/controllers/v1/v1CollectionController.ts` (`getJob`, the replay at `:288`), and tests
(`tests/unit/services/ingest/ingestJobService.test.ts`, `tests/unit/api/controllers/v1CollectionController.test.ts`, the integration
`v1Api`/`v1WriteApi` tests where counts change). Not the resolver, pricing types beyond adding fields, x402 middlewares, the shim,
chat-copilot, the transcriptor; no `exclude_shorts` or `short` (that is #27).
1. D1–D7.
2. Tests:
   - expandSources: a handle whose uploads list is empty (and one answering 404) → `{ source, reason: 'no_videos' }`; a channel whose every
     video is `private`/`too_long` → per-video entries plus `{ source, reason: 'no_eligible_videos' }`; a channel fully duplicated by an
     earlier explicit URL → `all_duplicates`; a channel wholly cut by the video cap → `job_cap`; a channel with ≥ 1 accepted video → no
     source entry; the live repro (two channels, nothing eligible) → two source entries, 200, `videos_accepted 0`, `videos_rejected 0`;
   - counts: `videos_rejected` and the accepted job's `videosRequested/videosRejected` count per-video entries only;
   - lines: `title`, `duration_seconds`, `source` (as sent; first source wins on a duplicate), `source_channel_title`;
   - wallet: keyed quote with enough → `wallet_usd`, `sufficient_funds true`; too little → `false`, still 200; `payment_required`
     subscription → `false`; x402 principal → neither field and no `User` read; user read throws → neither field, 200;
   - credits: job with `credited 0` → `credits: []` and no query; two failed videos (one `Failed to queue…`, one `Timed out after…`) →
     two items with `queue_failed` / `timed_out`, `usd_micros` summing to `credited_usd_micros`; an import-stage failure → `import_failed`;
     a refund whose video row is gone → the `unknown` item; `GET /v1/jobs/{id}` returns them; a fresh 202 shows `credits: []`;
   - `onVideoTerminal` refund amounts unchanged after the `refundLineMicros` refactor (existing flow tests pass untouched).
3. Verify (slot from the lead): `npm run lint`, `npx tsc --noEmit`, `npx jest --maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`.
   Bar: §1.
4. Handoff: head, numbers, every count assertion changed (D2), anything contradicting §2.

Contract (lead, after close): `rejected[]` source reasons, line fields, `wallet_usd` / `sufficient_funds` (keyed only), `credits[]`,
and the `videos_rejected` meaning. Live (lead): the repro (`channel_urls` [@SterlingSky, @GoogleSmallBusiness]) returns two source
entries with reasons; a keyed quote shows the wallet; a job with a refund shows its credit.

## 5. Not verified by the planner
- Nothing run. Whether @SterlingSky / @GoogleSmallBusiness hit `no_videos` (empty or 404 uploads) or `no_eligible_videos` live is not
  known from here; both are covered.
- The reason mapping in D6 reads failure text, which is a convention, not a stored code; a future failure message outside the four
  patterns falls to `transcription_failed` with its `detail`.

## 6. Builder question on D5's rate; planner ruling R1 (2026-10-20 19:25Z)

`USD_PER_1K_TOKENS` is module-private in `src/services/programmaticApiKey/costGovernance.ts:36` (read from `V1_USD_PER_1K_TOKENS`,
default 0.316); only `tokensToUsd` (rounds to 0.001 USD) and `usdMicrosToTokens` (ceil) are exported. Verified by the planner.

**R1: option (a).** Widen scope by that one file: add an exported pure helper beside its inverse,
`tokensToUsdMicros(tokens) = Math.floor(tokens * USD_PER_1K_TOKENS * 1000)` (0 for `tokens <= 0`), with a unit test that pins it against
`usdMicrosToTokens` (a round trip never over-reports the wallet). Rejected: (b) re-reading the env in `ingestJobService` duplicates the
constant and can drift; (c) `tokensToUsd`'s 0.001 rounding can round a balance up, so `wallet_usd` could read above what the debit rule
accepts. Nothing else in `costGovernance.ts` changes.

## 7. P1 handed to review; builder flag ruled (planner, 2026-10-20 19:35Z)

Builder report 17:57Z: rag-widget `feat/issue25-quote-responses` @ e66ed8b (off the closed #26 tip 1eeb0da, unpushed); tsc 0; lint 0 / 1168;
jest 2024 / 13 / 0 (+29). Three existing assertions changed: two `expandSources` rejected lists gain the new source entries, and one
`addSources` `toEqual` gains `credits: []`; no numeric count assertion changed (D2 altered no existing count).

Verified by the planner (read-only): one commit; seven files, all in scope including R1's `costGovernance.ts`; no `exclude_shorts` or `short`
(#27 untouched); `EmptySourceReason` = `no_videos | no_eligible_videos | all_duplicates | job_cap` assigned per D1; `videos_rejected` counts
`'videoId' in r` entries only (D2); `wallet()` returns both fields with `tokensToUsdMicros` and `debitUsd`'s rule (D5); `refundLineMicros`
shared by `onVideoTerminal` and `jobCredits`, reasons per D6; `getJob` and the transcribe replay pass `jobCredits`.

**R2 (planner), the builder's flag:** `addSources` (`v1CollectionController.ts:255`) renders `mapJob(job)` with no credits, but `accept` can
return a **prior** job there on an idempotent replay, so a replayed job with refunds would show `credits: []` beside a non-zero
`credited_usd`. §4 named only the transcribe replay; that was a planner omission. Fix: `mapJob(job, await ingestJobService.jobCredits(job))`
at `:255` (no query when `credited` is 0), plus one test: an `addSources` replay of a job with a refund returns the credit. The other two
fresh 202s (`:306`, `:314`) always render a job created by that request, so they stay as they are. One follow-up commit on the same
branch; the reviewer reviews it with e66ed8b.

## 8. R3 (lead ruling from the reviewer's finding; recorded by the planner, 2026-10-20 19:40Z)

**Finding (reviewer):** `jobCredits` derives each reason from the video row's **current** state. Under the #19 R1 late-success rule a
video that was finally failed and refunded can later complete: the refund stays, the row becomes `completed` and its error state is
cleared, so D6's mapping would misreport that credit (typically as `transcription_failed` with an empty detail).

**R3:** when the credited video's `processingStatus` is `completed`, the credit's `reason` is `completed_after_refund` and `detail` is
`null`. Its `usd` / `usd_micros` stay as computed (the refund was paid and stays), so the credits still sum to `credited_usd_micros`.
`jobCredits`' `Video.findAll` reads `processingStatus` for this. No migration, no change to refund rows. Same follow-up commit as R2,
with one test: a refunded video later marked `completed` yields `completed_after_refund`, `detail: null`, and the sum still holds.
`JobCredit.reason` gains `completed_after_refund`.

**Contract note (lead's text for the OpenAPI update):** credit reasons are derived from the video's current state, not stored at refund
time.

**R3, second D6 finding (lead, recorded by the planner):** D6's `timed_out` rule matched only the 180-minute sweep text (`Timed out after …`,
`staleVideoSweep.ts:131`). #8 added a second sweep text, `Transcribed but not imported within N minutes` (`:125`), which D6 would have
labelled `transcription_failed`: a planner miss, since #8's own plan introduced it. Rule: `staleVideoSweep.ts` exports both message
prefixes as constants (`STALE_IMPORT_MESSAGE_PREFIX = 'Transcribed but not imported within'`, `STALE_PROCESSING_MESSAGE_PREFIX = 'Timed
out after'`) and builds its messages from them, with no behaviour change; `creditReason` maps a `processingError` starting with either to
`timed_out`, importing the constants instead of duplicating literals. One test per text. `staleVideoSweep.ts` joins scope for those exports
only.

**R2 extended (lead: "any path returning a job renders its credits").** Evidence for the extension: `accept` returns the job **re-read
after** its post-commit queueing step (`return (await IngestJob.findByPk(job.id)) || job`), and a video that fails to queue is refunded
inside that step (`onVideoTerminal(videoId, 'failed', 'Failed to queue for processing: …')`). So a job created by the very request can
come back with `credited_usd > 0`, and my R2 statement that `:306` and `:314` "always render a job created by that request" with nothing
credited was wrong. Every `mapJob` call in `v1CollectionController.ts` passes `await ingestJobService.jobCredits(job)`: `:255` (done at
63f9865), `:306` (the lost-race replay) and `:314` (fresh transcribe). Zero cost when nothing was credited.

**R2, x402 202 (lead ruling, recorded by the planner):** the x402 202 (`src/api/middlewares/x402PaidRequest.ts:445`, `mapJob(job)`)
renders the same re-read job, so a paid keyless job with a queue failure would show `credits: []` beside a non-zero `credited_usd`.
**Scope widened by that one line:** it renders `mapJob(job, await ingestJobService.jobCredits(job))` like every other job-returning path,
plus one test (a paid transcribe whose video fails to queue returns the credit); nothing else in `x402PaidRequest.ts` changes. Same commit.

All of R3 and the R2 extension go in **one** commit on top of 63f9865; the reviewer reviews e66ed8b..tip.

## 9. Combined follow-up 8db4ac8; planner ruling R4 (2026-10-20 19:55Z)

Builder report 18:00Z: rag-widget `feat/issue25-quote-responses` @ 8db4ac8 on 63f9865: R2 at `:306`, `:314` and the x402 202, R3's
`completed_after_refund`, both sweep prefixes exported. Builder's quick run: six suites 237 / 237, eslint clean on the touched files; no
tsc or full jest from the builder for this commit (the reviewer's run is the gate). Verified by the planner (read-only): seven files, all in
the ruled scope; every `mapJob` in `v1CollectionController.ts` passes `jobCredits` (`:257`, `:290`, `:308`, `:317`, `:332`); the x402 202
(`x402PaidRequest.ts:448`) uses `jobCredits(job).catch(() => [])`, tested; `staleVideoSweep.ts` builds both messages from the exported
prefixes with identical text; `jobCredits` reads `processingStatus` and imports the prefixes.

**R4 (planner): the keyed 202s degrade the same way.** The builder's x402 guard is right: once money has moved, a credits read error must
not turn the response into an error. The same holds for the keyed paths, which also return committed, charged work: a credits read error at
`:257` (addSources), `:290` (transcribe replay), `:308` (lost race) or `:317` (fresh transcribe) currently goes to `next(error)` and
answers 500, and a client retrying without an Idempotency-Key would be charged twice. That is exactly what `accept`'s post-commit rule
forbids ("Nothing below may throw: a caller seeing an error would treat committed, charged work as rejected"). Rule: those four use
`jobCredits(job).catch(…)` returning `[]` with one `logger.warn` naming the job id; `getJob` (`:332`, a read, safe to retry) keeps the error.
The x402 path's catch gains the same warn log. One test: a credits read error on a keyed transcribe still returns 202 with `credits: []`.
One more commit on 8db4ac8.

## 10. Reviewer red run at 8db4ac8 (lead ruling, recorded by the planner, 2026-10-20 20:05Z)

The reviewer's full jest run at 8db4ac8 failed twice. Both are fixed in the same follow-up commit as R4.
1. **`tests/integration/api/controllers/v1Api.test.ts`, addSources → 500.** The test's `ingestJobService` mock (`:238-…`) has no
   `jobCredits`, which every job-returning path now calls (R2). A real gap from 8db4ac8: the builder ran only six suites. Fix: add
   `jobCredits` to the mock, resolving `[]` by default. (R4's guard would also have hidden this as `credits: []` on the 202 paths; the mock
   fix keeps the test honest.)
2. **`tests/unit/services/encryption/apiKeyEncryptionService.test.ts:171`, pre-existing and intermittent, about 1 in 256.** The
   tamper step sets the ciphertext's first byte to `ff` (`parts[2] = 'ff' + parts[2].substring(2)`); when the random ciphertext already
   starts with `ff`, nothing changes, decryption succeeds and the `toThrow` assertion fails. Verified by the planner by reading the test.
   **Scope widened to that test file only:** flip the byte instead (XOR the first byte with `0xff`), so the data always changes. No source
   change. This is a fixture bug, not a flake in the product: recorded so it is not mistaken for one.

Builder, after the reviewer releases the checkout: commit R4 with both fixes, then run the touched suites, the `v1Api` integration suite
and `tsc --noEmit` (slot from the lead), and report the numbers; the reviewer then re-runs the full suite on the new tip.

## 11. R4 follow-up e43d507 verified; planner ruling R5 (2026-10-20 20:15Z)

Builder report 18:02Z: rag-widget `feat/issue25-quote-responses` @ e43d507 on 8db4ac8; six suites 290 / 290 including the `v1Api`
integration suite and the encryption suite; tsc 0; eslint clean on the changed files. Verified by the planner (read-only): the keyed 202s
route through one helper, `creditsOrNone(job)` (`v1CollectionController.ts:240-252`): it returns `[]` and logs a warn with the job id when
`jobCredits` throws; `GET /v1/jobs/{id}` (`:346`) still calls `jobCredits` directly and keeps the error (R4). The x402 202 logs the same
warn. The `v1Api` mock gains `jobCredits` resolving `[]`. The tamper test now XORs the first ciphertext byte with `0xff` (§10).

**R5 (planner): restore the encryption test's line endings.** `tests/unit/services/encryption/apiKeyEncryptionService.test.ts` was CRLF
(345 of 345 lines at 8db4ac8) and e43d507 rewrote it as LF: the diff shows 346 lines changed where the real change is +4 / −2
(`git diff --ignore-cr-at-eol`). This repo keeps several CRLF files and scripted edits must preserve their endings; a whole-file conversion
buries the one fix in noise for review and blame. Fix: one commit on e43d507 that converts that file back to CRLF, so `git diff 8db4ac8..tip`
on it shows only the +4 / −2 change. Check with `grep -c $'\r'` (345 expected, plus the two added lines, so 347). No other file is affected
(the three other touched files were LF before and after). Not a behaviour change; no test re-run beyond that one suite is needed.

**R5 done and review cleared (planner record, 2026-10-20 20:25Z).** R5 at 0b9d4ad on e43d507 touches only the encryption test: 347 carriage
returns, and its diff from 8db4ac8 is +4 / −2 (verified). Reviewer artifacts committed docs-only by the builder at e5f9d88 on 0b9d4ad
(`docs/review/issue-25-p1/01-*`: the red run at 8db4ac8, 2032 / 13 / 2 failed, and an independent four-case credit fixture;
`02-*`: the re-review). **Re-review: cleared at e43d507**: lint 0 / 1168, tsc 0, jest 2035 passed / 13 skipped / 0 failed; both earlier
failures fixed rather than waived; every keyed 202 through `creditsOrNone`, `GET` keeps the error, the x402 warn carries no payment header
or nonce. Reviewer's stated limits: credit reasons describe the current video state; a deleted video yields an `unknown` item with no amount,
so credits cannot sum in that case; no live Postgres, YouTube, wallet or refunded-job check. The reviewer's result stands for the
line-ending-only 0b9d4ad (lead, 18:03Z); the lead's close run is on the tip. Code head 0b9d4ad, branch tip e5f9d88.

## 12. P1 closed (lead, 2026-10-20)

Lead's independent run at rag-widget tip e5f9d88 (code head 0b9d4ad; 0b9d4ad..e5f9d88 is the nine review files only):
`npm run lint` 0 errors / 1168 warnings (baseline), `tsc --noEmit` 0, `jest --maxWorkers=2` 2035 passed / 13 skipped /
0 failed (119 suites passed, 1 skipped), +40 over 1995. Reviewer re-review cleared at e43d507 (first run at 8db4ac8 was
red, 2 failures, both fixed: v1Api integration mock; pre-existing 1/256 encryption tamper fixture, fixed by ruling).
Diff 1eeb0da..0b9d4ad: 12 files, +623/-38. **#25 P1 closed at 0b9d4ad** (tip e5f9d88), unpushed, undeployed; ships
with the stack.

Contract notes for the lead's openapi update: `videos_rejected` counts videos only (source-level entries
`no_videos`/`no_eligible_videos`/`all_duplicates`/`job_cap` are separate); an all-rejected quote stays 200;
`wallet_usd`/`sufficient_funds` for keyed callers only, wallet balance only (ignores the per-key monthly cap); job
`credits[]` reasons are derived from current video state (`queue_failed`, `timed_out`, `import_failed`,
`transcription_failed`, `completed_after_refund`); a deleted video gives an `unknown` item with no amount; if the
credits read fails on a 202, `credits` is `[]` and a warning is logged (GET still errors).
Live check after deploy: the zero-accept repro (@SterlingSky, @GoogleSmallBusiness) returns two source `rejected` entries.
