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
