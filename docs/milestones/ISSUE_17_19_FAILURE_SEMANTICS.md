# Issues #17 + #19 — failure semantics: worker ack/nack and refund timing (transcriptor + rag-widget)

Packet lead → planner, 2026-10-20 01:20Z. GitHub randallgann/llmexpert-platform#17 and #19 (one packet: the fix is one contract
between the worker and the billing side). Repos: youtube-video-transcriptor `main` @ `c0c762e` (`cloud-vm-processor.py` message
handling + tests), rag-widget `main` @ `e73fa05` (the refund trigger `src/services/processing/videoProcStatusSubscriber.ts`, and if needed `src/services/ingest/` and
`src/services/billing/tokenTrackingService.ts` + tests). Nothing else; no migration unless the planner proves one is needed (escalate).
Hard stops per CLAUDE.local.md; host resource rule (one heavy verify at a time, slot from the lead).

## 0. Intent (lead)
Two live observations from the 2026-10-19 batch:
- **#17**: on a retryable download failure the worker publishes `status=failed` and leaves the message leased (neither ack nor
  nack, `cloud-vm-processor.py:1748`); with `FlowControl(max_messages=10)` ten poisoned messages held every slot and the worker sat
  idle with 308 videos queued until a restart.
- **#19**: api-service refunds the video the moment it sees that `failed` result (`tokenTrackingService.ts:468-495`); the message was
  later redelivered and succeeded, so ten videos (164 billed minutes, $16.40) were delivered free and the job reads 119/119 with a credit.

