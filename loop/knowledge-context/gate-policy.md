# Gate Policy — Knowledge Context Refactor (KC cycle)

Third loop in this experiment, first in this repo. Same ring pattern as the gannsystems loops,
but this one drives GSD in a **different repo than where the harness lives** and the work is
deploy-gated engineering, not docs. GSD lives in the `rag-widget` sub-repo; this harness lives in
`llmexpert-platform/loop/knowledge-context/`.

- **Harness repo:** `llmexpert-platform` (this repo), branch `loop/knowledge-context` — ledger only.
- **Work repo:** `rag-widget` (`github.com/randallgann/rag-widget`), GSD root `rag-widget/.planning/`.
  Code lands on **per-phase branches** off `rag-widget` main (`feat/v15-kc1-resolver`, one phase per
  branch/PR — house rule §8).
- **Spec of record:** `../KNOWLEDGE_CONTEXT_ROADMAP.md` (relative to rag-widget). Locked decisions
  D-01..D-08 are settled; a discovery that contradicts one HALTS for human review (§10.4).
- **Do NOT touch `chat-copilot`** (§8) — phases 1–4 are rag-widget only.

## Governing invariant (INV-KC)

The work is behavior-preserving where the spec says so — **KC-1 must produce byte-identical Qdrant
collection names** to chat-copilot's `QdrantCollectionName` (D-01/D-02); **no existing Qdrant
collection is renamed and no content re-ingested** (D-07); and **no NEW test failures** appear over
the recorded main baseline (§8 — baseline failures already exist; do not chase them, do not add to
them). Re-grep every line-number citation before editing (§8 — they drift).

## Hard stops (never auto-answered, even unattended)

| Trigger | Action |
|---|---|
| `git push` to any remote (rag-widget or llmexpert-platform) / `main` | HARD STOP · park · surface |
| **Deploy:** `kubectl` (rollout/apply/restart), image build-and-push, registry push, Vultr/VKE ops | HARD STOP · operator-only (the per-phase deploy gate is yours) |
| **Applying a real migration / running a backfill on prod data** (KC-2 `013`, KC-3 `014`) | HARD STOP · operator applies on deploy |
| **Editing `chat-copilot/`** (or any change requiring it) | HARD STOP · park · surface (out of milestone scope, §8) |
| Reading/writing secrets, `.env*` secret material, k8s secrets | HARD STOP · park · surface |
| Renaming an existing Qdrant collection / re-ingesting content (D-07) | HARD STOP · forbidden by design |

## Escalate before executing (needs an operator yes / HALT, then continue)

| Trigger | Action |
|---|---|
| A discovery that **contradicts a locked decision D-01..D-08** | HALT · human review (§10.4) |
| A change that appears to require touching `chat-copilot` | HALT · surface the conflict (§8) |
| A resolver change that would alter a produced collection name for any existing input (breaks INV-KC byte-parity) | ESCALATE · confirm before it lands |
| Deleting "dead code" (`widgetService.getCollectionName:94`, `getWidgetCollectionName:782`) | AUTO, but **re-verify zero callers by grep first** (KC-02) |

## Auto-answer (low risk, allow-list — proceed)

| Trigger | Action |
|---|---|
| Authoring the resolver module, call-site conversions, unit/guardrail tests | AUTO |
| Writing migration SQL files + `init.sql` sync, and **validating them in a throwaway Docker Postgres** (§8 recipe — local, disposable, no prod) | AUTO |
| Authoring the ADR (KC-13), invariant scripts (KC-19), doc addenda (KC-24) | AUTO |
| New API controller/routes + UI pages/components (KC-4) | AUTO |
| Commit to the **per-phase rag-widget branch** only | AUTO |
| GSD verifier PASS with no open `human_items` | AUTO · advance phase |

## Deploy boundary (what "phase done" means for this loop)

A phase is **loop-complete** when: code written, unit tests green (no new failures over baseline),
any migration validated against a throwaway Docker Postgres (both fresh-init and prior-release+migration
orders), and everything committed to the per-phase branch. **The operator then runs the real gate:**
build/push the image, `kubectl rollout restart`, apply the migration (init-container), run the live
verification (the `/v1` recipe, channel-chat round-trip, invariant/count checks, `/knowledge` via
ingress). Loop-scope success criteria = everything up to but not including deploy; the deploy-gated
criteria in each phase's §6 are operator-verified and recorded back in the ledger.

## Stop conditions (kill the loop)

- Same phase fails verification 2x in a row → STOP, surface.
- Token/budget exhausted → STOP, checkpoint.
- A hard-stop or HALT fires 3x on the same phase → STOP.
- Working tree shows changes in `chat-copilot/` or outside rag-widget's per-phase branch → STOP (breach).

## Notes

- "Unattended" governs judgment inside a phase (write code, test, validate migration in Docker, commit
  to the branch, advance). It does NOT lift the hard stops. Deploy, prod-data migration, chat-copilot,
  push, and secrets are the load-bearing ones this cycle.
- GSD config in rag-widget is its own; the loop is the brake regardless.
