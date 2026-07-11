# Run Log — gsd-loop-knowledge-context

Chronological, honest log of the third loop: driving GSD in the `rag-widget` sub-repo to finish v1.4
Phase 21, then run the v1.5 Knowledge Context Refactor (KC-1..KC-4) from `../KNOWLEDGE_CONTEXT_ROADMAP.md`.
Append only; do not tidy. This cycle: watch the deploy boundary, the chat-copilot park, and the locked
D-01..D-08 decisions.

---

## 2026-07-11 — Setup

- First loop in the `llmexpert-platform` repo. Structural difference from the two gannsystems loops:
  the harness lives here, but GSD lives in the **`rag-widget` sub-repo** (separate git repo,
  `github.com/randallgann/rag-widget`), and code lands on **per-phase branches** there (house rule).
- rag-widget GSD is mid-milestone: v1.4 at 83% (Phase 20 done, Phase 21 pending).
- Operator decisions: (1) **finish v1.4 Phase 21** (RETR-01..03) before v1.5; (2) **loop stops before
  deploy** — it delivers code + tests + Docker-validated migrations committed to the per-phase branch;
  the operator runs the Vultr rollout, the real migration/backfill, and live verification.
- Built the ring in `loop/knowledge-context/`: `gate-policy.md` (deploy/chat-copilot/prod-migration
  hard-stops, D-xx HALT, INV-KC byte-parity, deploy boundary), `STATE.md` (phase queue), this log,
  `README.md`.
- Carried the resume-across-sessions rule forward from the assistant-chat loop (the outer frame
  evaporates on /clear unless re-invoked; reconcile the ledger first).

### Next
- Start the loop from inside `rag-widget` (see `loop/knowledge-context/README.md`). First action:
  finish v1.4 **Phase 21** (`/gsd-plan-phase 21` if unplanned → `/gsd-execute-phase 21` →
  `/gsd-verify-work`), then `/gsd-complete-milestone` v1.4, then scaffold v1.5 from the roadmap.

---

## 2026-07-11 — Run 1 (loop invoked from rag-widget)

### Ledger reconciliation (first act, per README resume rule)

Checked ledger against reality before touching GSD:

- rag-widget: clean on `main` @ `b3352f6`; no per-phase branch cut yet. GSD `.planning/STATE.md` =
  v1.4, 83%, "Phase 20 Plan 04 complete." Ledger agreed with git. **No drift; nothing to fix.**
- harness repo: on `loop/knowledge-context` @ `f03ff36` (harness commit only).
- **Phase 21 is unplanned** — `.planning/phases/` holds only `19-*` and `20-*`. No `21-*` directory,
  ROADMAP §Phase 21 says `**Plans**: TBD`. So the queue's item 0 needs `/gsd-plan-phase 21` first.

### Baseline recorded (README step 2 — required before KC-1, done now while on clean main)

INV-KC's "no NEW failures" is now measurable. Exact state of `main` @ `b3352f6`:

**`npm test` → 2 suites failed, 3 tests failed, 543 passed (559 total), 13 skipped.**

1. `tests/unit/api/controllers/webhookController.test.ts` — **suite fails to run** (7 TS errors, not
   assertion failures): 5× `TS2345 Argument of type 'undefined' is not assignable to parameter of type
   'never'` (`mockResolvedValue(undefined)` at :93, :124, :152, :182, :223) and 2× `TS18046 'updateData'
   is of type 'unknown'` (:219, :260).
2. `tests/unit/services/transcription/transcriptMemoryService.test.ts` — **3 failing tests** (this is
   the file KC-1 edits, so the names are pinned exactly):
   - `updateWidgetQdrantStatus › processTranscript - calls updateWidgetQdrantStatus on success › finds widget via channel and updates status after video import`
   - `updateWidgetQdrantStatus › processDocument - calls updateWidgetQdrantStatus on success › finds widget via folder→channel and updates status after document import`
   - `updateWidgetQdrantStatus › processTranscript - UUID-first routing (MULTI-04) › routes via Video.findByPk when video_id is a UUID and does NOT call findVideoByYouTubeId (findOne)`
   (the other 6 tests in that suite pass)

**`npm run lint` → 1017 problems: 40 errors, 977 warnings.** (Roadmap §8 said "~40" — confirmed.)