Done when: (1) a retryable failure **nacks** so the slot frees and Pub/Sub retries with backoff; a bounded attempt count (dead-letter
or the worker's own counter) makes the last failure **final**; (2) the worker's result distinguishes `failed` (final) from
`retrying` (or carries `final: true/false`), and api-service refunds **only on a final failure**, never on an interim one; (3) a
video that fails once and succeeds on redelivery is charged exactly once and shows as completed with no credit; (4) a video that
fails finally is refunded once (idempotent as today) and stays failed; (5) tests on both sides (worker: ack/nack decision table;
api-service: result handler for interim vs final); (6) the ingest job's `videos_failed`/`credited_usd` reflect final outcomes only.
Backward compatibility: the deployed worker and api-service roll separately; the result shape must be tolerated by the old consumer
(additive field), and the planner states the deploy order.
Deploy = transcriptor image + api-service image (lead, owner's word); live check = force one retryable failure (e.g. a private
video id) and one redelivery, watch the ledger.

## 1. Baselines (planner, 2026-10-20 01:50Z; recorded numbers reused, no run from this seat)

| repo | head | bar (recorded) | where |
|---|---|---|---|
| youtube-video-transcriptor | `main` c0c762e = origin/main | pytest 184 passed / 0 failed, py_compile clean | ISSUE_18 §7 (lead run at 65added; c0c762e docs-only on top) |
| rag-widget | `main` e73fa05 = origin/main | lint 0 / 1168; jest 1872 passed / 13 skipped / 0 failed | ISSUE_4 §9 (lead run at 70f483f; e73fa05 docs-only on top) |

## 2. Investigation (planner, read-only)

### 2.1 #17, the worker (`cloud-vm-processor.py`)
- The failure branch (`:1712-1748`): on any exception it publishes a **progress** message `status=failed` (`publish_progress`,
  `:963`) and a **completion result** `status=failed` (`publish_completion_result`, `:1029`), then: `NonRetryableError` → `ack()`;
  `'transcription_results' in locals()` (failed after Whisper ran) → `ack()`; otherwise **neither ack nor nack** ("Not acknowledging
  message to allow redelivery", `:1748`).
- That last branch never redelivers while the process lives: the Python streaming-pull client keeps extending the lease of every
  message it holds (modack) until it is acked, nacked or the subscriber shuts down. With `FlowControl(max_messages=10)` (`:1889`)
  ten such messages occupy every slot: the observed stall, cleared only by the restart.
- Classification already exists: `classify_failure` (`:1193-1206`) → `bot_check` / `permanent` / `retry`; the first two raise
  `NonRetryableError` (`:1229`, `:1247`, `:1426`), which is acked and final. The gap is only the `retry` class.
- The subscription (`rag-widget/scripts/setup-gcp-transcription-resources.sh:45-49`): ack deadline 600 s, no retry policy, no
  dead-letter policy. So `message.delivery_attempt` is `None` today and a nack redelivers immediately (no backoff).
- Tests: `tests/test_processor.py:249` (`test_transient_download_failure_is_still_redelivered`) pins today's behaviour
  (`acks == 0`, a `failed` completion published); `FakeMessage` (`:17-24`) has `ack()` only, no `nack()`.

### 2.2 #19, api-service
- The worker's progress `failed` reaches `videoProcStatusSubscriber.ts` (parse `:151-155`: `video_id`, `message_id`, `progress_percent`,
  `current_stage`; `error` passes through). The video branch writes `processingStatus = 'failed'` under the guard
  `processingStatus <> 'completed'` (`:456-462`), then calls `ingestJobService.onVideoTerminal(video, 'failed')` (`:475`) and
  `transcriptCacheService.onVideoTerminal` (`:483`).
- `ingestJobService.onVideoTerminal` (`:760-800`): on `failed`, `tokenTrackingService.refundIngest` (`:461-500`, idempotent per video by
  the refund row's description `ingest-refund:<videoId>`, capped at the job's debit), `creditedUsdMicros += line`, then **recounts**
  `videosCompleted` / `videosFailed` from `videos.processingStatus` and settles the job when the counts reach `videosAccepted`.
- The completion-result consumer (`transcriptMemoryService.ts:319`) **skips** any `failed` result ("Skipping video … status: failed",
  ack). So the refund trigger is the progress message alone; the result message plays no part in #19.
- Why #19 looks the way it does: redelivery succeeds → the guard lets `failed` → `processing` (`:449-451`) → the import writes
  `completed` → the recount shows completed; the refund row stays: 119/119 with a credit, delivered free.
- `transcriptCacheService.onVideoTerminal(failed)` (`:403-412`) fails and refunds cache waiters: it must also fire only on a final failure.
- Stale sweep (`staleVideoSweep.ts:62`, `STALE_VIDEO_TIMEOUT_MINUTES` default 180): fails `processing` rows with no status update for
  3 h, with a refund. A video in Pub/Sub retry must keep `processingLastUpdated` fresh and finish its attempts inside that window.

## 3. The contract (planner decisions; R1 for the lead; D4 infra for the owner)

- **D1 Result shape, additive.** The *progress* message gains `final: boolean`, plus informational `attempt` and `max_attempts`. The worker
  sets `final: false` only on a retryable failure with attempts remaining; `final: true` on every other failure. A completion
  *result* is published only for terminal outcomes (success, or `final: true` failure): an interim failure publishes **no** completion
  result. Old consumer: ignores `final` (today's behaviour). New consumer: `final` absent → `true` (an old worker is today's worker).
  **Deploy order therefore: api-service first, then the worker** (§5); with that order there is no window in which an interim
  failure refunds.
- **D2 Worker decision table** (`process_message`, replacing `:1740-1748`):

  | outcome | progress | completion result | message |
  |---|---|---|---|
  | success | as today | `completed` | ack |
  | `NonRetryableError` (bot_check / permanent / over-duration cap) | `failed`, `final: true` | `failed` | ack |
  | retryable error, `attempt < MAX` | `failed`, `final: false`, `current_stage: 'retrying'` | none | **nack** |
  | retryable error, `attempt >= MAX` | `failed`, `final: true` | `failed` | ack |
  | failure after `transcription_results` exist | `failed`, `final: true` (as today) | `failed` | ack |
  | message id / url unparseable | as today | as today | ack |

  `attempt` = `message.delivery_attempt` when it is not `None` (populated only once D4b is applied), else the worker's own
  in-process counter keyed by `message.message_id` (a bounded dict; entries cleared on ack). `MAX` = env
  `YTDLP_MAX_DELIVERY_ATTEMPTS`, default 5. The worker always finalises (publishes `final: true` and acks) at `MAX`; the dead-letter
  policy in D4b is set above `MAX` so Pub/Sub never dead-letters a message the worker already finalised. Stated limitation of the
  in-process counter: a worker restart resets it (the budget restarts, bounded again from 1); D4b removes that.
- **D3 api-service** (`videoProcStatusSubscriber.ts`): `StatusMessage` gains `final?: boolean`, parsed as `data.final === undefined ? true :
  Boolean(data.final)`. In the video branch, `status === 'failed' && !final` → `processingStatus` stays `'processing'`,
  `processingStage = 'retrying'`, `processingError = error`, `processingLastUpdated = now`, written through the same guarded update
  (`<> 'completed'`), broadcast as a processing update, and **neither** terminal hook is called. `final === true` → exactly today's
  path. Upload and widget-content branches: untouched. `tokenTrackingService.refundIngest` is already idempotent and needs no change
  (read, unchanged; the packet named it, nothing to edit there). Done-when (3) and (4) follow: an interim failure writes no `failed`
  and no refund, so a later success is one charge, `completed`, no credit; a final failure is one refund (idempotent) and stays `failed`;
  the recount (6) sees only final outcomes.
- **D4 infra (owner's word, `gcloud`, not code; the lead runs it):** (a) a retry policy on `video-processing-requests-sub`
  (`--min-retry-delay=60s --max-retry-delay=600s`) so nacks back off instead of hot-looping; (b) a dead-letter policy
  (`video-processing-requests-dlq` topic, `--dead-letter-topic`, `--max-delivery-attempts=10`) so `delivery_attempt` is populated and a
  poison message leaves the queue at worst. Neither is required for correctness: D2's counter bounds attempts without them. Timing:
  5 attempts with ≤ 600 s backoff plus processing stays inside the 180-minute stale sweep, and every interim failure bumps
  `processingLastUpdated`, so the sweep never refunds mid-retry.
- **R1 (lead to rule):** a success arriving *after* a final failure (possible only via the in-process counter across a worker restart, or
  a manual republish). Default: api-service keeps today's flip to `completed`, keeps the refund (the video was charged once and
  delivered; the owner's loss is bounded to that video) and logs a warning naming video, job and refunded amount. Alternative: refuse
  the late success for a refunded video (keep `failed`, discard the transcript), which is uglier for the user. Say which; the default
  is built unless ruled otherwise.

## 4. Phases (two branches, one per repo; the builder does P1 first, P2 after P1's handoff)

### P1 rag-widget `feat/issue19-final-failure` off `origin/main` e73fa05
Files: `src/services/processing/videoProcStatusSubscriber.ts`, `tests/unit/services/processing/videoProcStatusSubscriber.test.ts`,
`tests/unit/services/ingest/ingestCompletionFlow.test.ts`. No model, migration, or billing change.
1. D3 as written: interface field, parse default, the interim branch, the gated hooks.
2. Tests, subscriber: interim `failed` (`final: false`) on an ingest video → `Video.update` called with `processingStatus: 'processing'`,
   `processingStage: 'retrying'`, the error, under the `<> 'completed'` guard; neither `onVideoTerminal` called; broadcast as processing.
   Final `failed` (`final: true`) → today's assertions. `final` absent → today's assertions (old worker). Interim `failed` for a
   non-ingest video → same no-terminal rule.
   Tests, flow (`ingestCompletionFlow.test.ts`): interim failure then transcriptor completed then import completed → job `completed`,
   `videosFailed 0`, no refund, `creditedUsdMicros 0`; interim failure then final failure → `failed`, one refund; the existing case at
   `:241` unchanged.
3. Verify (slot from the lead): `npm run lint`, `npx jest --maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`. Bar: §1.

### P2 transcriptor `feat/issue17-nack-final` off `origin/main` c0c762e
Files: `cloud-vm-processor.py`, `tests/test_processor.py`. Not `ytdlp_opts.py`, not the proxy chain, not captions.
1. `publish_progress`: new kwargs `final=True`, `attempt=None`, `max_attempts=None`, emitted when given (additive keys).
   `publish_completion_result`: add `"final": true` to the body (symmetry; consumers ignore it).
2. The attempt helper: `delivery_attempt_for(message)` → `message.delivery_attempt` if not `None`, else the in-process counter; `MAX`
   from `YTDLP_MAX_DELIVERY_ATTEMPTS` (default 5, same parse style as `max_abr_kbps`: bad value → default + warning).
3. The failure branch per D2: compute `final`; publish progress with `final`/`attempt`/`max_attempts`; publish the completion result
   only when `final`; then ack or `message.nack()` per the table. Log one line per decision: `attempt a/MAX, final=…, action=ack|nack`.
4. Tests: `FakeMessage` gains `nack()` and `delivery_attempt` (default `None`). Flip `:249`: transient failure → `nacks == 1`, `acks == 0`,
   no completion published, progress carries `final: False`, `attempt 1`. New: fifth transient failure of the same message id (counter) →
   `acks == 1`, completion `failed`, progress `final: True`; `delivery_attempt=5` from the message → same without the counter;
   `delivery_attempt=2` → nack with `attempt 2`; `NonRetryableError` cases (`:240`, `:405`, `:419`, `:156`) also assert `final: True`;
   failure after transcription results → ack + `final: True`; the counter entry is cleared on ack.
5. Verify (slot from the lead): `.venv/bin/python -m py_compile cloud-vm-processor.py`, `.venv/bin/python -m pytest -q`. Bar: §1.

Handoff notes per branch: head, numbers, anything contradicting this plan (escalate; no improvising on the contract).

## 5. Deploy order and live check (lead, owner's word)
1. api-service image from P1 → rollout (tolerates both old and new workers).
2. transcriptor image from P2 → worker restart.
3. Optional, recommended, owner's call: D4a retry policy, D4b dead-letter topic + policy (`gcloud pubsub subscriptions update …`);
   no restart needed, `delivery_attempt` appears on the next deliveries.
Live: queue one private/unavailable video id (classified `retry`? If YouTube reports it as `permanent`, use a transient case such as a
proxy cut instead): the worker logs `final=false action=nack`, api-service shows the video `processing` / `retrying`, no refund row for
it; after `MAX` the video is `failed` with exactly one `ingest-refund:<videoId>` row and the job counts it once. Then a transient failure
followed by a success on redelivery: `completed`, no refund row, `credited_usd` unchanged. Ledger check by job id:
`SELECT transaction_type, description, tokens FROM token_transactions WHERE ingest_job_id = $1 ORDER BY created_at`.

## 6. Not verified by the planner
- Nothing run; both baselines are recorded numbers.
- That the Python client auto-extends leases of held messages (the stall mechanism) is from the client's documented behaviour and the
  observed stall, not reproduced here.
- `Message.delivery_attempt` on `google-cloud-pubsub>=2.13` and its `None` without a dead-letter policy: from the library docs; the
  builder confirms against the installed version (my import check could not run in this seat's venv).
- The 180-minute sweep arithmetic assumes D4a's backoff ceiling; without D4a nacks redeliver immediately and the window is not a concern.

## 7. Lead rulings (2026-10-20 01:35Z)

- **R1: default accepted** — a success that arrives after a final failure keeps the video `completed` (the transcript exists and the
  user can use it), keeps the refund (already promised), and logs a warning with the video and job ids so it is countable. Rare by
  construction once D4 is in place; a visible counter is enough. Do not flip it back to failed and do not re-debit mid-job.
- D1 (progress message gains `final`, `attempt`, `max_attempts`; interim failures publish no completion result; missing `final`
  reads as true; deploy order api-service then worker) accepted.
- D4 is the owner's (gcloud on the Pub/Sub project): retry policy 60 s–600 s on the requests subscription and a dead-letter topic with
  max-delivery-attempts 10. Carried to the owner in chat; the code must work without it (in-process counter fallback), as planned.

## 8. P1 (rag-widget, #19) handed to review (planner record, 2026-10-20 01:45Z)

Builder report 01:32Z: rag-widget `feat/issue19-final-failure` @ 648e066 (off e73fa05); lint 0 / 1168; jest 1881 passed / 13 skipped /
0 failed (+9); four mutations caught. Handed to the reviewer; verify slot released; builder started P2.

Builder's note, recorded: the video-message ContentSource fallback (demo widgets, GAP-01) still writes an interim failure as `failed`;
that path has no refund and is outside this packet, left untouched per plan.

Verified by the planner (read-only on 648e066): one commit on e73fa05; three files only (`videoProcStatusSubscriber.ts` 29 lines changed,
its test +111, `ingestCompletionFlow.test.ts` +37), nothing else; `StatusMessage.final` parsed as `data.final === undefined ? true :
Boolean(data.final)` (D1 compatibility); `interimFailure = status === 'failed' && !final` → `processingStatus 'processing'`, stage
`'retrying'`, the row's error still recorded, the guarded write unchanged; because the terminal hooks are gated on
`processingStatus === 'failed'`, an interim failure reaches neither `ingestJobService.onVideoTerminal` nor
`transcriptCacheService.onVideoTerminal` (D3); R1 warning on a transcriptor `completed` for an ingest video whose stored status is
`failed`, with video and job ids, then today's flip (§7 default). Not verified by the planner: the lint/jest numbers (builder's run;
reviewer's and lead's follow, one slot at a time).

## 9. P1 rework R1 (lead, 2026-10-20 01:40Z)

Reviewer repro at `648e066` (two new failing cases): a delayed interim `failed, final:false` for video A arriving after A's final failure
rewrites A to `processing` (the write predicate excludes only `completed`), so a refunded video keeps the job open and a later
sibling import counts it as 1 completed / 0 failed. The in-flight variant (interim write committing after the final write) does the same.
**R1 (builder):** an interim status must never overwrite a terminal row — extend the guard to `failed` as well as `completed`
(and the recount must treat the row as terminal); keep the reviewer's two cases as the regression tests. Then the usual verify.

**Planner erratum to §3 D3 (01:50Z):** the reviewer's case is a hole in the plan, not only in the §8 read. D3 said the interim write goes
"through the same guarded update (`<> 'completed'`)"; that predicate lets an interim `failed, final:false` that arrives (or commits)
after the final failure rewrite a refunded `failed` row to `processing`. The correct rule is the ruling's: an interim status never
overwrites a terminal row, so the interim write's predicate is `processingStatus NOT IN ('completed', 'failed')`. The final-failure
write keeps today's `<> 'completed'` predicate (a final failure may still land on a `processing` row, and must not land on an
imported one). R1 as ruled; the reviewer's two cases are the regression tests.

**R1 built (planner record, 01:55Z):** rag-widget `feat/issue19-final-failure` @ ecd580b on 648e066, handed to the reviewer; builder
lint 0 / 1168, jest 1886 / 13 / 0 (+5), three mutations caught; slot released. Verified by the planner (read-only): one commit, the same
three files; the interim write now runs first, for every video, as `Video.update(..., where: { id, processingStatus: { [Op.notIn]:
['completed', 'failed'] } })`, and when no row matches it logs "already has a final outcome" and returns before any hook or broadcast;
the final-failure and completion writes keep today's predicate. That is the erratum's rule. Builder's residual (a delayed plain `processing` message
can still move a `failed` row back to `processing`) is closed by the lead's R2 in §10, not left as a follow-up. Numbers not re-run by
the planner.

