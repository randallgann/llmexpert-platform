# Issue #26 — Channels show status=error from a stale kernel failure

GitHub: randallgann/llmexpert-platform#26. Source: pineywoodsweb agent friction log, confirmed live by the lead 2026-10-20.

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget`. **Branch:** `feat/issue26-stale-kernel-status` off the
closed #24 tip (stack #6 → #8 → #28 → #24 → #26 → #25 → #27, one deploy; owner 2026-10-20).

**Problem.** `list_channels` (and `/v1` channel status) shows both library channels (Claude, Nate B Jones) as `error`:
`kernel_status = failed`, `kernel_error = 'fetch failed'`, `qdrant_collection_status = created`. Keyed queries on Claude
(cc29b8c3) succeed (verified in #13). `src/api/controllers/v1/mappers.ts:19` maps `kernelStatus === 'failed'` to error
regardless of whether the channel works now.

**Intent.** A channel's reported status reflects whether it works now. A transient kernel-creation failure that the
system has since got past must not keep it in `error`; a genuine, current failure still shows `error`.

**Fix shape (planner decides):** a successful kernel use (query answered, import completed) clears `kernel_status`/
`kernel_error` to the ready value; and/or `kernelStatusMonitor` re-probes `failed` kernels the way it syncs `created`
ones; and/or the mapper stops treating a kernel failure as error when the collection is `created` and the kernel is
reachable. Planner: find what "kernel" means at query time now (is it still on the query path at all?) before choosing —
if the kernel is no longer needed for queries, the mapper change may be the whole fix. Escalate if that contradicts the plan.

**Owner rulings 2026-10-20:** no backfill in code. The lead resets the two existing rows with one recorded UPDATE after
the deploy (owner-approved).

**Scope:** rag-widget channel status (`src/services/kernel/kernelStatusMonitor.ts`, `kernelService.ts`, the success
paths that would clear it), `src/api/controllers/v1/mappers.ts`, + tests. Not the dashboard views unless the same field
drives them (planner to say), not chat-copilot, not the transcriptor. No migration expected; if one is needed, escalate.

**Done when:** tests for stale-failed-then-success → ready, genuine current failure → error, creating → processing;
baseline bar 0 failing / 0 lint errors / no new warnings / tsc 0; live after deploy + row reset: `list_channels` shows
both library channels ready.

**Verify slot:** one heavy verify at a time across the rig; ask the lead for the slot.

## 1. Baseline (planner, 2026-10-20 18:20Z; no run from this seat)

Base: the closed #24 tip (stack). #24 touches only `mcp-shim/`, so the root rag-widget bar is #28's: the lead's run at #28's close
(pending as of this writing; the builder's at 3447b6d: tsc 0, lint 0 / 1168, jest 1974 / 13 / 0). Bar: 0 lint errors, no new warnings,
tsc 0, 0 failing, no new skips.

## 2. Investigation (planner, read-only): the lead's first question

**Is the kernel on the query path? Not in any way `kernel_status` can see.** The "kernel" is a Semantic Kernel instance held in an
in-memory cache inside chat-copilot, keyed `userId:contextId` (`chat-copilot/webapi/Services/KernelManager.cs:17`). Every chat call
gets or **builds it on demand**: `ChatController.cs:141` → `KernelManager.GetUserKernelAsync` (`:51-63`), which creates the kernel when
the key is missing. rag-widget's `kernelService.createKernel` (`src/services/kernel/kernelService.ts:142-222`) calls chat-copilot
`/api/kernel/create` once, as a warm-up, and stores the outcome in `channels.kernel_status` (`created` / `failed`, plus
`kernel_error`). A failed warm-up (here `fetch failed`, chat-copilot unreachable at that moment) therefore says nothing about later
queries: the next chat call builds the kernel anyway, and the cache is lost on every chat-copilot restart regardless. What a query does
need is the Qdrant collection (`qdrant_collection_status`), which the import creates. The live evidence agrees: Claude (cc29b8c3) shows
`kernel_status = failed` and answers keyed queries (#13 live checks).

- **Who reads `kernel_status` for channels.** `/v1` `mapChannelStatus` (`src/api/controllers/v1/mappers.ts:18-30`): `kernelStatus === 'failed'`
  → `error` before anything else; used by `/v1/channels`, `/v1/collections` and through them MCP `list_channels`/`list_collections`.
  The dashboard: channel views never render it (only widget views show a widget's own `kernelStatus`, `src/views/widgets/index.tsx:1034`,
  `detail.tsx:221`, a different column on `widgets`; out of scope); `channelController.ts:298` returns it in a channel payload and
  `:633` allows a manual retry only when it is `failed`. `kernelStatusMonitor.ts` re-syncs `created` kernels at startup and moves a
  `creating` older than 5 minutes to `failed`; it never revisits `failed`.
- No unit test covers `mapChannelStatus` today.

## 3. Decisions (planner)

- **D1 The mapper is the fix.** `mapChannelStatus` decides from the collection first, the kernel only as a fallback:
  1. `qdrantCollectionStatus === 'failed'` → `error`;
  2. `qdrantCollectionStatus === 'created'` → `ready` (the collection exists; queries work whatever the warm-up said);
  3. `qdrantCollectionStatus === 'creating'` or `kernelStatus === 'creating'` → `indexing`;
  4. `kernelStatus === 'failed'` (and no collection yet) → `error`: a channel whose warm-up failed and that has never received content
     is genuinely not usable until someone retries, so it keeps reporting it;
  5. otherwise → `pending`.
  This answers "a genuine, current failure still shows error" (collection failed, or warm-up failed with no collection) and "a transient
  kernel failure the system has got past must not keep it in error" (collection created).
- **D2 Clear the stored status on a proven success (owner's ruling: clear on success, no backfill).** Two cheap, guarded writes, so the
  stored row stops contradicting reality and the manual retry endpoint stops offering a retry for a working channel:
  - after a successful transcript import into a channel (`transcriptMemoryService`, the `importResponse.status === 'success'` branch of
    the video import, where `channel` is loaded): if `channel.kernelStatus === 'failed'`, `Channel.update({ kernelStatus: 'created',
    kernelError: null }, { where: { id: channel.id, kernelStatus: 'failed' } })` and one info log;
  - after a successful `/v1` query (`v1QueryService.query`, once `executeQuery` returned an answer; `channel` is in hand): the same
    guarded write, only when the in-memory `channel.kernelStatus === 'failed'` (no DB round-trip on the normal path).
  Never fails the import or the answer (errors logged at warn). No sweep, no startup pass, no migration: the two existing rows are reset
  by the lead's recorded UPDATE after deploy (owner).
- **D3 Monitor unchanged.** Re-probing `failed` warm-ups would re-create a kernel that the next query creates anyway; D1 + D2 make it
  unnecessary.
- No ruling needed. Single phase.

## 4. Phase P1 — builder

Branch `feat/issue26-stale-kernel-status` off the closed #24 tip. Files: `src/api/controllers/v1/mappers.ts`,
`src/services/transcription/transcriptMemoryService.ts` (the import-success branch only), `src/services/v1/v1QueryService.ts` (`query`,
after the answer), and tests: new `tests/unit/api/controllers/v1/mappers.test.ts`, plus `transcriptMemoryService.test.ts` and the
existing `v1QueryService` query test file. Not `kernelService.ts`, not the monitor, not views, not chat-copilot.
1. D1 in `mapChannelStatus`; D2's two guarded writes.
2. Tests:
   - mapper table: collection `created` + kernel `failed` → `ready` (the reported rows); collection `failed` → `error`; no collection +
     kernel `failed` → `error`; collection `creating` → `indexing`; kernel `creating`, no collection → `indexing`; both pending → `pending`;
     collection `created` + kernel `created` → `ready`;
   - import success on a channel with `kernelStatus 'failed'` → one guarded `Channel.update` to `created`/null; on `'created'` → no update;
     an update error does not fail the import;
   - `/v1` query answered on a channel with `kernelStatus 'failed'` → one guarded update; `'created'` → none; the answer is unchanged
     when the update throws;
   - an existing `/v1` channel list test (`v1Api.test.ts` fixtures) still passes; if a fixture asserts `error` for a kernel-failed channel
     with a created collection, it is changed to `ready` and named in the handoff.
3. Verify (slot from the lead): `npm run lint`, `npx tsc --noEmit`, `npx jest --maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`.
   Bar: §1.
4. Handoff: head, numbers, any fixture changed, anything contradicting §2.

Deploy: the stack's single api-service image. After it, the lead's recorded UPDATE resets the two rows (owner-approved), though D1
already reports them `ready`. Live (lead): `list_channels` shows Claude and Nate B Jones `ready`.

## 5. Not verified by the planner
- Nothing run; the bar is the builder's #28 numbers until the lead's #28/#24 closes are recorded.
- "Kernel built on demand" is read from chat-copilot source at the deployed `main`; not observed live beyond #13's successful queries on
  a `failed` row.

## 6. P1 handed to review (planner record, 2026-10-20 19:15Z)

Builder report 17:49Z: rag-widget `feat/issue26-stale-kernel-status` @ d14eb0d (off the closed #24 tip 51829a5, unpushed); tsc 0; lint 0 / 1168;
jest 1995 / 13 / 0 (+21); no `v1Api` fixture changed. Verified by the planner (read-only): one commit; six files, all in scope; `mapChannelStatus`
is exactly D1 (collection failed → error; collection created → ready; creating → indexing; warm-up failed with no collection → error; else
pending); D2's two guarded writes exist: `v1QueryService.query` calls `clearStaleKernelFailure(channel)` right after `executeQuery` returns
(`:203`), and `transcriptMemoryService` calls its twin after a successful **video** transcript import. Both return early unless the
loaded row says `failed`, update under `where kernelStatus = 'failed'`, and swallow errors with a warn log. The builder's "video import path
only" means document and widget imports do not clear it, which matches D2's wording. Numbers not re-run by the planner.

**Reviewer:** cleared at d14eb0d (verdict and run in `docs/review/issue-26-p1/01-review-reviewer.md`). Artifacts committed docs-only by the
builder at 1eeb0da on d14eb0d (two files), verified by the planner. Code head for the lead's run: d14eb0d; branch tip: 1eeb0da.

## 7. P1 closed (lead, 2026-10-20)

Lead's independent run at rag-widget d14eb0d (d14eb0d..1eeb0da is the two review files only): `npm run lint` 0 errors /
1168 warnings (baseline), `tsc --noEmit` 0, `jest --maxWorkers=2` 1995 passed / 13 skipped / 0 failed (119 suites passed,
1 skipped), +21 over 1974. Reviewer clearance at d14eb0d accepted. **#26 P1 closed at d14eb0d** (tip 1eeb0da), unpushed,
undeployed; ships with the stack. After deploy (lead): record the two library channels' `kernel_status`/`kernel_error`,
apply the owner-approved reset of exactly those two rows to `created`/NULL, record after; live `list_channels` shows both
ready.
