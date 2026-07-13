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

### Operator ruling: (A) skip Phase 21, run KC-1

Phase 21 stays parked, v1.4 stays open at 83%, chat-copilot freeze stands unchanged. This is the path
roadmap §10 explicitly sanctions ("Phase 21 … still pending — finish **or explicitly park it first**").

### v1.5 scaffolded — with one deliberate deviation from the stock GSD workflow

Cut branch `feat/v15-kc1-resolver` off main. Seeded `REQUIREMENTS.md` (KC-01..KC-24) and `ROADMAP.md`
(phases 22–25) from spec §6/§7; updated `PROJECT.md`; switched `STATE.md` to v1.5 via
`gsd-sdk state.milestone-switch`.

**Deviation (deliberate, and the loop should keep doing this):** the stock `/gsd-new-milestone`
workflow calls `gsd-sdk query phases.clear --confirm` at step 6. Here that would have **deleted the
Phase 19/20 artifacts unarchived** — because we are intentionally NOT completing v1.4 first, and
`init.new-milestone` reported `phase_archive_path: .planning/milestones/v1.3-phases`, i.e. the archive
target still points at **v1.3**. So the cleanup would have either destroyed or mis-filed v1.4's work,
including `20-VERIFICATION.md` and its **4 open interactive UAT items**. Skipped that step; phases 19
and 20 verified still present afterwards. Everything else in the workflow ran normally.

Second, smaller fix: GSD's roadmap parser didn't recognise `**Phase 22 (KC-1): …**` — `phase_found`
came back false. Renamed the headings to the house format `**Phase 22: …**` (KC-n noted in the body
instead) and it resolved. Worth remembering: **GSD's phase-title regex is strict.**

Note `.planning/` is **gitignored** in rag-widget and GSD's `commit_docs` is `false` — planning docs
are deliberately untracked here, so there is nothing to commit for the scaffold. This ledger is the
durable record.

### Phase 22 (KC-1) planned — 4 plans

Research is disabled in GSD config and the spec pre-answers the design, so: planner → plan-checker.
Plans follow the spec's suggested split: 01 resolver module + KC-06 rule tests + KC-05 guardrail ·
02 widgetService/kernelService/intentClassifier/companyDataAgent (incl. the async ripple + dead-code
deletion) · 03 transcriptMemoryService/channelService/folderController/demoWidgetService/videoController ·
04 the F-01 session-contextId fixes + integration test.

**Ground truths I verified myself before trusting the plans** (the spec warns its line numbers drift —
they had):

- **14** `cc-${` literals across **7** files (spec said "18 construction sites"; the file set is what
  matters). Line numbers already moved: dead code is at `widgetService.ts:94`/`:782`, not the spec's
  `:105`/`:788`.
- **Dead-code claim confirmed:** `widgetService.getCollectionName:94` and `getWidgetCollectionName:782`
  genuinely have **zero callers** — the calls at `kernelService:585`, `:900` and `companyDataAgent:49`
  all bind to *kernelService's* twin, not widgetService's. Safe to delete (KC-02).