## 10. R2 (lead, 2026-10-20 01:45Z)

Builder's residual at `ecd580b`: a delayed plain `processing` progress message (not a failure) can still flip a terminal `failed` row
back to `processing`. Same class as R1 and realistic (progress messages precede the final failure and Pub/Sub is unordered), and
the done-when says a final failure stays failed. **R2:** every non-terminal status write (`processing`/`retrying`/progress) uses the
same `NOT IN ('completed','failed')` guard. The late-success write (`completed`, guard `<> completed`) is unchanged, so the R1
ruling (keep completed, keep refund, warn) still holds — only the transient reopen disappears. One test. Reviewer: review R1 + R2
together on the next head.

## 11. P1 R2 and P2 handed to review (planner record, 2026-10-20 02:05Z)

Builder report 01:39Z, both with the reviewer, slot released:
- **P1 R1+R2** rag-widget `feat/issue19-final-failure` @ 964f7a0 (on ecd580b): lint 0 / 1168; jest 1892 / 13 / 0.
- **P2** transcriptor `feat/issue17-nack-final` @ 8056f4a (off c0c762e): pytest 200 passed / 0 failed (+16); seven mutations caught.

Verified by the planner (read-only):
- 964f7a0: one commit, the same three files; the guarded `NOT IN ('completed','failed')` write now covers every `processing` status
  write (interim failure or plain progress), with the log line generalised to the incoming status; the `completed` path unchanged (R2).
