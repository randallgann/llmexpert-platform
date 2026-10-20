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