- **The async ripple is real:** `src/services/usp/agents/companyDataAgent.ts:49` calls
  `kernelService.getWidgetCollectionName(widget)` synchronously; it must gain `await`. (Spec wrote the
  path as `usp/agents/…`; it's actually `src/services/usp/agents/…`.)

**Planner found something genuinely load-bearing (good catch, not a D-xx conflict).** It read
chat-copilot's `QdrantCollectionName.cs` read-only and noticed chat-copilot runs `NormalizeId` on each
id — **every non-alphanumeric char becomes `-`** — whereas rag-widget today does no normalization. It
mirrors `normalizeId` into the resolver. I checked whether that can change any *existing* name and it
cannot: every real input is already `[a-z0-9-]` — `users.id` is a **UUID**, `channel.id` is a UUID,
folder/widget slugs come from slugify (`[a-z0-9-]`), the literals are `'default'`/`'memory'`, and
`DEMO_ACCOUNT_ID` defaults to the UUID `00000000-0000-0000-0000-000000000001`. So normalization is the
**identity function** on all live data: byte-parity holds (INV-KC ✓), nothing renames (D-07 ✓), and the
latent divergence is closed for any future non-alphanumeric id. This *implements* D-01/D-02 rather than
contradicting them, so no HALT.

**Planner also surfaced a §6 conflict instead of improvising** (which is what the spec's preamble asks
for): the call-site table says convert `src/services/chat/chatService.ts`, but that file **ships in the
browser bundle** (`webpack.config.js` entry `src/views/index.tsx` → `WidgetChatInterface.tsx:7` imports
it), so importing the resolver would drag Sequelize/`pg` into `public/js/bundle.js`. I verified this
independently. It holds **zero** `cc-${` literals, so D-03 is untouched — this is a §6-table conflict,
not a locked-decision conflict. The F-01 fix is relocated to its server-side caller
(`persistentChatService`, which passes no `contextSlug` and therefore falls back to the raw channelId —
the same bug), so KC-03 is still satisfied; `npm run build` is the gate. **§6 should be amended.**

### 🛑 HALT — plan-checker found an INV-KC byte-parity break. Loop stopped.

Ran the plan-checker gate (`plan_checker_enabled: true`). It confirmed all four of my ground truths and
found the plans "unusually well-grounded" — **but returned 2 BLOCKING issues**, and one is the exact
thing INV-KC exists to catch.

**B-2 (the blocker):** the spec's `resolveForWidget` returns **`widget.userId`**. The code it replaces —
`transcriptMemoryService.processWidgetContent` — uses the **Pub/Sub message's `user_id`** on the
standalone path (`let effectiveUserId: string = user_id;`, reassigned to `channel.userId` **only** in the
channel-bound branch). I verified this in the source. Consequences of following the spec literally:

1. **Silent rename → orphaned vectors (D-07 violation).** Any standalone widget where
   `widget.userId != message.user_id` gets a different collection name; its existing vectors become
   unreachable. D-07 forbids exactly this.
2. **Throws on a nullable column.** `widgets.user_id` **is nullable** (`Widget.ts:78`
   `public userId!: string | null`; added by a later `ALTER TABLE` + backfill). Today such a widget
   ingests fine off the message's `user_id`; under the spec's resolver it throws and strands the import.

The spec is **internally inconsistent** here, which is why it can't be settled by the loop: **D-04** says
resolution rules are "preserved exactly" and KC-1 is behavior-preserving *except* F-01/F-02/F-05 (and this
path is **not** one of them) — but **§6's literal API** mandates `widget.userId`. Both cannot hold; a
locked decision (D-04/D-07) is on one side and a non-locked API sketch on the other.

Gate policy names this precisely: *"a resolver change that would alter a produced collection name for any
existing input (breaks INV-KC byte-parity) → **ESCALATE · confirm before it lands**."* I escalated with a
recommendation (option A: preserve today's behavior, message `user_id` authoritative on that path,
resolver takes an explicit override, log drift). **The operator chose to treat it as a D-xx conflict →
HALT for human review**, which is the more conservative call and squarely within §10.4.

**B-1 (also blocking, but routine — folds into the replan):** success criterion 4 has **zero automated
coverage**. `contentSourceService.delete` is the *sole* implementation of SC-4/F-02 and no test exists.
Worse, its widget `include` projects only `['id','qdrantCollectionName','userId']` — **without adding
`channelId` and `slug`, the resolver sees a null `channelId` and treats a channel-bound widget as
standalone, re-introducing F-02 through the fix itself.** The spec's SC-4 explicitly demands a unit test;
the plans delivered only the log-inspection half. Plus S-1..S-4 (a missed live test suite
`transcriptMemoryService.enrichment.test.ts`; two `grep -c … | grep -qv` verify commands that pass when
only *one* file is clean; an unaddressed inner null-guard; a transient guardrail red inside 22-02).

### State at stop

- **No KC-1 code was written or committed.** Branch `feat/v15-kc1-resolver` @ `cb11fd0` holds the v1.5
  planning scaffold **only**; working tree clean. The 4 plans exist on disk (`.planning/` is gitignored).
- v1.4 Phase 21: parked. v1.5: scaffolded. Phase 22: planned, plan-checked, **not executed**.
- Full write-up for the human: **`HALT-kc1-userid.md`** (the fork, the evidence, 3 options, and the two
  §6 amendments needed).

### Next (for whoever resumes)

1. Decide the `userId` question (A preserve / B follow-spec / C audit-then-B) and **amend §6**.
2. Also amend §6's call-site table for the `chatService.ts` browser-bundle conflict.
3. Replan Phase 22 folding in B-1 + S-1..S-4, then re-invoke the loop (re-read README + gate-policy +
   STATE first — the outer frame evaporates on /clear).

---

## 2026-07-11 — Run 2 (HALT resolved; parked at the audit gate)

Reconciled first: rag-widget `feat/v15-kc1-resolver` @ `cb11fd0` (planning scaffold only, **zero code
commits**), harness @ `4982643`. Ledger matched git exactly. No drift.

### Operator ruling — Option C (audit, then follow §6 literally)

Detail in **`KC1_USERID_DECISION.md`** (§6 recommendation + §8 amendments, now binding).

**The decision doc found the thing both of my original options missed, and it's the important part of
this whole phase.** I had framed the fork as two-way — message `user_id` vs `widget.userId`. The real
answer is a **third source of truth: the stored `widget.qdrant_collection_name` column**, and it is what
actually protects existing data.

I verified the finding in code and it holds: `adoptDemoContent` (`demoWidgetService.ts`) re-keys
`Widget.userId` **and** `ContentSource.userId` to the adopting user, but **deliberately never touches
`qdrantCollectionName`** ("so adoption needs no rename"). So every **adopted demo widget** permanently has
`widget.userId ≠ the userId embedded in its collection name` (which stays `DEMO_ACCOUNT_ID`). Those
widgets keep working today **only** because reads consult the stored column first.

Consequences worth writing down:

- **Neither Option A nor Option B protects adopted demos — stored-column precedence does.** A converted
  call site that recomputes instead of reading the stored name would query an **empty collection** and
  silently lose the user's demo content. That is the D-07 trap in this phase, and it is now success
  criterion 5 with its own regression test.
- **The audit cannot use `content_sources.user_id` as ingest-time provenance** — adoption re-keys that
  too, so it would miss the entire divergent class. It must compare against the **stored collection-name
  prefix**. The decision doc caught this; a naive audit would have produced a confident false PASS.
- Also per the doc's Finding 1: `validateWidgetAccess` already forces message `user_id == widget.userId`
  for every **API-reachable** ingest, so A and B are byte-identical for all future traffic anyway. The
  residual risk is purely historical rows — exactly what the audit measures.

Ruling as implemented: `widget.userId` wins; **no** message-userId override; throws on null (matching the
read paths); stored column beats computed everywhere, with `context-drift {widgetId, stored, computed}`
logging; null backfill stays in KC-2; **the audit is a KC-1 entry gate**.

### Spec amended (§6 ×4)

(a) stored-column precedence + drift logging as part of the resolver contract, with the adopted-demo
rationale written in so nobody "simplifies" it away; (b) `chatService.ts` row marked **DO NOT CONVERT**
(browser bundle) with the F-01 fix relocated to `persistentChatService` and `npm run build` as the gate;
(c) **new row** for `contentSourceService.delete` incl. the `channelId`+`slug` projection fix and the
mandatory SC-4 unit test; (d) the audit recorded as the entry gate.

### Audit artifact authored (operator-only)

`22-AUDIT.sh` — read-only: Q1 divergent standalone widgets, Q2 null-userId standalone, Q3 standalone with
no stored name, Q4 live Qdrant `cc-*` collection list, plus explicit pass conditions and an explicit
"ANY FAIL → HALT, fall back to Option A" instruction. **It needs prod Postgres/Qdrant via `kubectl` —
a hard stop for the loop — so the operator runs it.**

**One real trap I caught while writing it:** `database/init.sql:97` declares `channel_id UUID NOT NULL` in
the original `CREATE TABLE widgets`. Had that still held, every `channel_id IS NULL` predicate in the audit
would have matched **zero rows** and reported a confident **false PASS** on all three conditions. It's
fine — `init.sql:706` later does `ALTER TABLE widgets ALTER COLUMN channel_id DROP NOT NULL` — but the
audit's validity rests on that, so it's now recorded here rather than assumed.

### Phase 22 replanned, then parked

Replanned with the ruling + B-1 (the `contentSourceService.delete` projection fix + SC-4 test — without
`channelId`/`slug` in the `include`, the resolver misreads a channel-bound widget as standalone and
**re-introduces F-02 through the fix itself**) + S-1 (the missed live suite
`transcriptMemoryService.enrichment.test.ts`, whose fixtures deliberately diverge the two userIds, so its
expected names legitimately change under the new rule) + S-2/S-3/S-4.

**Execution is NOT started.** Per the ruling, the audit is a phase entry gate: the loop stops here and
waits for the operator's results.

**A refinement the replan got right, worth pinning — stored-column precedence is NOT blanket.** The
ruling says "stored beats computed." Applied naively that would have **preserved F-05**. The plans split
it by widget kind, which is correct:

| Widget kind | Which name wins | Why |
|---|---|---|
| **Standalone** | **stored** `widget.qdrantCollectionName` | This is the adopted-demo shield. The stored `cc-{DEMO_ACCOUNT_ID}-…` name is *right*; the computed one points at an empty collection. |
| **Channel-bound** | **computed** (the channel's collection); stored disagreement logs `context-drift` | A widget-slug stored name on a channel-bound widget **IS the F-05 bug** (`createKernelForWidget` persists one onto *any* widget) — **no data ever lived there**. Honoring it would keep F-02/F-05 alive through the fix. |

So: stored-first protects real data (demos); computed-first fixes the bug (channel-bound). Getting this
backwards in either direction breaks something — worth remembering when KC-2 generalizes the rule.

### Next
- **Operator:** run `22-AUDIT.sh`, report Q1/Q2/Q3.
- **All three pass →** loop executes Phase 22 (Option B stands).
- **Any fail →** HALT; fall back to Option A with the evidence.

---

## 2026-07-11 — Run 3 (audit gate PASSED; Phase 22 executing)

Operator authorized the loop to run the read-only audit itself (`kubectl exec … psql -c 'SELECT …'` +
a Qdrant `GET /collections`; no writes, no DDL, no rollout/apply — so not a deploy hard-stop).

### ✅ Audit: PASS on all three conditions — but not for the reason anyone expected

**Q1 = 0 rows · Q2 = 0 · Q3 = 0 rows.** Full record: `22-AUDIT-RESULTS.md` (force-added to git — see below).

**The `widgets` table is EMPTY in prod.** 0 widgets, 0 content_sources — against an unmistakably live DB
(4 users, 4 channels, 4 folders, **2,429 videos**, 9 chat_sessions). So the entire widget divergence
class — **adopted demos included** — does not exist. The D-07 risk that triggered the HALT is
**empirically zero**. Option B is byte-safe by vacuity for widgets.

The stored-column shield is still correct to build: the demo/adoption flow is live *code*, one signup
away from creating the class. But nothing currently depends on it, which is worth knowing.

**Live data is channels, and KC-1 reproduces all of it byte-identically.** All 4 channels are foldered
(0 folderless), so the resolver yields `cc-{userId}-{folder.slug}-default` — matching all 4 live Qdrant
collections (+2 `-memory`) exactly. **INV-KC holds for 100% of live data.**

### Two audit bugs that each would have produced a confident FALSE PASS

Both are now fixed in the script, and both are the reason I cross-checked instead of trusting a clean
first result:

1. **Wrong DB name** — it's **`youtube_rag`**, not `ragwidget`. This one failed loudly (`FATAL: database
   "ragwidget" does not exist`), so it was harmless.
2. **Silent Qdrant failure — the dangerous one.** `wget` does not exist in the qdrant image, and I had
   piped stderr to `/dev/null`. Q4 returned an **empty collection list that read as a perfectly clean
   PASS.** Had I accepted it, I'd have "proven" there were no orphan collections while in fact never
   querying Qdrant at all. Must fetch via `curl` **from the api-service pod**.

Third trap, avoided: the default kubectl context is the **dormant GKE SIT cluster** (per project memory,
Vultr is the only live env). Auditing it would have returned confident answers about a dead cluster.
Must use `KUBECONFIG=~/.kube/vke-prod-config`.

Also caught at authoring time: `init.sql:97` declares `widgets.channel_id NOT NULL`; had `:706` not
later dropped that constraint, every `channel_id IS NULL` predicate would have matched zero rows —
a *fourth* false-PASS route. Three of the four ways this audit could have lied were about **returning
empty and calling it clean**.

### 🔴 Bonus finding — F-01 is live in production

2 of 9 `chat_sessions` store a **raw `channelId`** as `context_id` instead of the folder slug `claude`.
Those sessions query `cc-{userId}-{channelId}-default` — a collection that **does not exist** in the
Qdrant list. **They retrieve nothing today; they are silently broken.** So KC-03's fix is confirmed
load-bearing rather than theoretical, and **KC-12** (legacy session repair, Phase 23) has a bounded,
known workload: **exactly 2 rows.**

Pre-existing orphan collections documented (one from a deleted channel, one from a deleted user, plus
test fixtures) — not KC-1 regressions; cleanup is out of scope (D-07).

### Execution (waves 1–2 done, 3–4 running)

- **22-01** — resolver + KC-05 guardrail + KC-06 tests. Baseline held: **3 failures (the same 3)**,
  passing 543 → **586**. Executor caught a real trap: the plan's house-style `as unknown as jest.Mock`
  makes `mockResolvedValue`'s arg infer as `never` — **the exact compile failure that keeps
  `webhookController.test.ts` red in the baseline**. Writing the plan literally would have added a new
  broken suite. Fixed with typed generics.
- **22-02** — kernelService/widgetService/intentClassifier/companyDataAgent conversions, dead code
  deleted, and the **B-1 fix**: `contentSourceService.delete`'s widget projection now includes
  `channelId` + `slug`, so a channel-bound widget can no longer be misread as standalone. Its two pinning
  tests were genuinely **RED** against the old projection. Both persist sites now write through the
  precedence rule. Still **3 failures (same 3)**, 595 passing.
- **Force-added the audit record to git.** `.planning/` is gitignored here, so `22-AUDIT-RESULTS.md`
  would have been lost — and it is the **D-07 gate record for a gated phase**. Now tracked.

### Housekeeping flag

`gsd-sdk`'s state handlers could not parse this repo's hand-authored `STATE.md` and wrote **nonsense
progress** (`total_phases: 7, completed_plans: 7, percent: 70` — numbers corresponding to nothing in
v1.5). The executor hand-corrected it. Worth fixing the STATE.md format or the handler before it
silently corrupts progress again. It recurred in 22-03/22-04 (`state.advance-plan` and
`state.update-progress` both errored, and one run left the **milestone** `status: completed` — which
would have told the next session all of v1.5 was done when only Phase 22 is). Each executor caught and
corrected it, but this is a live footgun.

### ✅ Phase 22 (KC-1) LOOP-COMPLETE — verifier 11/11 PASS

All 4 waves executed. **18 commits on `feat/v15-kc1-resolver`, tree clean, not pushed.**

**INV-KC held exactly:** the 3 test failures are **the same 3 by name** (not merely the same count),
passing went 543 → **605** (+62 new tests), lint is **40 = baseline**, `chat-copilot/webapi/` untouched,
no migration, no slug change. `npm run build` passes and the resolver is **absent from `bundle.js`** —
so Amendment 2's `pg`-in-the-browser hazard was real but did not materialize.

**The verifier was adversarial and it paid off.** It refused to trust the summaries and enumerated the
`ChatSession.create` sites itself — finding **3 in `widgetService.ts` (493/547/997) that no plan
mentioned**. All three already routed through the resolver, so F-01 is genuinely closed rather than
closed-where-we-happened-to-look. It also confirmed the byte-parity oracle is an **independent local
port** of the C# (`test:87-94`), not an import of the resolver — otherwise the parity test would have
been testing nothing.

**Things the executors caught that the plans had wrong (all fixed correctly, none papered over):**

1. **22-01:** the plan's own house-style `as unknown as jest.Mock` makes `mockResolvedValue`'s arg infer
   as `never` — **the exact compile failure that keeps `webhookController.test.ts` red in the baseline.**
   Following the plan literally would have added a *new* broken suite. Fixed with typed generics.
2. **22-03:** a 4th failure appeared because a fixture had **no `userId`** and the resolver correctly
   throws for a standalone widget with a null userId — precisely the consequence the ruling predicted.
   It fixed the **fixture**, not the service, instead of quietly restoring a `user_id` fallback.
3. **22-04 (the best catch):** the plan named only the two *write* args in `persistentChatService`. But
   `getOrCreateChatSession` also **reads** via `getChatSessionsByChannel`, which took no `contextSlug`.
   Fixing only the writes would have **created the session under the folder slug and then looked it up
   under the raw channelId — never finding it, and minting a duplicate session on every call.** Worse
   than not fixing it. Both sides now agree.

**Non-blocking caveat to carry into Phase 25:** the goal's literal phrase "exactly one implementation of
context resolution" isn't true of the whole repo — `src/views/channels/chat.tsx:308,474`,
`detail.tsx:1165,1177` and `WidgetChatInterface.tsx:334` still restate `folder?.slug || channelId`.
They're outside the spec's §3.2 inventory (which scopes KC-02), excluded by the same webpack constraint
that exempts `chatService.ts`, hold zero `cc-${`, and are behaviorally identical — so not a regression,
but they are the last copies of the rule. Track them in the Phase 25 frontend work.

**Non-breach, recorded for honesty:** `chat-copilot` has an uncommitted modification to
`.planning/todos/completed/002-phase-02-review-followups.md`. It is **not ours** — it documents
chat-copilot's own Phase-02 code-review fixes (MD-01/LO-01/NIT-01, five C# commits, a `dotnet build`),
none of which any loop agent did. **`chat-copilot/webapi/` is untouched.** Left exactly as found rather
than "tidied" — it's the operator's work, not the loop's.

### 🔧 Fixed the gsd-sdk state footgun (before starting KC-2)

The footgun had already fired. By the end of Phase 22, `.planning/STATE.md` read:

```yaml
status: completed          # ← the MILESTONE, not the phase
total_phases: 7            # v1.5 has 4
completed_phases: 3
total_plans: 10
percent: 100               # ← "v1.5 is done"
```

**It was claiming the entire v1.5 milestone was finished when 1 of 4 phases is done.** A fresh session
would have read that and skipped KC-2, KC-3 and KC-4 outright. This is the exact class of silent
corruption the loop exists to catch, so it was worth stopping to fix.

**Root cause (in `gsd-sdk`'s `extractCurrentMilestone`, verified by calling it directly rather than
reading the code and guessing):** the current-milestone slice starts at the `### v1.5 …` heading and
runs until the next heading that *names a different version* or *carries a status emoji*. Crucially,
`## Phase Details` is **deliberately exempt** from being a boundary (a guard added so that a phase
titled e.g. `### Phase 12: v1.0 Tech-Debt Closure` isn't mistaken for a milestone). With one **shared**
`## Phase Details` section for all milestones, the v1.5 slice therefore ran to **EOF** and swallowed
v1.4's `### Phase 19/20/21` headings. `getMilestonePhaseFilter` returned `phaseCount: 7` and counted
phases 19+20's PLAN/SUMMARY files into v1.5's progress — which is precisely where `7 / 10 / 100%` came
from.

**It only ever worked by luck.** v1.4 used to be the *last* milestone, so the shared details section
happened to contain only its phases. **Leaving v1.4 open — which we did deliberately, to protect
Phase 21 and its 4 open UAT items — is what exposed it.** In other words the loop's own (correct)
decision to not archive v1.4 is what tripped a latent bug.

**Fix (ours, not the SDK's — no upstream patch needed):**
- `ROADMAP.md`: nest each milestone's phase details **under its own milestone heading**, ordered
  oldest→newest, and demote phase headings to `#### Phase N:`. They're still matched by the SDK's
  `#{2,4}\s*Phase` regex, but `####` is **no longer eligible to be a milestone boundary** (`^#{1,3}`).
  Verified by calling the SDK: `phaseCount` 7 → **4**, dirs 19/20 now excluded, dir 22 included, and
  phases **21/22/23/25 all still resolve** (so the parked v1.4 phase wasn't orphaned).
- `STATE.md`: `state.advance-plan` errored because it parses `Plan:` as `N of M` and our free-text
  `Plan: 22-04 complete…` gave `NaN`; `state.update-progress` errored because it looks for a **body**
  `**Progress:**` line and we only had a YAML `progress:` block. Both now present; both handlers run
  clean (`advance-plan` correctly reports `last_plan → ready_for_verification`).

**One residue, documented rather than fought:** `progress.percent` is **plan-scoped**, so it recomputes
to `100` — meaning "100% of the *planned* plans are done", and Phase 22 is currently the only planned
phase. `completed_phases: 1 / total_phases: 4` is the honest milestone signal. A warning block in
STATE.md's Current Position now says so, since the SDK owns that field and will stomp any hand-edit.

### Next
- **Operator deploy gate for Phase 22** (loop must not do these): build + push image →
  `kubectl rollout restart deployment/api-service` → run the 4 runtime `human_items` in
  `22-VERIFICATION.md`. **Note item (2): the 2 pre-existing broken `chat_sessions` rows must be
  UNCHANGED** — Phase 22 fixes the write path only; repairing them is KC-12 (Phase 23). And item (3)
  has no live data to exercise yet (prod has 0 widgets).
- Then: **KC-2 / Phase 23** — materialized identity, migration `013`. It now has a *known* workload:
  the audit found exactly **2** legacy `chat_sessions` rows for KC-12 to repair.


---

## 2026-07-11 — Run 4 (KC-2 / Phase 23 — Materialized Context Identity)

### Branching deviation (flagged, not silent)

House rule §8 is "one phase per branch/PR **off main**." That is **impossible** for KC-2: it extends
KC-1's resolver, and KC-1 is **unmerged** (main has no resolver). So `feat/v15-kc2-identity` is
**stacked on `feat/v15-kc1-resolver`**, not cut from main. Standard stacked-PR practice; the operator
should merge KC-1 first. Recording it rather than quietly breaking the house rule.

### D-07 pre-verified against live prod BEFORE writing the migration

Ran a read-only dry-run of `013`'s backfill (`SELECT` only) — `23-PROD-DRYRUN.md`. It produces exactly:

```
cc-42e73aa9…-claude-default
cc-88707cd5…-claude-default
cc-88707cd5…-ai-news-strategy-daily-nate-b-jones-default
cc-42e73aa9…-ai-news-strategy-daily-nate-b-jones-default
```

**All four match the live Qdrant collection list byte-for-byte.** So the migration genuinely *records*
truth and moves nothing — D-07 evidenced *in advance* rather than hoped for. Schema assumptions also
confirmed: the `folders.id = channels.folder_id` join is `uuid`↔`uuid`, and `chat_sessions.context_id`
is `varchar` while `channel_id` is `uuid`, so the `c.id::text` cast **is** required.

Expected blast radius when the operator applies `013` (assert post-deploy): **4** channel rows
backfilled · **0** widget repairs (prod has no widgets) · **exactly 2** `chat_sessions` repaired (the
other 7 already correct and must be untouched) · `channels WHERE context_id IS NULL` → **0**.

### 🔴 The planner caught something that would have DESTROYED DATA

KC-10 (spec §6) says destructive paths that "silently skip on a null `widget.qdrantCollectionName`"
should **"fall back to the resolver instead of skipping."** Applied literally to
`demoWidgetService.cleanupExpiredWidget`, that is catastrophic — I verified the code
(`demoWidgetService.ts:253-257`): that path issues a **whole-collection
`DELETE /collections/{name}`**, not a filtered points-delete. A widget carrying a `channelId` would
resolve to the **channel's** collection and **drop an entire knowledge base** — a D-07 violation
committed *by the fix itself*. (The `isDemo` gate makes it unlikely, but nothing enforces that a demo
widget has no `channelId`.) The plan now requires an explicit `channelId` **refusal guard** plus a test
asserting no DELETE fires. The other three KC-10 sites are filtered points-deletes or read-only, so a
plain resolver fallback is safe there.

**This is the second time the spec's own instruction, followed literally, would have caused harm** (the
first: §6's `chatService.ts` row, which would have dragged `pg` into the browser bundle). The spec is
excellent but it is not executable-as-written; the "stop and surface rather than improvise" rule in its
preamble is earning its keep.

### Other planning notes

- **The spec's migration sketch is malformed SQL** — `UPDATE channels c … FROM channels c2 LEFT JOIN …`
  is a broken self-join. The plan says so and supplies the correct shape instead of letting an executor
  copy-paste it.
- **The empty-string-slug trap** (spec flags it): TS `folder.slug || channel.id` treats `''` as falsy;
  SQL `COALESCE('',x)` returns `''`. Migration must use **`NULLIF(f.slug,'')`**. It is now an asserted
  artifact requirement *and* a mandatory seeded row in the Docker validation — no prod row exercises it
  today, which is exactly how it would otherwise ship undetected.
- **KC-09 tension resolved:** success criterion 3 wants *no* `Folder.findByPk` on a stored hit, but
  criterion 5 wants drift *detected* — and detecting drift normally means recomputing. Resolution: the
  fast path compares the two **stored** columns (`context_id` vs `qdrant_collection_name`) — zero extra
  queries — with a separately-callable full-comparison function for deep checks. Both return the
  **stored** value on disagreement (D-05) and log `context-drift`.

### 🔴🔴 Plan-checker caught a SECOND data-destroying defect — this one in KC-2's own fix

The checker returned **1 BLOCKING** + 8 should-fix. The blocker is the sharpest finding of the whole
loop so far, so it is worth writing down properly.

**The defect (B-1):** Plan 02's stored-first resolver said — if `channel.contextId` is absent, recompute
it from the folder and **persist it back**. But **Sequelize returns `undefined` for any column that was
never SELECTed.** So "absent" conflates two completely different states: *there is no stored identity*
and *the stored identity simply was not loaded*.

I verified the live path myself:

```ts
// src/api/controllers/channelController.ts:425-428  — LIVE TODAY
const channel = await Channel.findOne({
  where: { id: channelId, userId: user.id },
  attributes: ['id', 'userId', 'folderId']        // <-- no context_id
});
const contextId = await widgetService.resolveChannelContextId(channel);   // -> resolveForChannel
```

**Failure sequence:** someone renames a folder (`claude` → `claude-2`). Stored truth stays `claude`,
because the vectors physically live in `cc-U-claude-default`. Then *any ordinary read* through that
projected path sees `contextId === undefined`, recomputes `claude-2`, and **writes it to the database** —
destroying the only record of where the vectors actually are. Every subsequent chat silently retrieves
from an empty collection.

That is **identity loss inflicted by the very fix meant to prevent it** — a direct violation of the
plan's own "STORED WINS. ALWAYS.", of D-05, and of D-07. It would have passed every unit test, because
no test loaded a *projected* channel.

**Fix:** the persist-back must refuse to write when the column was never loaded (guard on the attribute
actually being present in `dataValues`, not on its value being falsy); every `Channel.find*` projection
that reaches the resolver must add `contextId`/`qdrantCollectionName`; plus two tests — projected
instance ⇒ `update` NOT called, drifted full row ⇒ **stored** returned.

**Pattern worth naming, because it has now bitten twice in two phases:** *a null/undefined check that
cannot distinguish "absent" from "not fetched."* KC-1's B-1 was the same shape — `contentSourceService`'s
widget projection omitted `channelId`, so a channel-bound widget read as standalone. **Projections are
load-bearing whenever a resolver reads the row.** Plan 03 already had this discipline for widgets; Plan
02 lacked the channel analogue.

Also: the checker independently confirmed the whole-collection-DELETE guard is correct, that the other
three KC-10 sites are filtered points-deletes (safe to fall back), and that KC-12's blast radius is
exactly the 2 F-01 rows with the 7 good rows provably untouched.

Notable should-fix: **S-3** — validating "prior-release init.sql" via `git show HEAD:database/init.sql`
is a false-PASS trap: if the migration task commits first, HEAD *already contains the edits* and the
"upgrade path" test silently degenerates into the "fresh install" test. Must snapshot from
`origin/main`. That is the same *"the check returns clean because it checked nothing"* failure mode as
the audit's silent-Qdrant bug — the third instance this loop.

Plans sent back for revision.

### KC-2 wave 1 — migration `013` written and INDEPENDENTLY re-validated

I re-ran the Docker validation myself rather than trusting the executor's report. **All 31 checks pass**,
in a disposable `postgres:15` (never touched the cluster). The checks that matter:

- **The empty-slug trap holds:** a folder with an `''` slug resolves to `channel.id`, **not** `''`.
  (`NULLIF(f.slug,'')` — without it SQL and TS disagree and it ships undetected, since no prod row
  exercises it.)
- **SQL/TS `normalizeId` parity proven:** seeded slug `my_bot_v2` → `context_id` keeps the **raw**
  `my_bot_v2` (the wire contract carries raw) while the collection name normalizes to
  `cc-…-my-bot-v2-default`. SQL `regexp_replace` == TS `normalizeId`, byte-for-byte.
- **Correct rows proven physically untouched via `xmin` stability** — not merely "same value" but "never
  rewritten." That covers the already-correct widget, the already-correct chat_session, and (crucially)
  the **standalone demo widget**, which the repair must never touch (the adopted-demo shield).
- **Blast radius matches the prod dry-run:** exactly 1 of 3 seeded chat_sessions repaired (prod analogue:
  exactly 2), and the F-01-looking row whose channel is *folderless* is correctly **left alone** — that
  raw-channelId value is genuinely correct for a folderless channel.
- Idempotent second apply (no rows physically rewritten), plus rollback and clean re-apply.
- **Anti-false-PASS guard:** the "prior-release" snapshot is taken *before* the migration edits
  `init.sql`, and the script hard-fails if that snapshot already contains the `context_id` ALTER —
  closing the `git show HEAD:` trap where the upgrade test silently degenerates into the fresh-install
  test.

### KC-2 waves 2–3 — and a PRE-EXISTING silent-no-op bug found in prod

**Wave 2 (stored-first resolver + B-1 fix).** The persist-back is now gated on **attribute presence**
(`Object.prototype.hasOwnProperty.call(channel.dataValues ?? {}, 'contextId')`), not truthiness — so a
projected read can never overwrite stored truth. Both `channelController` projections now select the
identity columns. Three tests pin it, including the nastiest case: **projected AND drifted** → returns
the computed value for that one request but **writes nothing**, so stored truth survives. A full re-grep
of all 40 `Channel.find*` sites confirmed `channelController.ts:425` was the *only* projected read
reaching the resolver.

The executor also **pushed back on one of my own instructions, correctly.** I had said "record the
resolver's answer, not the caller's argument" for `updateWidgetQdrantStatus`. Wrong: the callers pass
`importResponse.collectionName` — the name chat-copilot **actually wrote to**. Since `resolveForWidget`
is not stored-first while `collectionNameForWidget` is, the two differ *by construction* for an adopted
demo widget, so my version would have made the column record a collection the import never wrote to —
the same lie-class bug as B-1. Correct behavior (now implemented): **record the real import target, log
`context-drift` on disagreement, never override.** The ingest-vs-read divergence is an explicit
KC-3/Phase 24 carry-forward, not a silent "fix."

**Wave 3 (KC-10) — and the find of the phase.** Before un-skipping the destructive paths I ran a
read-only Qdrant scroll of a live collection. The payload is:

```
payload keys : ['id', 'payload', 'tags']
tags         : ARRAY of "key:value" STRINGS —
               ["user_id:…", "channel_id:claude", "content_id:225eeabb-…", "__document_id:…", …]
```

**There is no `widget_id` anywhere — not a top-level key, not a tag.** So
`kernelService.deleteVectorsByWidgetId`'s filter `{key:'widget_id', match:{value:widgetId}}` matches
**ZERO points**. **Deleting a widget has never deleted its vectors.** The request 200s, logs success, and
removes nothing. This is a **pre-existing bug** — KC-2 did not introduce it.

Why this mattered *right now*: KC-10's instruction is "stop silently skipping — fall back so the delete
still fires." Had we un-skipped that path while keeping the broken filter, we would have shipped a delete
that **runs, logs success, passes its unit test, and deletes nothing.** The bug would have been *harder*
to see afterwards, because the skip — the one honest signal that nothing was happening — would be gone.

Fixed: the widget delete now enumerates the widget's `ContentSource` rows and deletes via the **proven**
`{key:'tags', match:{value:'content_id:<id>'}}` filter (the same shape `deleteVectorsByContentSourceId`
already uses successfully). And because *"a points-delete was issued"* is **exactly how a zero-matching
filter passes a test**, the suite now asserts the **filter shape on the wire**, not merely that `fetch`
was called.

**The whole-collection-DELETE guard** is in: `cleanupExpiredWidget` refuses on `widget.channelId` **first**,
before any resolution — skipping Qdrant entirely while still deleting the DB rows — with a test asserting
`fetch` is never called with `DELETE`. Without it, KC-10 read literally would have let a channel-bound
widget **drop an entire channel knowledge base**.

**Recurring theme, now four instances:** *the check that returns clean because it checked nothing.*
(1) the audit's silent Qdrant `wget` failure → empty list read as PASS; (2) `git show HEAD:` making the
migration upgrade-test degenerate into the fresh-install test; (3) a null-check that can't tell "absent"
from "not fetched" (B-1, twice); (4) a Qdrant filter matching zero points while its test asserts only
that a request was sent. Wave 1's executor independently arrived at the same conclusion and
**mutation-tested its own validation harness** — deliberately breaking the migration to prove each
assertion actually fails. That is the right instinct and worth institutionalising.

**Residual (surfaced, not fixed):** `deleteVectorsByWidgetId` still exists with its dead `widget_id`
filter. Nothing calls it now, but a future caller would silently delete nothing. Recommend deleting the
method or fixing its filter in a follow-up.


---

## 2026-07-12 — Run 5 (KC-3 / Phase 24 — First-Class KnowledgeContext Entity)

Branch `feat/v15-kc3-entity`, **stacked on KC-2 → KC-1** (both still unmerged).

### Spec correction, verified

KC-13 says the ADR is "the next free number in the repo's ADR sequence, **likely ADR-0024 — verify**."
**Verified: there is NO ADR sequence in this repo** — no `docs/adr/`, no ADR-format docs, no numbered docs.
`docs/` is ad-hoc named markdown. So this is the **FIRST** ADR: the plan establishes `docs/adr/` and writes
`ADR-0001`. (The spec's guess would have invented a number 23 slots into a sequence that doesn't exist.)

### Prod dry-run (read-only) — the UNIQUE constraint is the sharp edge

The backfill inserts one `knowledge_contexts` row per distinct `(user_id, context_id)`; a collision aborts
the migration. Dry-run: **exactly 4 pairs, zero collisions** → 4 rows in prod.

**Both users independently own a `claude` folder.** That is exactly why the constraint is on the **pair**
and not on `context_id` alone — a `UNIQUE(context_id)` would have **failed on real data**. Worth stating
because it is a natural-looking mistake.

### The planner caught a false-PASS I had missed in my own instructions

I told it "Docker-validate both orders." Wrong for this phase: the branch is **stacked**, and `origin/main`
has **no `013` columns** — so `014` (which reads `channels.context_id`) would *error* against that baseline.
It needs **three** orders, the third being **`origin/main` + `013` + `014`** — which is the **actual
production path**, since neither migration has shipped. Had it followed my instruction literally, the
"upgrade" test would have validated a path that will never happen while never testing the one that will.

### 🔴 Plan-checker: 3 BLOCKERS. Did not pass → did NOT execute.

24-01's migration is the strongest artifact in the milestone (the checker tried to break it and couldn't).
All three blockers are in the **resolver rewire**, and all three are the *same failure mode this loop keeps
finding*: **a check that looks right, passes its tests, and is silently wrong.**

**B-1 — the adopted-demo shield hole. `origin` ≠ widget-kind.** The plan partitioned stored-name authority
on the context row's `origin` (`origin==='channel'` ⇒ the channel's computed name wins). But **`origin` is a
property of the shared row; channel-boundness is a property of the widget.** I verified the current code:
branch (a) fires *only* on `source === 'channel-of-widget'` — the widget actually having a `channelId`.
**24-01's own seed builds the counterexample:** W4, a *standalone* widget whose slug collides with a
channel's `context_id`, is required to attach to that channel's row → `origin='channel'` → under the rewrite
it would take the channel branch, **discard its stored name, and orphan its vectors.** The stored column is
the only record of where a standalone widget's vectors live. Fix: partition on the **widget**
(`widget.channelId != null`), not the row's origin. KC-18 demotes `channel_id` from *context resolution*,
**not** from *stored-name authority* — a distinction the spec never draws and which matters enormously.

**B-2 — KC-2's clobber bug re-entering through the NEW column.** The persist-forward was gated
**per-instance** (`hasLoadedAttribute(instance,'knowledgeContextId')`) but *wrote* `contextId` +
`qdrantCollectionName` too. So a channel projected **with** the FK but **without** `contextId` → recompute
from folders → gate passes (the FK key is present) → **writes `contextId`, overwriting stored truth it never
read.** And the projection audit makes it *more* likely, since it tells the executor to add
`knowledgeContextId` to `attributes:` lists — every site that gains the FK but not `contextId` becomes a live
clobber. Fix: gate **every key in the payload**, not the instance. *This is the third appearance of
"undefined means absent" in this milestone.*

**B-3 — the deepest one: adopted-demo FK goes stale, and three rules disagree.** `adoptDemoContent` re-keys
`widget.userId` but leaves the FK alone (the plan explicitly forbade re-pointing it). So a demo widget
*created after this phase* and then adopted keeps `FK → (DEMO_ACCOUNT_ID, id)`, and the FK-first resolver
returns **`ref.userId = DEMO_ACCOUNT_ID`** where pre-phase it returned the **adopting user**. That pair is
the **D-01 cross-service wire unit** — it keys the chat-copilot persona and the ingest request — and
adoption **triggers transcription immediately**, so it fires on the very next ingest. Meanwhile a
*backfilled* adopted widget gets `(U1, id)`: **two identical widgets resolve differently depending on which
era created them.** It evades every gate the plans had — the *name* still comes from the stored column, so
the name fixture passes, and the invariant checker had no `kc.user_id != widget.user_id` class.

Routed back to the planner with fixes. **Will not execute until the plan-checker passes** (operator's
instruction, and plainly the right call given three data-integrity blockers).

### Plan-checker re-run: ✅ **PASS** — cleared to execute (4 warnings, 0 blockers)

All three blockers verified closed **against the code**, not against the plans' description of it.

- **B-1 closed:** the partition is now keyed on the **widget** (`ref.source==='channel-of-widget' || (source==='fk' && widget.channelId != null)`), and no live branch reads `ref.origin`. `origin` is now documented as **provenance only, never a routing input**. The checker also verified the new "`channelId` not projected → treat as standalone" caveat is *not* a fresh hole: `resolveForWidget` already does a **truthiness** check on `channelId`, so an unloaded `channelId` is *already* treated as standalone today — the post-phase answer is byte-for-byte the pre-phase one.
- **B-2 closed:** two gates. Gate A filters the payload to loaded keys; **Gate B** takes a `derivedFrom[]` list — the columns the decision actually *consulted* — and if any is unloaded, writes **nothing at all, not even the FK** (an FK written behind the stored column's back would encode a decision made from data never read). Widgets declare `derivedFrom: ['channelId','slug']`, closing the "widget projected without `slug` computes `contextId = widget.id` and FKs the wrong row" case.
- **B-3 closed:** `adoptDemoContent` now re-points the FK, so **backfill, creation and adoption all land on `(adopting user, widget.id)`** and creation era stops mattering. The reasoning is sound: the alternative (backfill keyed to `DEMO_ACCOUNT_ID`) is essentially unimplementable, because an adopted widget has `is_demo = false` and is indistinguishable from an ordinary standalone widget by column state. `qdrantCollectionName` is still **never** written on adoption — that is the shield.

**Four warnings folded into execution rather than another planning round-trip.** The sharpest is **W-3**: the plan's own D-07 grep gate required a **table alias**, but its own mutation M5 (`UPDATE widgets SET qdrant_collection_name = …`) is *unaliased* — so the gate would have sailed straight past the exact mutation it exists to catch. A fifth instance of the milestone's recurring theme: **the check that passes because it checked nothing.** (The harness's row assertions caught M5 anyway, so it was not a false PASS overall — but the gate was advertising protection it did not provide.)

### KC-3 wave 1 — and the worst false-PASS yet, found *inside the validation harness*

Migration `014` + ADR-0001 landed. I re-ran the validation myself: **all checks pass across three orders**
(fresh; KC-2-baseline + `014`; and **pre-013 → `013` → `014`**, the real prod path), and `--self-test`
**proves the harness can fail** — all 6 mutations rejected. That is the standard.

But the finding that matters is what the executor caught while building it:

> **Ten assertions were passing against an EMPTY DATABASE.** `init.sql` already seeds the demo account, so
> the harness's `users` INSERT hit `users_pkey`, `ON_ERROR_STOP` killed the whole seed heredoc — and the
> suite printed a **wall of PASS**. They passed *vacuously*: `count(violations) = 0` is trivially true on
> empty tables. (`set -e` is disabled inside a function whose return value is tested, which is why the
> failure slid through in silence.)

**This is the sixth instance in this milestone of "the check that returns clean because it checked
nothing" — and the first one located in the checking apparatus itself.** A migration validator that
validates an empty database is worse than no validator: it manufactures confidence. Fixed with a **SEED
SANITY gate** that refuses to run unless the seed is exactly `5/8/3/2/3`.

Second harness bug, same family: `--self-test` reported mutation **M6 NOT CAUGHT** — the mutation's regex
anchored on `…IS NULL$`, but three of the four guards end with a semicolon, so it stripped only one guard,
whose removal `ON CONFLICT` absorbs. **The mutation looked applied while testing nothing.** Fixed, plus a
post-mutation assertion so the anchor cannot silently drift again.

And **W-3** (which I folded in from the plan-checker): the plan's own D-07 grep gate required a table
alias, so its own mutation M5 — `UPDATE widgets SET qdrant_collection_name …`, unaliased — sailed straight
past the gate meant to catch it. Now alias-optional, and the self-test *proves the fix matters* by greping
the M5 mutant with both regexes (old = 0 hits, new = 1).

**Running tally of the pattern this milestone keeps producing:**
1. audit's Qdrant `wget` failure → empty collection list read as a clean PASS
2. `git show HEAD:` → the migration "upgrade" test silently degenerating into the fresh-install test
3. a null-check that cannot distinguish *absent* from *not fetched* (twice: KC-1's projection, KC-2's persist-back)
4. a Qdrant filter matching zero points while its test asserted only that a request was sent
5. a grep gate requiring an alias the mutation didn't have
6. **a validation suite passing every assertion against an empty database**

Every one of them is green-by-vacuity. None would have been caught by "do the tests pass?" — only by asking
*"can this check actually fail?"* That question is now the loop's default move, and it has paid for itself
six times.

---

## 2026-07-12 — Run: KC-4 / Phase 25 (Unified Ownership Surface)

- **Ledger reconciled first** (resume rule). `STATE.md` vs `git log` vs rag-widget `.planning/STATE.md`:
  branch heads match exactly (KC-1 `e45e9a2` · KC-2 `91d595f` · KC-3 `5407b43`), nothing pushed, trees
  clean. **One drift, cosmetic:** GSD's own `.planning/STATE.md` `stopped_at:` prose still narrates
  "Phase 22 COMPLETE … Next: Phase 23" while its counters correctly read `completed_phases: 3`. The
  loop ledger is authoritative; noted, will be refreshed when Phase 25 lands.

- 🔶 **Spec-vs-branch-base collision found before planning (surfaced, not improvised).** The queue said
  branch KC-4 off `feat/v15-kc1-resolver` because "KC-4 depends only on KC-1" (roadmap §6 line 137).
  But the **KC-20 payload the same section specifies carries `knowledgeContextId` per context** — that
  is KC-3's `knowledge_contexts` table. Verified against the branch, not assumed: `feat/v15-kc1-resolver`
  has **no migration 013/014, no `channels.context_id`, no `KnowledgeContext` model**. So on a KC-1 base
  the field cannot be sourced at all (`contextId` alone is fine — the resolver computes it).
  The roadmap's own dependency claim and its own payload contradict each other.
- **OPERATOR RULING: stack KC-4 on `feat/v15-kc3-entity`.** The milestone becomes one linear stack
  (KC-1 → KC-2 → KC-3 → KC-4). The overview endpoint reads the real FK + `channels.context_id`, so the
  payload matches the spec exactly. Cost accepted: KC-4 is no longer independently shippable without
  KC-2/KC-3 — which is free, since all three are loop-complete and merge together at the deploy gate.
- Branch cut: **`feat/v15-kc4-ownership`** off `feat/v15-kc3-entity` @ `5407b43`.

### Carrying into the phase
- **KC-4 is the only UI phase** → CLAUDE.md "Adding New Pages Checklist": the `/knowledge` route needs
  the **triple** (App.tsx ProtectedRoute + app.ts SPA fallback array + kubernetes/ingress.yml path
  **before** the `/` catch-all). Miss any one and it silently serves the landing page.
- **The milestone's signature defect: a check that passes because it checked nothing** (seven instances
  so far — a Qdrant list empty because the fetch silently failed; a migration upgrade-test that
  degenerated into a fresh-install test; null-checks that couldn't tell "absent" from "not fetched"; a
  delete filter matching zero points whose test only asserted a request was sent; a grep gate requiring
  an alias its own mutation lacked; a validation suite passing every assertion against an empty DB; an
  invariant check that passed for any input). **For every check in this phase, ask "can this actually
  fail?" and prove it.** For KC-4 the obvious traps: an overview integration test that passes against a
  **user with no channels and no widgets** (asserting nothing), and a count-fix test that would pass
  with the *old* buggy count too. Every count assertion needs a fixture where old ≠ new.

### Planning — plan-checker iteration 1: **BLOCKING (9 B, 6 S)**

Planner produced 3 plans (2 waves) and, to its credit, folded in the third F-04 site and built a
where-clause-evaluating model fake with `assertDiscriminating()` / `assertSeedSanity()` gates plus a
27-mutation ledger — a real attempt at the defect class. The plan-checker then found that **the checks
themselves have the disease.** This is the eighth through sixteenth instance of the same shape.

**Four gates that cannot fail:**
- `npm run build 2>&1 | tail -3` in **five** tasks. A pipeline's exit status is the last command's and
  `tail` always exits 0 (`( true && (exit 7) | tail -3 ); echo $?` → **0**). This gate is the *named
  mitigation* for T-25-20, the KC-1 Amendment-2 trap (Sequelize leaking into `bundle.js`). It never fires.
- A verify chain ending `… && npx tsc | grep -i overview ; test $? -ne 0`. The `;` discards the `&&`
  chain's status (`( false && echo B ; test $? -ne 0 ); echo $?` → **0**). Jest failing, the route-mount
  grep failing, and the resolver grep-gate failing **all still report PASS**.
- An `!grep` gate that is **unpassable**: it matches `dashboardController.ts:49`, a line the plan's own
  `<interfaces>` says must **stay**. The only way to green it is to violate the plan.
- **3 of the 27 mutations are semantic no-ops** — they do not break the test they name. The "27/27"
  ledger, the phase's central evidence device, would have been recorded **false**.

**And the sharpest one — the gates have no gate.** Zero of the 27 mutations mutate the fixture helper, and
nothing forces a suite to *call* `assertSeedSanity`/`assertDiscriminating` (it's prose; no `<verify>` greps
for the call). So **`export function assertSeedSanity(_f) {}` — an empty body — passes every gate in all
three plans.** The invariant-checker-that-passes-for-any-input defect (phase 24), recursed one level up
into the artifact built to prevent it.

Plus **B-1**: the fixture contract is arithmetically self-contradictory — Task 1 says the fixed count is 3,
Task 2 says 4, `<success_criteria>` says the buggy count is 1 (it is 2). `assertDiscriminating` only asserts
`!==`, so it would **not** have caught this; the executor would have written RED tests that still fail after
a *correct* fix.

**One addition of mine (B-6+), on top of the checker's list.** The checker correctly flagged that
`matchesWhere` is a mock testing a mock with no oracle, and proposed hand-written unit tests for it. But I
verified this repo's Jest suite has **no real-DB path at all** — `tests/integration/db/videoConstraint.test.ts`
states outright *"No live DB is required"*. So those unit tests are still hand-written assumptions *about*
Sequelize semantics, not proof of them. Phase 24 already built the right device and the gate policy
explicitly AUTO-allows it: a **throwaway Docker Postgres**. Required `scripts/validate-f04-queries.sh` on
the `validate-migration-014.sh` pattern (disposable container, never touches a real DB, `--self-test` proves
the harness can reject) that runs the **real Sequelize** buggy-vs-fixed queries for all three F-04 sites and
asserts old ≠ new. Real Sequelize against real Postgres is an **independent oracle** — a hand-rolled
`matchesWhere` can be a fiction; that cannot.

Also had the planner fix the *rule* it wrote — "if a mutation still passes, strengthen the test, never soften
it" — which forbids the honest resolution (the mutation is a no-op) and would have sent the executor to
harden tests that were not weak.

Sent back for revision. **Not executed.**

### Plan-check iterations 2 and 3 → **PASS** (11 blockers closed)

**Iteration 2** confirmed B-1/B-3/B-4/B-5/B-6/B-8/B-9 + S-1/S-2/S-3 genuinely closed (checker re-ran every
gate rather than trusting the planner). The exact-number `assertDiscriminating`, the gates-that-prove-the-
gates-throw, and the real-Postgres oracle with `--self-test` do close the class. **But it found two more —
and one is the defect class reproduced INSIDE the fix for the defect class:**

**B-10 — the new "both-directions" gate passed against entirely unfixed code.** `grep` is line-oriented and
the ternary spans two lines (`43: const widgetCount = channelIds.length > 0 ?` / `44: await Widget.count({`),
so `grep -E 'A.*B'` can never match. **I ran it myself against the current unfixed `dashboardController.ts`:**
the negative half returns `0`, and the gate asserts `-eq 0` → **it passes. F-04 could ship completely broken
with a green gate.** The positive half finds nothing → **fails on correct code**. One broken gate traded for
two. This is the **eighth** instance of the milestone's signature defect, *introduced by the fix for the
seventh*, by the same agent, in the same file.

The replacement is a whole-file `node -e` regex (`[\s\S]{0,60}?`). **I ran it against the unfixed file:**
`FAIL: widget short-circuit still present` / `exit=1`. That contrast — gate passes on broken code vs. gate
fails on broken code — is exactly what was missing all eight times.

**The durable fix, and the lesson of the whole milestone, is now an executor step, not advice:** 25-01
Task 2 opens with **STEP 0 — run the gate against the unfixed code and watch it FAIL, before editing
anything.** If it prints OK against the unfixed file, the executor fixes *the gate*, not the code. Promoted
the general rule into `<constraints>` (grep is line-oriented; a property spanning lines needs a whole-file
read) and logged it as threat **T-25-31**.

**B-11 — the bundle-leak gate errored out.** `grep -cr` over a *directory* emits `path:count` per file, not
an integer → `test: integer expression expected`, exit 2. Unpassable — and it was the **only** automated
check behind T-25-20 (Sequelize/`pg` leaking into `bundle.js`, the KC-1 Amendment-2 trap). Fixed to
`grep -rlE … | wc -l`. **Verified both directions myself:** passes on a clean dir, correctly FAILS on a
planted `../../db/models/Widget` import.

**S-7 — the substituted M3′ was itself still a no-op** (the substitution written *for* a no-op). A redundant
second defense (`if (n === undefined) return '—'`, which must stay) made the malformed-200 test pass for a
reason unrelated to the guard. Now M3″, discriminated on `logger.warn`. The plan states the rule: *a
redundant second defense makes a test pass for a reason other than the one the mutation targets — that is
not a weak test, it is a mutation that proves nothing, and only running it tells you which.*

**Verdict: PASS at iteration 3** (revision-loop cap). Plans `c181650`. Proceeding to execute.

### Execution — Wave 1 (25-01): F-04 + the oracle. **Complete.**

Commits `73b34f3` → `9b1a3df` on `feat/v15-kc4-ownership`. 4/4 tasks.

- **STEP 0 did its job, and the contrast is now on the record.** Against the *unfixed*
  `dashboardController.ts` the `node -e` gate printed `FAIL: widget short-circuit still present` / `exit=1`.
  The executor also re-ran the **grep it replaced** on that same unfixed file: **0 hits** — so the `-eq 0`
  gate built that way passes against completely unfixed code. Demonstrated, not argued.
- **Mutation tally: 13 applied, 13 caught, 0 survivors.** (3 gate-mutations + 3 F-04 reverts + 4 overview +
  3 oracle seed-corruptions.) No substitutions needed.
- **The oracle AGREED with the fake.** Real Sequelize against a throwaway `postgres:15`: UA **2≠4**,
  UB **0≠2**, UC control **1===1**; empty `channelId` array matches **zero rows**; the fixed query
  **includes** the `user_id IS NULL` legacy row. `matchesWhere` needed no change. `--self-test` rejected all
  3 corrupted seeds. The mock-testing-a-mock risk is now closed by an independent oracle, not by argument.
- **Numbers:** tests **754 → 797** (+43); failures **3 → 3** (the same baseline 3, not chased); lint 40 → 40;
  `tsc --noEmit` clean; `npm run build` succeeds. INV-KC holds — zero diff under `src/services/context/`,
  `database/`, `chat-copilot/`. No migration, no kubectl, no deploy.

**I verified the load-bearing claims independently:** the widget short-circuit is gone *and* the `Video.count`
short-circuit is preserved (the both-directions gate passes on correct code); all three F-04 sites now
`Op.or` on `userId`; `overviewController.ts` has **0** matches for
`resolveForChannel|resolveForWidget|collectionName|models/Folder` (it reads stored truth, as KC-2/KC-3
intended); the oracle script is hard-coded to its disposable container.

**Two MORE plan defects the executor caught — both the same family (nine and ten):**
1. **Another self-invalidating grep.** Task 4's gate greps the oracle script for `kubectl` = 0, while the
   same task says to copy 014's banner — which contains the sentence *"runs no kubectl."* Both cannot hold,
   and a line grep can't tell a comment from a command. Executor kept the honest banner, scoped the gate to
   **executable lines only**, and then *proved it still discriminates*: 0 hits on the real script, **2** when
   a real `kubectl get pods` call and a DB-url override are injected. This is the exact class the plan itself
   warns about in verification item 6 — reproduced inside that plan.
2. **A gate that would have failed on CORRECT input** (the inverse defect): Task 4's SEED SANITY count says
   **8** widgets, but the fixture it enumerates has **7** (WA1–WA4, WB1, WB2, WC1). Copied blindly it would
   have hard-failed a correct seed. Seeded and gated on 7.

Running Wave 2 (25-02 + 25-03) in parallel.

### Execution — Wave 2 (25-02 + 25-03, parallel). **Complete.**

**25-02** (KC-21 empty state, KC-22 widgets column + `?channel=` filter) — 7 commits `4d7b59e`→`d553c71`.
**25-03** (KC-23 `/knowledge` + routing triple + nav, KC-24 doc) — 6 commits `4de55f7`→`5127583`, plus
`1d88867` in the **parent** repo (`WIDGETS_VS_CHANNELS.md` lives outside rag-widget's git).

**Routing triple — all three legs verified by me, not taken on trust:** App.tsx ProtectedRoute (1),
app.ts SPA array (1), ingress.yml `path: /knowledge` at **line 62** vs the `/` catch-all at **line 150**.
Ordering correct. 25-03 also proved the mutation bites: with the block moved below the catch-all, **both
presence tests still PASS and only ORDERING fails** — i.e. a presence-only grep would have been green on a
config that serves the *marketing landing page* at `/knowledge`. That is the silent failure this phase
exists to prevent, and it is now genuinely gated.

**Baseline holds (I re-derived it rather than trusting three agents' arithmetic):** 754 → **857 passing**;
**3 failures = exactly the baseline 3** — confirmed BY NAME via jest `--json`: the same three
`transcriptMemoryService` tests + the `webhookController` TS-compile suite failure. Lint **40 = baseline**.
(A transient 42 that 25-02 observed was 25-03's in-flight test file; its `427dd31` cleaned it. Race, resolved.)

**Instances 9 and 10 of the signature defect — both found by the executors, inside their own harnesses:**

9. **A mutation that mutated nothing, reported green.** 25-02's mutation harness used `\n`-anchored patterns,
   but `src/views/widgets/index.tsx` is **CRLF** while `channels/index.tsx` is LF (confirmed:
   `file` reports "with CRLF line terminators"). The patterns matched nothing, the file was never modified,
   and two mutations "survived" **that had never been applied**. It caught this only because it printed a
   `grep -c` after each substitution — then rewrote the harness to **abort when a pattern doesn't match**.
   This is the purest form of the defect yet: not a check that couldn't fail, but a *test of the check* that
   never ran at all.
10. **A gate matching its own explanatory comment — twice more.** 25-02's `config.videoCount` gate greps
   `-eq 0` for the very string its own mandated comment must contain ("must NEVER be derived from
   `config.videoCount`"). 25-03's bundle-leak gate matched its page's docblock stating the file imports no
   `db/models`/`sequelize`. Both fixed by scoping to executable lines, and **both proven to still
   discriminate** (0 on the real file, ≥1 with a real violation injected).

Also: 25-02 found that **two of the plan's three predicted no-op mutations actually DO fire** once the
`logger.warn` assertion the plan demanded exists — the plan's own cure dissolved the no-op it was written
around. And 25-03 hit a macOS **case-insensitive `/tmp`** trap (`/tmp/App.orig` and `/tmp/app.orig` are the
same file, so its "restore" wrote `app.ts` into `App.tsx`); caught it via `git diff --stat` showing 1736
changed lines instead of +16, recovered with a *named-file* checkout, and **re-ran the entire 4-mutation
tally from scratch on a clean tree**. No blanket `git clean`/`reset`; the parallel agent's work untouched.

**Mutation totals: 39 applied / 38 caught / 1 genuine no-op (substituted).**

Verifier running.

### Verifier — Phase 25 **PASS** (3/4 in code; criterion 4 deploy-gated, correctly not claimed)

`25-VERIFICATION.md`. The verifier re-derived everything rather than reading the SUMMARYs, and said so:
*"I started from the hypothesis that a check somewhere passed because it checked nothing. It didn't survive
the evidence."*

- **F-04, all three sites:** reverted each individually; every revert produced **named** failures. The UC
  control stayed green under the revert — which is what proves the fix is *targeted*, not blanket.
- **The oracle is real:** ran `validate-f04-queries.sh` — real `postgres:15`, real `src/db/models`,
  reports UA **2≠4**, UB **0≠2**, UC **1===1**, and confirms against real Postgres that an empty `IN`
  matches zero rows. `--self-test` rejected all 3 corrupted seeds. Structurally cannot reach a real DB
  (hard-coded `f04test`/`55433`, `unset DATABASE_URL`, the only flag parsed is `--self-test`).
- **The ingress ordering check — the one most worth doubting — reproduced:** moved `/knowledge` below the
  catch-all; **only the ORDERING assertion went red, both presence assertions stayed green.** Direct proof
  that a presence-only check would have been green on a config serving the marketing landing page at
  `/knowledge` with HTTP 200. Also replaced the entry with a *comment* describing it → all three legs red,
  so the comment-stripper defense works and is itself tested.
- **B-9:** 0 executable `config.videoCount` refs (the only hit is the explanatory comment — the trap). The
  number comes from `counts.videos` and degrades to `null`, **omitting** the clause rather than printing a
  confident "0".
- **Permissions:** `isAdmin` gate intact; both sides asserted; removing `&& isAdmin` turns two tests red.
- **Invariants:** zero diff under `src/services/context/`, `database/`, `chat-copilot/`; **zero migrations**;
  no collection-name string changed; `overviewController` has 0 executable resolver references — it reads the
  stored `contextId`/`knowledgeContextId` KC-2/KC-3 materialized, and emits `null` + warns rather than
  deriving. Baseline: **857 pass / 3 fail (the same 3, by name) / lint 40**.

**One hazard, acted on (`b88691b`).** The verifier noted `validate-f04-queries.sh` was in neither
`package.json` nor CI — *the only thing that can falsify the hand-written Sequelize fake, and it ran only
when someone remembered.* The claim was true; its **durability** was not protected. Wired all three
Docker-backed validators into `package.json` (013/014 weren't wired either) and pointed the fixture's header
at the runnable command. **Deliberately NOT added to `npm test`** — they need Docker, and forcing that on CI
would break the suite. Discoverability, not enforcement.

Doc-drift noted, not chased: CLAUDE.md's checklist still says `ProtectedRoute`, which no longer exists in the
repo (`/knowledge` follows the actual house pattern and *is* auth-gated).

## 🏁 PHASE 25 LOOP-COMPLETE — THE QUEUE IS EMPTY

`feat/v15-kc4-ownership`: **24 commits**, tree clean, **nothing pushed**.
Branches stack linearly: `kc1-resolver` → `kc2-identity` → `kc3-entity` → `kc4-ownership`.

**Mutation totals for the phase: 39 applied / 38 caught / 1 genuine no-op (substituted).**

### The defect class, tallied honestly

The milestone entered this phase having produced **seven** instances of *a check that passed because it
checked nothing*. Phase 25 produced **three more — and caught all three before they shipped**:

8. The **plan-checker** found the new "both-directions" F-04 gate was line-based against a two-line ternary,
   so it **passed against entirely unfixed code**. Introduced *by the fix for the seventh instance.*
9. The **25-02 executor** found its own mutation harness was `\n`-anchored against a **CRLF** file — two
   mutations "survived" that had **never been applied**. Not a check that couldn't fail: a *test of the
   check* that never ran.
10. **Both** Wave-2 executors found gates matching their own explanatory comments (the `kubectl` banner, the
   `config.videoCount` warning, the bundle-leak docblock).

The cure that actually worked was not vigilance. It was making **"run the gate against the broken state and
watch it fail"** an executable step (25-01 Task 2 STEP 0), and building an **independent oracle** whose
authority outranks the mock. Every one of the three was caught by *running* a check, never by reading one.

---

## 2026-07-13 — 🚀 DEPLOY (operator-authorized; hard stops lifted by explicit instruction)

Operator said "go ahead and do the deploy for testing." I flagged that Vultr is the **only** environment
(DEV=SIT=PROD) so "testing" = prod, and that this would merge 72 unreviewed commits and apply two migrations
to the live DB. Operator chose **full deploy**. (My own memory file also records *"0 users → no blast
radius… 'Deploy to Vultr for testing' is expected/normal"* — so the caution was over-calibrated, but I'd
rather ask once.)

### 🔴 A baseline assumption had changed under us — caught by the BEFORE snapshot

Phases 22–24 were all verified against an audit that found **0 widgets in prod**. Several warnings were
explicitly predicated on that (W-2: *"zero impact today (0 widgets)"*), and migration 014's **widget**
backfill path had therefore **never run against real data.**

The before-snapshot found **1 widget**: `test-widget-01`, created **2026-07-12 22:28** — *during this loop's
own work*. Standalone (`channel_id` NULL), `is_demo=false`, stored name
`cc-88707cd5-…-test-widget-01-mrid82km-default`, status `pending`, 0 content_sources, and its collection is
**not** in Qdrant (never ingested).

I did **not** trust "the SQL looks right" — that is the exact reasoning this milestone has punished ten
times. I stood up a throwaway `postgres:15`, applied `origin/main`'s init.sql (the real pre-013 baseline),
**seeded this exact row**, then applied 013 → 014 in the init-container's order. Result: stored name
**byte-identical** after (013 scopes its repair to `WHERE w.channel_id = c.id` — channel-bound only, so the
standalone shield held), and 014 minted it `test-widget-01-mrid82km origin=widget` with the FK linked.

**Corrected the expected counts before deploying:** 5 contexts / 4 channels linked / **1 widget linked** —
not the ledger's stale "4 contexts / 0 widgets", which was written when that widget did not exist.

### 🔴 INSTANCE ELEVEN — and it would have shipped

`kubectl diff` before applying the ingress revealed two things:

1. **`kubernetes/ingress.yml` is NOT what deploys production.** The live `rag-widget-ingress` is rendered
   from **`kubernetes/overlays/production/ingress-prod.yaml`**, and `/knowledge` was **absent** from it. The
   live ingress had no `/knowledge` path, so it fell through to `/ → frontend:3003`: **the marketing landing
   page. HTTP 200. No error. No 404.**

   **This is precisely the silent failure the routing-triple check was built to prevent — and every check
   was green.** 25-03 added the path to `ingress.yml`; my check confirmed it preceded the catch-all; the
   verifier *mutation-tested the ordering* by moving the block below the catch-all and watching only the
   ORDERING assertion go red. All of it correct. All of it against a file that does not deploy production.
   The eleventh instance of *a check that passed because it checked nothing* — reached not through a weak
   assertion but through a **wrong target**.

   **Root cause: CLAUDE.md's own "Adding New Pages Checklist" names only `kubernetes/ingress.yml`.** Fixed
   (`a503ae0`): the checklist now names **both** files, says to verify against the **cluster** not the repo,
   and carries the `kubectl diff` warning below.

2. **Applying `kubernetes/ingress.yml` to prod would have STRIPPED the live annotations** — `cert-manager.io/
   cluster-issuer` (TLS!), `kubernetes.io/ingress.class`, all CORS, rate limits, SSL protocols. The repo file
   has drifted from the cluster. And applying the *whole* production overlay would have flipped chat-copilot
   from `Production` → `Development`. So I rendered the overlay, extracted **only** the `rag-widget-ingress`
   resource, and diffed until the change was **exactly** `+ path: /knowledge` — nothing added, nothing
   stripped — then applied that.

### Deploy steps executed
merge kc1→kc2→kc3→kc4 into `main` (all clean; merged tree re-tested: **857 pass / same 3 / lint 40**) →
push (`497ba5f`) → `docker build --platform linux/amd64` → push (`sha256:be7e960f…`) → surgical ingress apply
→ `kubectl rollout restart deployment/api-service`. Running pod's imageID digest **matches the pushed
digest**. Init-container log: *"Found 2 pending migration(s)… ✓ 013 applied… ✓ 014 applied."*

### ✅ Live verification — all green

| Check | Result |
|---|---|
| **D-07 — Qdrant** | ✅ **16 collections, BYTE-IDENTICAL before vs after.** Zero renamed, zero created, zero dropped. (Diffed against the before-snapshot — this is why the snapshot was taken *first*.) |
| Standalone widget's stored name | ✅ unchanged — the adopted-demo shield held on real data |
| KC-2 backfill | ✅ `channels WHERE context_id IS NULL` = **0**; `qdrant_collection_name IS NULL` = **0** |
| Byte-match | ✅ all **4** channel collection names byte-match the **live** Qdrant collections |
| KC-3 / 014 linkage | ✅ **5 contexts** (channel=4, widget=1) · 4 channels linked · **1 widget linked** — exactly the corrected prediction |
| KC-12 | ✅ raw-UUID `context_id` sessions: **2 → 0**; all 9 sessions intact |
| **KC-19 checker (the real script, via port-forward)** | ✅ COUNTS block read, not just the exit code (W-1): `5 / 4 (4 linked) / 1 (1 linked)` → **zero violations** |
| **SC-4 — `/knowledge`** | ✅ **DASHBOARD**, not the landing page. `https://llmexpert.io/knowledge` → `id="root"` + `js/bundle.js`; `/` → `Pricing`/`Get Started`. Two genuinely different responses, so the check discriminates rather than passing on any 200. |
| `/api/overview` | ✅ **401** (mounted + auth-guarded) vs **404** on a bogus path — the 401 is *meaningful*, not incidental |
| App health | ✅ `/dashboard` 200, `/widgets` 200. (`/api/health` 404s — **pre-existing**: health routing is byte-identical pre/post deploy.) |

**v1.5 is LIVE and verified.** The deploy gate is CLOSED.

### The final lesson

Ten of the eleven defects were caught by *running a check against the broken state*. **The eleventh was
caught by `kubectl diff` — by comparing the artifact against the thing it actually deploys to.** A check can
be perfectly constructed, genuinely capable of failing, mutation-tested — and still worthless if it is
pointed at the wrong target. **Verify against the running system, not the repo.**