- 8056f4a: one commit, `cloud-vm-processor.py` and `tests/test_processor.py` only. The failure branch is the D2 table: `attempt =
  delivery_attempt_for(message)` (`message.delivery_attempt` when present, else the in-process counter, cleared on ack);
  `max_delivery_attempts()` from `YTDLP_MAX_DELIVERY_ATTEMPTS` (default 5, bad value → default + warning); `NonRetryableError` →
  final; failure after `transcription_results` → final; `attempt >= max` → final; else `final = False`. One log line per decision
  (`attempt a/max, final=…, action=ack|nack (reason)`). Progress message carries `final`, `attempt`, `max_attempts`, stage `error`
  or `retrying`; the completion result is published only when final and carries `final: true`; then ack or `message.nack()`.
  The transient test now asserts `(acks, nacks) == (0, 1)`, no completion, and `final False, attempt 1, limit 5`.
- **Deviation accepted:** the `publish_progress` kwarg is `attempt_limit` (not `max_attempts`) because `tests/test_captions.py:320`
  forbids the text `attempts=` anywhere in the processor source (an older guard from the captions work). The JSON key is still
  `max_attempts`, so the D1 contract is unchanged.
Not verified by the planner: the lint/jest/pytest numbers (builder's runs; reviewer's and lead's follow, one slot at a time).

**P1 reviewer (01:41Z):** cleared at 964f7a0; the original ordering blocker is closed; combined diff 648e066 → ecd580b → 964f7a0 reviewed
against R1/R2; no further blockers; no implementation edited. Reviewer's run: `npx jest --ci --maxWorkers=2` exit 0, 118 suites
passed / 1 skipped, 1892 / 13 / 0. Reviewer's notes, recorded: the R1-only ecd580b packet was superseded without running gates (the
cleared head is 964f7a0); the worker (P2) must deploy after api-service, per the contract; upload, widget-content and the
ContentSource fallback are unchanged and outside the scoped refund fix. Artifacts committed docs-only by the builder at 9b2374d on
964f7a0 (`docs/review/issue-19-p1/01-*`, `02-*`, seven files; secret scan clean, only the fixture's fake key), verified by the planner.
P1 code head for the lead's run and deploy: 964f7a0; branch tip: 9b2374d. P2 review pending.

**P2 reviewer (01:41Z):** cleared at 8056f4a on c0c762e; two-file diff reviewed against D1/D2 and §4 P2; no blocking findings; no
implementation edited. Reviewer's run: `python -m pytest -q` exit 0, 200 passed / 0 failed / 0 skipped. Reviewer confirmed the D2
table end to end (interim: `final:false` progress at `retrying`, no completion, explicit nack; final cases: `final:true` progress,
failed completion, ack; the existing success and invalid-message ack sites now clear the fallback counter; the counter is keyed by
message id with an oldest-entry bound of 1000 and cleanup on ack; `delivery_attempt` takes precedence), the JSON `max_attempts` key
despite the internal `attempt_limit` kwarg, and no proxy/captions/bitrate change. Reviewer inspected the installed Pub/Sub library:
`Message.nack` enqueues a NackRequest and `Message.delivery_attempt` exists, which resolves §6's library caveat (local evidence,
not a live subscription test). Artifacts committed docs-only by the builder at 3256da2 on 8056f4a (`docs/review/issue-17-p2/01-*`,
two files), verified by the planner. Heads for the lead's runs and deploy, in order: api-service from rag-widget 964f7a0 (tip
9b2374d), then the worker from transcriptor 8056f4a (tip 3256da2). Both unpushed.

