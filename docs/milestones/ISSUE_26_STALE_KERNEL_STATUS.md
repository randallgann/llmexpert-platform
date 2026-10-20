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