Both numbers match roadmap §8's claimed baseline, so §8 is trustworthy on this point. Do not chase
these; hold the line at "no new."

### GATE FIRED — Phase 21 is a chat-copilot phase. PARKED, not executed.

Before planning queue item 0 (v1.4 Phase 21 — Retrieval Depth & Citations, RETR-01..03), checked it
against `gate-policy.md` as the algorithm requires. It collides head-on with the chat-copilot hard stop.

Ran a read-only ownership audit of both repos, per success criterion. **0 of 4 criteria are achievable
in rag-widget alone.** Evidence:

| # | Criterion (RETR) | Owner | Evidence |
|---|---|---|---|
| 1 | 20–30 chunks vs "small top-K default" | chat-copilot | real cap is `Agents/AgentMemoryPlugin.cs:230` `int tokenBudget = 4000` + truncation loop `:232-238`; raw limits are already `-1` (`:208`, `Extensions/KernelMemoryClientExtensions.cs:94`). Thresholds `:206` (0.3f), `:318-342`, `Options/PromptsOptions.cs:53` (0.66F). `ChatCopilotAgent.cs:211` literally documents "limit: number of results (default 3)". No such knob exists anywhere in rag-widget. |
| 2 | ≥2 retrieval passes | chat-copilot | agent-loop behavior: `ChatCopilotAgent.cs:159` `FunctionChoiceBehavior.Auto()` + `BuildAgentInstructions:167-216` (which never asks for a follow-up pass). C#. |
| 3 | In-line citations (title, channel, timestamp) | chat-copilot | `AgentMemoryPlugin.ProcessAndFormatMemories:224-316` formats `[TranscriptContent] {text}` with **no** title/channel/timestamp; `CitationSource` carries only SourceName/Link/Relevance. `channel_name` exists at ingest (`Models/Request/ImportContentRequest.cs:51`) but is never projected into the prompt. |
| 4 | DIAG confirms chunk counts + multi-pass | chat-copilot | DIAG lives only in `Plugins/Chat/QdrantDiagnostics.cs` + `KernelMemoryRetriever.cs:121,223,263`, and `KernelMemoryRetriever` is instantiated **only by ChatPlugin** (`ChatPlugin.cs:118`), *not* by the agent. **The agent path emits no DIAG at all today** — criterion 4 needs new instrumentation, not tuning. |

rag-widget has no agent retrieval path at all: widget chat proxies to chat-copilot's non-agent
ChatPlugin (`widgetService.ts:255`), and `v1QueryService.ts:42,51` says outright that retrieval "is
upstream (widgetService → chat-copilot → Qdrant)". Zero `DIAG` matches in `rag-widget/src`. This is
consistent with Phase 20, whose plan 04 landed **in the chat-copilot repo** (`20-04-SUMMARY.md:23-31`).

**Gate:** `gate-policy.md` hard-stop row — "Editing `chat-copilot/` (or any change requiring it) →
HARD STOP · park · surface"; and escalation row — "A change that appears to require touching
chat-copilot → HALT · surface the conflict." Hard stops are explicitly *not* auto-answerable even
unattended. **Did not plan, did not execute. Parked.**

**The ambiguity the operator has to resolve (flagged, not self-resolved):** the hard stop's stated
reason is "*out of milestone scope, §8*" — but §8/D-01 of `KNOWLEDGE_CONTEXT_ROADMAP.md` scopes the
chat-copilot freeze to the **v1.5** milestone ("No chat-copilot code changes in this milestone (phases
1–4 are rag-widget only)"). Phase 21 belongs to **v1.4**, a different milestone. So the ban may have
been written for the KC phases and over-applies to Phase 21 — or the operator may have genuinely meant
"no chat-copilot for this whole loop," in which case Phase 21 simply cannot be a loop phase. Only the
operator can say which. The loop does not get to decide this for itself.

Also relevant to the decision: Phase 21 would carry a **chat-copilot** build+rollout (not just the
api-service deploy the boundary assumes), and Phase 20 still has **4 open interactive UAT items**
(`20-VERIFICATION.md`) that were never closed.

**Loop is blocked on queue item 0 and awaiting an operator ruling.** Note that KC-1 (queue item 1) is
pure rag-widget and fully in-scope — the loop can run it immediately if Phase 21 is skipped/deferred.