## 12. P1 and P2 closed (lead, 2026-10-20 01:50Z)

**P1 (#19) rag-widget `feat/issue19-final-failure`** code `964f7a0` (3 files, +304/−11: `videoProcStatusSubscriber.ts` — interim and
plain-progress writes guarded `NOT IN ('completed','failed')`, no hooks/broadcast on a no-op, missing `final` = true, R1 warning with
ids; +2 test files), tip `9b2374d` (docs-only). Builder: lint 0/1168, jest 1892/13/0. Reviewer (rows `…8788fe00`): same, plus a
15-case ordering fixture (delayed/in-flight failure, started, processing after a terminal row). Lead's independent run (throwaway
worktree, sequenced): lint **0 / 1168**, jest **118 suites / 1892 passed / 13 skipped / 0 failed**; scope confirmed.

**P2 (#17) transcriptor `feat/issue17-nack-final`** code `8056f4a` (2 files, +269/−38: `cloud-vm-processor.py` — retryable failures
nack, attempts bounded by `delivery_attempt` when present else an in-process counter (`MAX` env, default 5), progress carries
`final`/`attempt`/`max_attempts`, interim failures publish no completion result; `tests/test_processor.py` +16), tip `3256da2`.
Builder: pytest 200/0, 7 mutations caught. Reviewer (row `…b5b2fc27`): compile, 200/0, installed Pub/Sub client inspected (nack
enqueues a NackRequest; `delivery_attempt` present). Lead: compile clean, **200 passed / 0 failed**; scope confirmed.

