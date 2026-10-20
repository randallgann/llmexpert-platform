# Issue #8 — a job whose import never runs stays processing forever (rag-widget only)

Packet lead → planner, 2026-10-20 13:50Z. GitHub randallgann/llmexpert-platform#8. Repo: rag-widget, **branch off
`feat/issue6-ws-owner-scoping` @ `b0c3fda`** (owner: ship #6 and #8 in one api-service deploy; #6 is cleared and unpushed).
Scope: the ingest job lifecycle in rag-widget (`src/services/ingest/`, the processing subscriber, the memory-import completion path,
a sweep scheduler if one is needed) + tests. Not the transcriptor, not chat-copilot. A migration only if the planner proves one is
needed (escalate first). Hard stops per CLAUDE.local.md; host resource rule (slots from the lead).

## 0. Intent (lead)
Observed in T1-P2: when transcription succeeds but the memory import into chat-copilot never runs (lost message, import service
down), the video and its job stay `processing` with no timeout. Done when: a video stuck past a configurable window (env, default
planner's call with reasoning, e.g. 30 min after its last status change) is moved to a **final** failure through the same path #19
uses (so the refund is the existing idempotent `onVideoTerminal` refund, once), the job then reaches its terminal status
(`partial`/`failed`/`completed` per the existing recount), a successful import that arrives later follows the #19 R1 rule (keep
completed, keep refund, warn); the sweep runs in api-service only once per interval even with more than one replica (planner states
how: advisory lock or a single scheduler), it never touches a video whose transcription is still in progress (only "transcribed, not
imported" or "no progress at all past the window" — planner defines the predicate from the columns), and tests cover: stuck video
swept and refunded once, in-progress video untouched, late import after sweep, two sweeps concurrently.
Deploy = the same api-service image as #6 (one cycle); live: none forced, observe the sweep log line and the existing stuck rows (if
any) after deploy.

## 1. Baseline (planner, 2026-10-20 14:45Z; recorded numbers reused, no run from this seat)

Base: rag-widget `feat/issue6-ws-owner-scoping` @ b0c3fda (local, unpushed; docs-only on the #6 code head 953d3dc). The lead's run at
953d3dc (ISSUE_6 §9): lint 0 / 1168, tsc 0, jest 1936 passed / 13 skipped / 0 failed. Bar: 0 / no new warnings / 0 failing.

## 2. Investigation (planner, read-only)

### 2.1 Premise correction: a sweep already exists
`src/services/transcription/staleVideoSweep.ts` (T2-P3) is a `setInterval` singleton started in `app.ts:526`, every
`STALE_SWEEP_INTERVAL_MINUTES` (10). Bucket 1 (`:81-112`) fails any `processingStatus = 'processing'` row whose `processingLastUpdated`
(or `updatedAt` when null) is older than `STALE_VIDEO_TIMEOUT_MINUTES` (180), through a guarded write (`where processingStatus =
'processing'`) and then `ingestJobService.onVideoTerminal(id, 'failed')` + `transcriptCacheService.onVideoTerminal`: exactly the #19
path, so the refund is already the idempotent one. Bucket 2 handles orphaned cache waiters. The issue was observed in T1-P2, before
this sweep shipped; today a transcribed-but-never-imported video does get failed, after 3 hours. What #8 still needs:
1. **Window.** 180 min is right for a transcription that stopped reporting (dead worker) but far too long for "transcribed, not
   imported": the import is one HTTP call to chat-copilot (seconds to a few minutes), and the worker's own retries are over by then.
2. **Predicate.** Bucket 1 is time-only. A shorter window must be stage-restricted so a transcription still reporting progress is
   never touched.
3. **Single run across replicas.** The `running` flag (`:39,59`) is per process. api-service runs 1 replica today (`kubernetes/base`
   replicas 1; the k3s overlay patches only apisix/mcp-shim), so nothing is wrong live, but the packet asks for a guarantee.
4. **Late import after a sweep.** `transcriptMemoryService.updateVideoStatus` (`:1349-1390`) writes `Video.update(..., { where: { id } })`
   with **no guard** for its `processing` writes (`memory_import` 90 %, `generating_embeddings` 95 %, `:735`, `:776`) and its `completed`
   write (`:783`). After a sweep has failed and refunded a video, a late import first flips it back to `processing` (the #19 R2 class,
   unguarded on this path) and then to `completed` with no R1 warning (the warning lives only in the subscriber).

### 2.2 The columns
`videos.processing_status` (`pending|processing|completed|failed`), `processing_stage` (free text), `processing_last_updated`,
`updated_at`. Stages written on the video path: by the subscriber from the worker's `current_stage` (`download`, `captions`,
`transcription`, `chunking`, `uploading`, `processing`, `finalizing`, `cleanup`, `error`, `retrying`) and `transcription_completed`
(the stored form of the worker's `completed`, `videoProcStatusSubscriber.ts:517`); by the import path `memory_import`,
`generating_embeddings`, `completed`; by the cache path `awaiting_import` and `waiting_cache`. No new column is needed: **no migration**.

## 3. Decisions (planner)

- **D1 Predicate, two sub-buckets inside bucket 1.**
  - **1a "transcribed, not imported":** `processingStatus = 'processing'` AND `processingStage IN ('transcription_completed',
    'memory_import', 'generating_embeddings')` AND last update older than `STALE_IMPORT_TIMEOUT_MINUTES` (**default 30**). Reasoning:
    the import normally completes in minutes; 30 min absorbs a chat-copilot restart or a Pub/Sub redelivery; with the 10-minute interval
    the worst-case detection is 40 min. These three stages are written only after transcription has finished, so an in-flight
    transcription can never match 1a.
  - **1b "no progress at all":** today's rule unchanged: any `processing` row silent for `STALE_VIDEO_TIMEOUT_MINUTES` (180). A live
    transcription keeps `processingLastUpdated` moving with every progress message, so 1b only catches a worker that died.
  - `awaiting_import` (cache fan-out queue) is **not** in 1a unless the builder confirms `cacheImportWorker`'s own retry budget ends
    inside 30 min; if it does, add it and say so in the handoff; if not, leave it to 1b. Bucket 2 is unchanged.
- **D2 Single run across replicas: a Postgres advisory lock.** `runOnce` opens a transaction and runs
  `SELECT pg_try_advisory_xact_lock(7210019) AS locked` (a fixed key for this sweep); `false` → debug log "another instance holds the
  sweep lock", return zero counts; `true` → the run proceeds inside that transaction's lifetime (the row writes keep using the models as
  today; the transaction only holds the lock) and the lock releases at commit. Keep the in-process `running` flag. No new infra.
- **D3 Late import after a sweep (the memory-import path).** In `updateVideoStatus`: a `processing` write uses the terminal guard
  `processingStatus NOT IN ('completed','failed')` (the #19 R2 rule); when no row matches, log and skip the hooks and the broadcast.
  A `completed` write first reads the row's current status; if it is `failed`, log the #19 R1 warning (video id, ingest job id,
  "refund stays"), then write `completed` under `<> 'completed'` and let the existing recount run (R1 default: keep completed, keep
  the refund). A `failed` write keeps `<> 'completed'`.
- **D4 Sweep log line.** One `logger.info('Stale video sweep', counts)` already exists when anything happened; add `importStale` to
  `SweepCounts` so 1a is visible separately in that line (the live check).
- No ruling needed. Single phase, single commit.

## 4. Phase P1 — builder
Branch `feat/issue8-stale-import-sweep` off `feat/issue6-ws-owner-scoping` @ b0c3fda (local; `git branch --show-current` before each
commit; the checkout sits on the #6 branch). Files: `src/services/transcription/staleVideoSweep.ts`,
`src/services/transcription/transcriptMemoryService.ts` (`updateVideoStatus` only), their tests
(`tests/unit/services/transcription/staleVideoSweep.test.ts`, `transcriptMemoryService.test.ts`) and
`tests/unit/services/ingest/ingestCompletionFlow.test.ts`. No model, migration, route or view change.
1. `staleVideoSweep.ts`: D1 (1a query + the existing 1b query, both capped by `STALE_SWEEP_BATCH`, both through the same guarded fail +
   hooks loop with a message naming the window that fired), D2 (lock), D4 (`importStale` count). `minutes()` already parses env.
2. `transcriptMemoryService.updateVideoStatus`: D3.
3. Tests (sweep): a `transcription_completed` row last updated 31 min ago → failed via the guarded write, `onVideoTerminal(id,'failed')`
   once, `importStale 1`; the same row at 20 min → untouched; a `transcription` stage row updated 40 min ago → untouched; a
   `transcription` row silent 181 min → failed by 1b; `STALE_IMPORT_TIMEOUT_MINUTES` honoured; lock returns `false` → zero counts and no
   `Video.findAll` ("two sweeps concurrently"); lock `true` → run as today. Mock `sequelize.transaction`/`query` as the file's other
   tests mock models.
   Tests (memory service): `processing` write on a `failed` row → 0 affected, no hook, no broadcast; `completed` on a `failed` row →
   warning with both ids, write proceeds, `onVideoTerminal(id,'completed')` called.
   Tests (flow): swept video → one refund, job `failed`; then the late import → job `completed`, `videosFailed 0`, refund row kept,
   `creditedUsdMicros` unchanged.
4. Verify (slot from the lead): `npm run lint`, `npx jest --maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`. Bar: §1.
5. Handoff: head, numbers, the `awaiting_import` decision with its evidence, anything contradicting §2.

Deploy (lead, owner's word): the one api-service image carrying #6 and #8 (the #8 branch contains #6). Env: none required
(`STALE_IMPORT_TIMEOUT_MINUTES` optional, default 30). Live: the sweep log line within 10 min of rollout; before it, list candidates
with `SELECT id, processing_stage, processing_last_updated FROM videos WHERE processing_status = 'processing' AND processing_stage IN
('transcription_completed','memory_import','generating_embeddings') AND coalesce(processing_last_updated, updated_at) < now() - interval
'30 minutes'`, then confirm each is `failed` with one `ingest-refund:<id>` row after the first run.

## 5. Not verified by the planner
- Nothing run; baseline is the lead's at 953d3dc.
- The stage list in §2.2 is from grep of the writers at b0c3fda; `pg_try_advisory_xact_lock` behaviour is Postgres-documented, not run here.
- Whether any stuck rows exist live today is the lead's live check.

## 6. Lead ruling (2026-10-20 14:40Z)

**R1: builder's recommendation accepted — `cache_import` stays out of the 30-minute bucket.** A row in `cache_import` may be waiting in
the cache-import queue (concurrency 2) behind a large fan-out, and the 2026-10-19 batch fanned out ~300 videos at once; a 30-minute
cut there would fail and refund videos that were about to import, which is the very double outcome #19 removed. It stays under the
180-minute catch-all, and once its import starts it moves to `memory_import`, which the 30-minute bucket covers. `awaiting_import` is a
ContentSource stage, never written to `videos`: drop it from the plan's list (planner erratum). Builder proceeds with D1–D4.

## 7. Builder question on the cache-path stage; planner ruling R1 (2026-10-20 15:00Z)

**Erratum to §2.2 / D1 (planner):** `awaiting_import` is a ContentSource stage (`urlContentProcessor.ts:379`) and is never written to
`videos`; the cache-path stage on `videos` is `cache_import` (`transcriptCacheService.ts:60`, set at fan-out with
`processingLastUpdated = now`), which becomes `memory_import` once the cache-import job starts. My stage list named the wrong stage.

Builder's evidence, verified: once a cache-import job starts, its retries end within seconds (`CACHE_IMPORT_ATTEMPTS` 3, exponential
backoff from 5 s) and then `handleCacheImportFailure` fails and refunds; but the time a row waits in the queue *before* its first
attempt is unbounded (`CACHE_IMPORT_CONCURRENCY` 2 behind a large fan-out, or Redis down), so a 30-minute cut on `cache_import` could
fail videos that are about to import.

**R1 (planner): `cache_import` stays out of 1a.** 1a is exactly the three stages in D1 (`transcription_completed`, `memory_import`,
`generating_embeddings`); the 180-minute 1b keeps covering a `cache_import` row that never starts, and a started one reaches
`memory_import`, which 1a covers. The lead may veto; built unless vetoed.

## 8. R2: the captions path never writes `transcription_completed` (builder finding; ruling recorded by the planner, lead agreed in chat, 2026-10-20 15:10Z)

**Erratum to §2.2 / D1 (planner):** `transcription_completed` is published only by the Whisper path (`cloud-vm-processor.py:1744-1746`).
The captions path, the default for `quality=standard` when captions exist and therefore the common case, publishes
`processing/'captions'` at 50 % (fetching, `:1430-1432`), then `processing/'captions'` at 90 % after the transcript is written and
uploaded (`:1442-1444`), then the completion result (`:1449`). So a captioned video whose import never runs sits at stage `captions`
and 1a as written missed it; only 1b (180 min) caught it. Verified by the planner on transcriptor `origin/main`.

**R2 (option a):** 1a also matches `{ processingStage: 'captions', processingProgress >= 90 }`; the stored `processingProgress`
(`videoProcStatusSubscriber.ts:251/267/336`) carries the worker's percent. The 90 % captions row exists only after the transcript is
persisted, immediately before the completion, so it means "transcribed, not imported" exactly as `transcription_completed` does. A
`captions` row below 90 (a fetch in flight) stays in 1b. Tests: `captions` 90 % at 31 min → 1a fails it; `captions` 50 % at 40 min →
untouched. Also recorded: the flow test now drives the real `processing/transcription_completed` message rather than a transcriptor
`completed` progress message the worker never sends (test-only). Builder proceeds; slot was held during the question.

## 9. P1 handed to review (planner record, 2026-10-20 15:20Z)

Builder report 14:39Z: rag-widget `feat/issue8-stale-import-sweep` @ d7a943a (on the #6 tip b0c3fda, unpushed); tsc 0; lint 0 / 1168;
jest 1964 passed / 13 skipped / 0 failed (+28). R1 and R2 applied. Builder's addition: the sweep's failure write is guarded by its
whole predicate (stage/progress/cutoff), not only `processingStatus = 'processing'`, for 1a and 1b alike: narrower than the plan,
strictly safer (a row that moved on between the select and the update is left alone). Builder's stated gap: the advisory lock and the
SQL for the nested `Op.and`/`Op.or` were not run against a real Postgres (unit tests mock the models). Slot released.

Verified by the planner (read-only on d7a943a): one commit on b0c3fda; five files, all in scope (`staleVideoSweep.ts`,
`transcriptMemoryService.ts`, their two tests, `ingestCompletionFlow.test.ts`); 1a = `IMPORT_STAGES` (`transcription_completed`,
`memory_import`, `generating_embeddings`) or `captions` with `processingProgress >= 90`, window `STALE_IMPORT_TIMEOUT_MINUTES`
default 30, `cache_import` excluded (R1, R2); `runOnce` wraps the run in `sequelize.transaction` and takes
`pg_try_advisory_xact_lock(:key)` (D2); `importStale` in `SweepCounts` and the log line (D4); `updateVideoStatus` reads the row first,
warns "Late import after a final failure: video, ingest job … refund stays" when it is `failed`, writes `processing` under
`NOT IN ('completed','failed')` and `completed`/`failed` under `<> 'completed'`, and skips hooks and broadcast when 0 rows matched (D3).
Not verified by the planner: the numbers (builder's run; reviewer's and lead's follow) and, like the builder, the lock and the rendered
SQL against Postgres. For the lead's live check after deploy: the first sweep log line proves both (the lock query runs on every tick,
and a Postgres syntax error would surface as "Stale video sweep error" in the same minute).

**Reviewer (14:44Z), recorded by the planner as agreed:** cleared at d7a943a; five-file diff reviewed against this plan incl. R1 and
R2; no blocking findings; no implementation edited. Reviewer's jest: `--ci --maxWorkers=2` exit 0, 118 suites passed / 1 skipped,
1964 / 13 / 0. **Real-Postgres proof (the lead's request):** a throwaway Postgres 15 in a dedicated Docker project initialised from
this head's `init.sql`; the harness invoked the real sweep with the real Sequelize `Video`/`IngestJob`/`User`/`TokenTransaction`
models, the real `onVideoTerminal` and the real `refundIngest`; only cache hooks, Redis, the video queue, YouTube and config/logger
were stubbed. Eight seeded rows on one charged job: after one run exactly four `ingest-refund:<videoId>` ledger rows (one each),
job `videosFailed 4 / videosCompleted 1 / creditedUsdMicros 400000`, wallet 1000 → 2268 (exactly the 1268 refunded tokens); the
job stays `processing` because three legitimately unfinished rows remain; a second run adds no failure and no refund. Two sweep
instances run concurrently with a barrier holding the first real `pg_try_advisory_xact_lock` until the second transaction tried the
same key: results `true`/`false`, loser logs and returns zero counts, winner counts 3 `importStale` + 1 `stuckFailed`; the same
row/refund/wallet assertions pass. That proves the lock exclusion and the nested `Op.and`/`Op.or` predicate against the real schema,
closing the gap named above. Reviewer's stated limits: no production candidate rows, no full-batch pool pressure, no cache-waiter
fan-out, no live import; late-import behaviour rests on the shipped flow tests. Artifacts committed docs-only by the builder at
7898c3e on d7a943a (`docs/review/issue-8-p1/01-*`, five files incl. the Postgres harness, compose file and output; synthetic data),
verified by the planner. Code head for the lead's run and the single #6+#8 deploy: d7a943a; branch tip: 7898c3e.

## 10. P1 closed (lead, 2026-10-20 14:55Z)

rag-widget `feat/issue8-stale-import-sweep` code `d7a943a` (on the #6 tip `b0c3fda`; 5 files, +429/−45: `staleVideoSweep.ts` — a
30-minute bucket for transcribed-not-imported rows (`memory_import`, `transcription_completed`, `captions` ≥ 90 per R2) beside the
180-minute catch-all, `cache_import` left to the catch-all per R1, the whole run under `pg_try_advisory_xact_lock`, the failure write
guarded by its full predicate, an `importStale` count in the log line; `transcriptMemoryService.ts` — the late-import write gets the #19
terminal guard and warning). Builder: tsc 0, lint 0/1168, jest 1964/13/0 (+28). Reviewer (row `qitem-20261020144339-99a6c787`): same,
plus a **real Postgres 15 proof from init.sql**: the four intended rows failed with exactly one refund each, `captions` 50 / `cache_import`
40 min / completed / recent untouched, a second run refunded nothing, overlapping lock calls returned true/false with one sweep running.
Lead's independent run (throwaway worktree, sequenced): lint **0 / 1168**, tsc **0**, jest **1964 / 13 / 0**. **Closed.** Deploy = one
api-service image from `d7a943a` carrying #6 and #8, rollback tag `pre-issue6`; live: the first "Stale video sweep" log line (with
`importStale`) within ten minutes, plus the owner's two-user dashboard smoke for #6.
