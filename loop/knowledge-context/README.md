# The Loop (cycle 3) — Knowledge Context Refactor

Third supervisory loop in the experiment, and the first that drives GSD in a **different repo than
where the harness lives**. GSD runs in the `rag-widget` sub-repo; this ring lives in
`llmexpert-platform/loop/knowledge-context/`. It finishes the pending v1.4 phase in rag-widget, then
runs the v1.5 Knowledge Context Refactor (KC-1..KC-4) from `../KNOWLEDGE_CONTEXT_ROADMAP.md`.

Same ring pattern as before: GSD is the harness (plan, execute, maker/checker, verify); the loop adds
the schedule, cross-phase memory, and gate arbitration. What is different this cycle: the work is
**deploy-gated engineering**, so the loop stops at "code + tests + Docker-validated migration +
committed on a branch" and hands the real Vultr deploy / prod migration / live verification to the
operator. And `chat-copilot` is off-limits.

## Files

- `gate-policy.md` — decision table: deploy/chat-copilot/prod-migration/push/secret hard-stops, the
  D-01..D-08 HALT rule, INV-KC byte-parity, and the deploy boundary.
- `STATE.md` — the phase queue (v1.4 Phase 21 → v1.5 KC-1..KC-4), current position, gate log,
  carry-over (locked decisions, baseline test state, house rules).
- `run-log.md` — honest chronological log.

## How to start the loop (from inside the rag-widget sub-repo)

GSD resolves `.planning/` from the working directory, and that is `rag-widget/`, not this repo root:

```
cd /Users/rgann/source/llmexpert-platform/rag-widget
git status   # expect clean main; the loop will cut per-phase branches
```

Then give the driver this instruction:

> Run the knowledge-context loop. Read `../loop/knowledge-context/STATE.md` and
> `../loop/knowledge-context/gate-policy.md`, then drive GSD (in this rag-widget repo) through the
> next queued phase following the algorithm in `../loop/knowledge-context/README.md`. The spec of
> record is `../KNOWLEDGE_CONTEXT_ROADMAP.md`. Enforce the gate policy. Log to
> `../loop/knowledge-context/run-log.md` and update `../loop/knowledge-context/STATE.md` after every
> phase.

(Paths are `../` because you run from `rag-widget/`; the ledger is one level up in `llmexpert-platform/loop/`.)

## Resuming across sessions (critical — this loop outlives a single context)

The durable state survives a `/clear` or restart; **the outer-loop framing does not.** A fresh window
reads the files, sees GSD phases to run, and collapses into "just run the next GSD phase" — the gate
arbitration and ledger updates stop, and the loop evaporates with no error. So **on every resume the
operator re-invokes the loop explicitly** (paste the start instruction), and the driver's **first act
is to reconcile the ledger**: read this README + `gate-policy.md` + `STATE.md`, then check `STATE.md`
against `git log` and rag-widget `.planning/STATE.md`. If GSD moved past what the ledger records, fix
the ledger first, then advance. If you are about to run `/gsd-plan-phase`/`/gsd-execute-phase` without
having consulted `gate-policy.md` and updated the ledger, stop — you have drifted out of the loop.

## The outer-loop algorithm (what the driver does)

For the next `queued` phase in `STATE.md`:

1. **Branch.** Cut a per-phase branch off rag-widget `main` (house rule §8: one phase per branch/PR),
   e.g. `feat/v14-phase21-retrieval-citations`, then `feat/v15-kc1-resolver`, `-kc2-identity`, etc.

2. **Record the baseline** (once, before KC-1): the exact current `npm test` failures (esp.
   `transcriptMemoryService.test.ts`) and lint errors, so "no new failures" (INV-KC) is measurable.

3. **Run the phase**: `/gsd-plan-phase` -> `/gsd-execute-phase` -> `/gsd-verify-work`, checking every
   action against `gate-policy.md` first.
   - Hard-stop trigger (deploy/kubectl, real migration/backfill, push, secret, `chat-copilot/` edit)
     -> park, write the gate to `STATE.md`, surface. Do NOT self-override.
   - A discovery that contradicts a locked decision D-01..D-08 -> HALT for human review (§10.4).
   - Migrations: author the SQL + `init.sql` sync, validate in a throwaway Docker Postgres (both
     orders). That is AUTO. Applying it for real is the operator's deploy gate.
   - Verifier PASS with no open `human_items` -> the phase is **loop-complete** (see deploy boundary).

4. **Hand off the deploy gate.** A phase is loop-complete at "code + tests + Docker-validated
   migration + committed on the branch." Surface to the operator the deploy checklist for that phase
   (build/push, `kubectl rollout restart`, apply migration, run the phase's live verification from
   §6/§8). Record the operator's result back in the ledger when they report it.

5. **Checkpoint check.** After every phase verify, if context is above ~65%, checkpoint (`STATE.md` +
   `run-log.md` current and committed), append a `CHECKPOINT` line with the resume prompt, and tell
   the operator "safe to /clear now." One fresh window per phase.

6. **Advance.** On phase verify + ledger update, move to the next `queued` phase. After Phase 21,
   `/gsd-complete-milestone` v1.4, then scaffold v1.5 (`/gsd-new-milestone` → name it
   `v1.5 Knowledge Context Abstraction`, seed REQUIREMENTS from §7 and ROADMAP phases from §6).

7. **Stop** when the queue is empty (Phase 21 + KC-1..KC-4 loop-complete) or any stop condition fires.

## Guardrails (non-negotiable, even unattended)

- Work only on rag-widget per-phase branches. Never `main`. Never push. Never edit `chat-copilot/`.
- Never deploy (`kubectl`, image push, Vultr) or apply a real migration/backfill on prod data — those
  are the operator's per-phase gate.
- Hold INV-KC: byte-identical collection names, no renamed Qdrant collections (D-07), no NEW test
  failures over the recorded baseline. Re-grep line numbers before editing (they drift).
- Commit to the branch as GSD goes; the operator opens PRs and reviews before any merge/deploy.
