# Issue #6 — WebSocket broadcasts reach other users' dashboards (rag-widget only)

Packet lead → planner, 2026-10-20 12:40Z. GitHub randallgann/llmexpert-platform#6. Repo: rag-widget `main` @ `9b2374d`.
Scope: **`src/api/controllers/statusController.ts`** and whatever WebSocket connection registry it reads (planner to name it), plus
the callers that must now supply an owner id, plus tests. No dashboard view change unless an event shape must gain a field (then
additive only). Hard stops per CLAUDE.local.md; host resource rule (one heavy verify at a time, slot from the lead).

## 0. Intent (lead)
Observed in T2 live: transcript-import progress events reached a second user's dashboard (seen as a 403 when that dashboard tried
to auto-select a video it does not own). A first read of `statusController.ts`: the **video processing status** broadcast is already
scoped to the owning user and fails closed when the owner is unknown (`:106-123`). The other broadcasts still go to **every**
connection: memory import status (`:171-178`), upload status (`:149-156`, `:193-200`), document import success/error
(`:215-250`), content-source status (`:271`), widget content import success (`:297`).

Done when: every broadcast in the controller is delivered only to connections authenticated as the owning user, using the same
fail-closed rule as the video status path (unknown owner → no broadcast, logged); the owner is resolved from the record the event
is about (video → channel → user; upload/content source/widget → its user) with the lookup cost stated; a unit test per broadcast
kind proves a second user's connection receives nothing and the owner's receives the event; the dashboard still receives its own
events (no shape change, or an additive one). The planner says whether the owner can come from the incoming message (preferred, no
DB hit) or needs a lookup.
Deploy = api-service image (lead, owner's word); live: two dashboard sessions on two users, one import, only the owner's sees it.

## 1. Baseline (planner, 2026-10-20 13:30Z; recorded numbers reused, no run from this seat)

rag-widget `main` @ 9b2374d = `origin/main` (verified after fetch); docs-only review-artifact commit on top of 964f7a0, whose numbers
the lead recorded in ISSUE_17_19 §12: lint 0 / 1168, jest 1892 passed / 13 skipped / 0 failed. Bar: 0 / no new warnings / 0 failing.

## 2. Investigation (planner, read-only)

### 2.1 The registry
There is no separate registry module. `setupWebSocketServer` (`statusController.ts:13`) owns the `ws` server; on an `auth` message it
verifies the token and tags the connection `(ws as any).userId = user.id` (`:50`, the **local** user id, not the Auth0 sub). Every
broadcast iterates `wss.clients`. The scoped video path (`:97-140`) delivers only where `client.userId === statusUpdate.ownerUserId`
and drops the event with a warning when `ownerUserId` is falsy (`:106-110`). That is the rule to generalise.

### 2.2 The twelve handlers and where each owner comes from
`ownerUserId` is resolved at the **emitter**, where the record is already in hand, and the controller only routes. Costs are per event.

| # | controller handler (`statusController.ts`) | emitter | owner source | extra DB cost |
|---|---|---|---|---|
| 1 | `videoProcStatusSubscriber 'statusUpdate'` `:97` | subscriber `:568` | already `ownerUserId` (Channel.userId via `:527-540`) | none (today) |
| 2 | `videoProcStatusSubscriber 'uploadStatusUpdate'` `:148` | subscriber `:240` | `upload.userId`, row loaded at `:211` | none |
| 3 | `transcriptMemoryService 'statusUpdate'` (memory_import) `:170` | memory `:1364` in `updateVideoStatus` | `Video.findByPk` already at `:1360`; then Channel → `userId` | one Channel PK read |
| 4 | `transcriptMemoryService 'uploadStatusUpdate'` `:192` | memory `:1098` in `updateUploadStatus` (5 callers) | `Upload.findByPk(uploadId, { attributes: ['userId'] })` | one Upload PK read |
| 5 | `'documentImported'` `:214` | memory `:1034` | `upload.userId`, row loaded at `:957` | none |
| 6 | `'documentImportError'` `:240` | memory `:1056` | `upload.userId` when loaded; the catch can run before the load → `null` (fail closed) | none |
| 7 | `transcriptMemoryService 'contentSourceStatusUpdate'` `:264` | memory `:580` | `contentSource.userId`, row loaded at `:577` | none |
| 8 | `'widgetContentImported'` `:285` | memory `:507` | `contentSourceRecord.userId`, row loaded at `:460` | none |
| 9 | `'widgetContentImportError'` `:311` | memory `:526` | `contentSourceRecord.userId` when loaded, else `null` (fail closed) | none |
| 10 | `videoProcStatusSubscriber 'contentSourceStatusUpdate'` `:338` | subscriber `:336` (widget_content message) and `:637` | `contentSource.userId` (rows at `:278`, `:630`) — **not** the message's `user_id`: `ContentSource.userId` is the stored owner | none |
| 11 | `'transcriptImported'` `:358` | memory `:788` | `channel.userId`, channel loaded at `:730` for the collection name | none |
| 12 | `'transcriptImportError'` `:383` | memory `:647`, `:812` | `:812`: `channel.userId` when loaded; `:647` (completion catch): `video` is in hand → Channel PK read, else `null` (fail closed) | ≤ one Channel PK read |

Answer to the packet's question: for 9 of the 11 unscoped kinds the owner comes from a row the emitter already holds (no DB hit);
kinds 3 and 4 need one primary-key read per event (a Channel or an Upload), the same cost the already-scoped video path pays today.
Nothing comes from the client or from an untrusted message field.

### 2.3 Consumers
The dashboard reads these events by `type`; the sent JSON does not change (D2), so no view edit.

## 3. Decisions (planner)
- **D1 one router.** A controller helper `deliverToOwner(kind: string, ownerUserId: string | null | undefined, payload: object)`:
  falsy owner → `logger.warn("<kind> has no ownerUserId — dropping event (fail closed)")`, nothing sent; otherwise send
  `JSON.stringify(payload)` to each client with `readyState === OPEN` and `client.userId === ownerUserId`. All twelve handlers call it;
  the `:97` handler keeps its extra logging but routes through the same helper.
- **D2 shape.** `ownerUserId` is a routing field on the emitted event; the controller does **not** copy it into the sent JSON. Event
  shapes on the wire are unchanged.
- **D3 one resolver for videos.** Factor the subscriber's `:527-540` block into an exported `resolveVideoOwnerUserId(video: { id, channelId })
  : Promise<string | null>` (Channel PK read, `null` + warn on any failure) and reuse it for kinds 3 and 12 (`:647`). Same semantics as today.
- **D4 `updateUploadStatus`.** Add the Upload PK read for `userId` inside the function (kind 4); the five callers are untouched. Simpler
  than threading a parameter through five sites, and the cost is one indexed read per status event.
- No ruling needed. Single phase.

## 4. Phase P1 (single phase) — builder
Branch `feat/issue6-ws-owner-scoping` off `origin/main` 9b2374d (fetch first; the shared checkout sits on `feat/issue19-final-failure`;
check the branch before each commit). Files: `src/api/controllers/statusController.ts`,
`src/services/processing/videoProcStatusSubscriber.ts`, `src/services/transcription/transcriptMemoryService.ts`, and their tests
(`tests/unit/api/controllers/statusController.test.ts`, `tests/unit/services/processing/videoProcStatusSubscriber.test.ts`,
`tests/unit/services/transcription/transcriptMemoryService.test.ts`). No view, model, migration or route change.
1. Emitters: add `ownerUserId` per §2.2 to every emit listed (rows in hand; D3 helper for kinds 3 and 12; D4 read for kind 4). Where
   the row may be absent, emit `ownerUserId: null`, never a guess.
2. Controller: D1 helper; replace the eleven `wss.clients.forEach` broadcasts; keep log lines (now with the recipient count after
   filtering). Keep the `:97` handler's behaviour byte-identical on the wire.
3. Tests, controller: for each of the twelve kinds, one case: owner `user-A` and a second authenticated client `user-B` and one
   unauthenticated client → only A's `send` is called, with the same JSON as before (no `ownerUserId` member); and for each emitter
   group one fail-closed case: `ownerUserId: null` → no client receives it and the warning is logged. Reuse the file's fakes
   (`fakeSubscriber`, `fakeTranscriptMemory`, `makeClient`).
   Tests, emitters: subscriber `uploadStatusUpdate` carries `upload.userId`; subscriber `contentSourceStatusUpdate` carries
   `contentSource.userId` (both branches); memory service `documentImported` / `transcriptImported` / `widgetContentImported` /
   `contentSourceStatusUpdate` carry the row's user id; `updateUploadStatus` reads `Upload.findByPk(id, { attributes: ['userId'] })`;
   `resolveVideoOwnerUserId` returns `null` on a missing channel. Existing tests at `statusController.test.ts:249-375` keep passing.
4. Verify (slot from the lead): `npm run lint`, `npx jest --maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`. Bar: §1.
5. Handoff note: head, numbers, anything contradicting §2.2 (e.g. a row not actually in scope at an emit site → emit `null`, say so).

Deploy (lead, owner's word): api-service image. Live: two dashboard sessions as two users; one transcript import and one upload on
user A; only A's dashboard sees `memory_import`, `transcript_imported`, `upload_status`, `document_imported`; B sees nothing and no 403.

## 5. Not verified by the planner
- Nothing run; the baseline is the recorded one.
- Line numbers are from 9b2374d; the "row in hand" claims in §2.2 are from reading each emit's enclosing function, not from a run.

## 6. Lead rulings (2026-10-20 13:25Z)

- **R1: option (a).** `src/services/transcription/cacheImportWorker.ts` is added to the #6 scope for one change: the terminal
  memory-import `failed` emit at `:75` (`handleCacheImportFailure`) resolves its owner through the shared
  `resolveVideoOwnerUserId(video)` helper (read `channelId` in the existing `Video.findByPk` at `:74`), plus one test. Dropping the
  owner's own failure event would trade a privacy leak for a silent failure on the owner's dashboard; neither is acceptable when the
  fix is three lines with the same fail-closed rule.
- **Process note:** the builder's unsequenced `tsc --noEmit` (~13:40Z, single run, nothing overlapping) is recorded. No harm done;
  the rule stands: ask for the slot before every heavy verify, `tsc` included.

## 7. Builder finding: a thirteenth emitter (planner ruling R1, 2026-10-20 13:45Z)

`src/services/transcription/cacheImportWorker.ts:75` (`handleCacheImportFailure`) emits `transcriptMemoryService 'statusUpdate'`: the
terminal `memory_import` `failed` event after a cache import exhausts its retries. It is not in §2.2 (planner miss: the grep that
built the table covered the two service files only) and carries no owner, so under D1 it would be dropped and the owner would see the
failure only on reload. Verified by the planner: it is the only emitter outside the two service files.

**R1 (planner): option (a).** The packet's scope names "the callers that must now supply an owner id"; this is one. Widen by that one
file: extend the `Video.findByPk` at `:74` to `attributes: ['id', 'youtubeId', 'channelId']` and add `ownerUserId: await
resolveVideoOwnerUserId(video)` (D3 helper; `null` → fail closed as everywhere else), plus one test in
`tests/unit/services/transcription/cacheImportWorker.test.ts` asserting the emitted `ownerUserId` is the channel's user and `null`
when the channel is missing. Cost: one Channel PK read on a terminal failure. The lead may veto; built unless vetoed.

## 8. P1 handed to review (planner record, 2026-10-20 13:50Z)

Builder report 13:32Z: rag-widget `feat/issue6-ws-owner-scoping` @ 953d3dc (off 9b2374d); lint 0 / 1168; jest 1936 passed / 13 skipped /
0 failed (+44). Handed to the reviewer; slot released. Unpushed.

**Errata to §2.1 / D2 (planner):** the registry is the controller's module-level `connections: WebSocket[]` array (`statusController.ts:10`,
pushed on connection and filtered out on close), not `wss.clients`; the helper iterates that array. And kind 1 (the video status
event) keeps `ownerUserId` on the wire because that was already its shape; D2's "not copied into the sent JSON" holds for the other
eleven kinds, whose shapes gain nothing. The builder's reading in both cases is the correct one; §4.2's "byte-identical" was the rule.

Verified by the planner (read-only on 953d3dc): one commit on 9b2374d; eight files, all in the ruled scope (the three service files,
the controller, their four tests incl. `cacheImportWorker.test.ts` per R1); `deliverToOwner(kind, ownerUserId, payload)` warns
"has no ownerUserId — dropping event (fail closed)" on a falsy owner, otherwise sends only to `OPEN` connections whose `userId`
matches, and logs the sent/total count; twelve call sites; every emit now carries `ownerUserId` (subscriber 4 of 4, memory service
10 of 10, cache-import worker 1 of 1); `resolveVideoOwnerUserId` is exported from the subscriber module. Builder's test-harness note
(`startServerAndConnect` now orders clients by input) recorded. Not verified by the planner: the lint/jest numbers (builder's run;
reviewer's and lead's follow, one slot at a time).

**Reviewer (13:34Z):** cleared at 953d3dc on 9b2374d; the eight-file diff reviewed against this plan including R1; no blocking findings;
no implementation edited. Reviewer's run: `npx jest --ci --maxWorkers=2` exit 0, 118 suites passed / 1 skipped, 1936 / 13 / 0.
Artifacts committed docs-only by the builder at b0c3fda on 953d3dc (`docs/review/issue-6-p1/01-*`, two files), verified by the
planner. Code head for the lead's run and deploy: 953d3dc; branch tip: b0c3fda. Live check per §4: two dashboards, two users, one
import on A, only A sees it.

## 9. P1 closed (lead, 2026-10-20 13:45Z)

rag-widget `feat/issue6-ws-owner-scoping` code `953d3dc` (8 files, +595/−226: `statusController.ts` — every kind through one
`deliverToOwner(kind, ownerUserId, payload)` that drops and warns when the owner is unknown and sends only to open connections whose
authenticated `userId` matches; the owner supplied by `videoProcStatusSubscriber.ts`, `transcriptMemoryService.ts` and, per R1,
`cacheImportWorker.ts`; +4 test files), branch tip `b0c3fda` (docs-only). Builder: tsc clean, lint 0/1168, jest 1936/13/0 (+44).
Reviewer (row `qitem-20261020133444-fb967b6a`): same, plus a twelve-kind WebSocket isolation test and the full emitter trace. Lead's
independent run (throwaway worktree, sequenced): lint **0 / 1168**, tsc **exit 0**, jest **118 suites / 1936 passed / 13 skipped /
0 failed**. Code read: the only remaining loop over connections is inside `deliverToOwner`; the other `ws.send` calls are
per-connection auth replies. **Closed.** Not verified: live two-user isolation. Deploy = api-service image from `953d3dc`, rollback
tag `pre-issue6`; live check needs the owner: two dashboards signed in as the gmail and gannsystems users, one import on one of them,
only that dashboard shows the progress.

**Live check (2026-10-21, owner):** passed. A video processed from one account; the other account's open dashboard showed no
updates. GitHub #6 closed.