**Both closed.** Not verified: live. Deploy order (D1): api-service from `964f7a0` (rollback tag `pre-issue19`) first, then the worker
from `8056f4a` (rollback `pre-issue17`, restart). Live check: a job with one private/unavailable video → interim failures nack and
retry, the final failure refunds once and stays failed, the job ends partial; a normal video is charged once. D4 (subscription
retry policy + dead-letter) remains the owner's.

## 13. Deployed, pushed, closed (lead, 2026-10-20 12:30Z, owner "deploy and push")

Order per D1: api-service from `964f7a0` (rollback tag `pre-issue19`, running `379e60fd…`), then the worker from `8056f4a`
(rollback `pre-issue17`, running `b4c2174e…`, "Service ready" on the prod subscription). Live, normal path (key `issue17-live`,
deactivated after, plaintext deleted): one 1-minute job → completed in <10 s (captions), ledger exactly one `ingest −317` row, no
refund, video `completed`. **Not verified live:** the forced-failure path (nack → retry → final failure → single refund); no
deterministic failing public video was at hand, and the reviewer's 15-case fixture plus the worker's decision-table tests are the
evidence. The next real failure in production is the observation to watch (the job's `credited_usd` must equal final failures only).
Docker hygiene: 2 tags removed, 3.7 GB cache pruned, 0 B.
Pushed: rag-widget main `9b2374d` (#19), youtube-video-transcriptor main `3256da2` (#17), platform main (this commit). Issues closed.
D4 (subscription retry policy 60–600 s, dead-letter with 10 attempts) remains the owner's gcloud step.
