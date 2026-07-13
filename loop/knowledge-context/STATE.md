---
loop_state_version: 1.0
experiment: gsd-loop-knowledge-context
harness_repo: llmexpert-platform (branch loop/knowledge-context) — ledger only
work_repo: rag-widget (GSD root rag-widget/.planning/; per-phase branches off main)
spec: ../KNOWLEDGE_CONTEXT_ROADMAP.md (relative to rag-widget)
autonomy: unattended (code work) · hard-stops enforced per gate-policy.md
deploy_boundary: loop stops before deploy; operator runs Vultr rollout + real migration + verification
started: 2026-07-11
last_updated: 2026-07-11
---

# Loop State — driving GSD through v1.4 Phase 21 + v1.5 (Knowledge Context)

Third loop in the experiment; first that drives GSD in a repo other than where the harness lives.
GSD runs in `rag-widget`; this ledger lives in `llmexpert-platform`. The loop first FINISHES the
pending v1.4 phase, then runs the v1.5 Knowledge Context Refactor (KC-1..KC-4) from
`../KNOWLEDGE_CONTEXT_ROADMAP.md`.

## Milestone/phase queue

| # | GSD unit (rag-widget) | Nature | Risk | Status |
|---|---|---|---|---|
| 0 | v1.4 **Phase 21** — Retrieval Depth & Citations (RETR-01..03) | code — **chat-copilot, NOT rag-widget** | med | **PARKED** (operator ruling: skip). Not a rag-widget phase — re-scope for chat-copilot. |
| — | close v1.4 milestone | housekeeping | low | queued |
| 1 | v1.5 **KC-1 / Phase 22** — Centralized resolver (+ F-01/F-02/F-05) | pure refactor + bug fixes | low | ✅ **SHIPPED** — verifier 11/11; deployed & verified live |
| 2 | v1.5 **KC-2 / Phase 23** — Materialized identity (migration 013 + backfill) | schema + backfill | med | ✅ **SHIPPED** — verifier 10/10; KC-12 repaired exactly **2** legacy rows (confirmed live: 2 → 0) |
| 3 | v1.5 **KC-3 / Phase 24** — knowledge_contexts entity (migration 014 + ADR) | new table + FK backfill | med-high | ✅ **SHIPPED** — 014 applied live; 5 contexts / zero violations |
| 4 | v1.5 **KC-4 / Phase 25** — Unified ownership surface (overview API + UI) | additive API + UI | low | ✅ **SHIPPED** — verifier 3/4 in code + **SC-4 confirmed live** (`/knowledge` serves the dashboard) |

**Note:** the deploy boundary held for the whole cycle — the loop stopped at "code + tests + committed"
every time. On **2026-07-13 the operator explicitly lifted the deploy hard stops** and the loop ran the
deploy itself (merge → push → build → rollout → migrations → live verification). All four are **SHIPPED
AND VERIFIED LIVE**. The original "KC-4 depends only on KC-1" is **superseded** — see the branch-base
ruling below.

## Current position

Milestone: v1.5 Knowledge Context Abstraction (phases 22–25). v1.4 left open at 83%.

## 🏁 QUEUE EMPTY · ALL FOUR PHASES LOOP-COMPLETE · **DEPLOYED & VERIFIED LIVE 2026-07-13**

**KC-1 11/11 · KC-2 10/10 · KC-3 5/5 · KC-4 4/4 (SC-4 confirmed live).**
**Merged to `main`, pushed, deployed to Vultr, and verified against the running system (2026-07-13).**
Nothing outstanding.

**Branches — merged into `main` in this order:**

| # | Branch | Commits | Adds |
|---|---|---|---|
| 1 | `feat/v15-kc1-resolver` | 18 | the resolver (sole `cc-${` site) |
| 2 | `feat/v15-kc2-identity` | 14 | migration **013** — `channels.context_id` + collection name |
| 3 | `feat/v15-kc3-entity` | 15 | migration **014** — `knowledge_contexts` table + FKs |
| 4 | `feat/v15-kc4-ownership` | 24 | `GET /api/overview`, F-04 ×3, `/knowledge` page. **No migration.** |

**KC-4's branch base was changed by operator ruling (2026-07-12).** The roadmap said "KC-4 depends only on
KC-1", but §6's own KC-20 payload carries `knowledgeContextId` — *that is KC-3's table* — and `contextId` is
KC-2's stored column. Neither exists on a KC-1 base (verified against the branch: no 013/014, no
`KnowledgeContext` model). The roadmap's dependency claim contradicted its own payload. KC-4 is therefore
stacked on KC-3 and the milestone is one linear stack.

### Phase 24 (KC-3) result — verifier 5/5 PASS

| Check | Result |
|---|---|
| Migration `014` | ✅ validated across **THREE** orders — incl. `origin/main → 013 → 014`, the **real prod path** (neither migration has shipped). `--self-test` proves the harness can fail (6/6 mutations rejected). |
| D-07 / SC-4 (the critical one) | ✅ regression fixture is an **independent oracle** — hand-written frozen literals, never computed from `collectionName()`. Both fk-absent and fk-present states asserted. |
| **Hazard A** — adopted-demo shield | ✅ authority keyed on the **widget**, never on `ref.origin` (a shared-row property). Executor **mutation-tested it**: flipping to `origin` makes the standalone-on-channel-row fixture fail. |
| **Hazard B** — per-column persist gate | ✅ Gate A (payload keys) + Gate B (`derivedFrom[]`): a Channel with the FK loaded but `contextId` unloaded writes **nothing — not even the FK**. |
| **Hazard C** — adopted-demo FK staleness | ✅ adoption re-points the FK transactionally; backfill/creation/adoption all agree; `qdrantCollectionName` still never written there (the shield). |
| KC-19 checker | ✅ report-only (0 mutations). The **verifier actually ran it** against a throwaway prod-path DB: `4 contexts / 4 channels linked / 0 widgets / zero violations`, and proved it can fail. |
| ADR-0001 | ✅ established `docs/adr/` — there was **no** prior ADR sequence (the spec's "likely ADR-0024" was wrong). |
| Baseline | ✅ **3 failures = the same 3**; 656 → **754** passing; lint 40 |
| Migration applied to cluster? | ✅ **NO.** Only cluster contact all phase: read-only SQL + a read-only Qdrant scroll. |

**Deploy gate for KC-3 — OPERATOR:** merge KC-1 → KC-2 → KC-3 (stacked) → build/push → rollout → the
init-container applies `013` then `014`. Then: run `scripts/check-knowledge-contexts.ts` and **read the
COUNTS block, not just the exit code** (see W-1) — expect **4 contexts / 4 channels linked / 0 widgets /
zero violations**; confirm the live Qdrant collection list is **unchanged**.

**Non-blocking warnings:** (W-1) the KC-19 checker exits 0 on an *empty* DB — it prints counts, but as a
pure exit-code gate it cannot distinguish "clean" from "wrong database", so read the counts. (W-2)
`FK_USER_MISMATCH` would false-positive on a channel-bound widget whose `userId` differs from its channel
owner's — zero impact today (0 widgets). (W-3) `contentSourceService.findById`'s widget projection is
incomplete but **does not reach the resolver** — latent trap only.

### Phase 23 (KC-2) result — verifier 10/10 PASS

| Check | Result |
|---|---|
| Migration `013` | ✅ 31/31 Docker checks, **both orders**; I re-ran it independently, and the verifier **mutation-tested the anti-contamination guard** (contaminated the prior-release snapshot → it correctly refused to run) |
| D-07 byte-identity | ✅ pre-proved by a read-only prod dry-run: the backfill reproduces the 4 **live** Qdrant names byte-for-byte. Records truth, moves nothing. |
| Empty-slug trap | ✅ `NULLIF(f.slug,'')` + seeded row (SQL `COALESCE('',x)`→`''` vs TS `''`-is-falsy) |
| SQL↔TS `normalizeId` parity | ✅ `regexp_replace` on **name segments only**; `context_id` keeps the RAW slug (wire contract) |
| **Hazard A** — persist-back clobber | ✅ gate is **attribute-presence** (`hasOwnProperty` on `dataValues`), not truthiness; `isNewRecord` skipped; both projections fixed; 3 tests incl. projected+drifted → **no write** |
| **Hazard B** — whole-collection DROP | ✅ `channelId` refusal runs **first** in `cleanupExpiredWidget`; test asserts `fetch` never called with DELETE |
| **Hazard C** — zero-matching filter | ✅ widget delete re-keyed to `{key:'tags', value:'content_id:<id>'}`; test pins the **wire filter shape**, not "a delete was issued" |
| Baseline | ✅ **3 failures = the same 3** (verifier re-derived them in a throwaway worktree — Plan 02 edits that very file, so it needed proof); 605 → **656** passing; lint 40 |
| Migration applied to cluster? | ✅ **NO.** Only cluster contact was a read-only Qdrant scroll + read-only SQL. |

**🔴 Real pre-existing prod bug found (NOT introduced by KC-2):** `kernelService.deleteVectorsByWidgetId`'s
filter `{key:'widget_id'}` matches **ZERO points** — the live payload has no `widget_id` anywhere (fields
live in a `tags` array of `"key:value"` strings). **Deleting a widget has never deleted its vectors** — the
request 200s, logs success, removes nothing. KC-2's widget-delete path is re-keyed and correct, but the
**method still exists with its dead filter and no callers**; a future caller would silently delete nothing.
**Recommend deleting the method (or fixing its filter) in a follow-up.**

**Deploy gate for KC-2 — OPERATOR:** merge KC-1 first (KC-2 is stacked on it) → build/push → rollout →
the init-container applies `013`. Then assert: `channels WHERE context_id IS NULL` = **0** and
`qdrant_collection_name IS NULL` = **0**; the 4 backfilled names **byte-match** the live Qdrant
collections; **exactly 2** `chat_sessions` repaired (the other 7 untouched); **0** widget repairs (prod
has no widgets).

### Phase 22 result

| Check | Result |
|---|---|
| SC-1 — sole `cc-${` site | ✅ resolver only; KC-05 allowlist genuinely `[]` (ratchet closed) |
| SC-2 — byte-parity + no new failures | ✅ 3 failures = **the exact baseline 3** (verified by name); passing 543 → **605** (+62); lint 40 = baseline |
| SC-3 — F-01 session contextId | ✅ all write sites resolve; verifier found **3 extra `ChatSession.create` sites in `widgetService.ts` (493/547/997)** no plan listed — all already routed |
| SC-4 — F-02/F-05 channel-bound delete | ✅ `contentSourceService.ts:289` projects `channelId` + `slug` (the re-introduce-F-02-through-the-fix trap, closed) |
| SC-5 — adopted-demo D-07 shield | ✅ standalone → stored wins; channel-bound → computed channel wins. Neither backwards. |
| INV-KC | ✅ byte-identical names, no renames, no re-ingest, `chat-copilot/` untouched, no migration, no slug change |
| `npm run build` | ✅ passes; resolver **absent from `bundle.js`** (Amendment 2 hazard proven not to materialize) |

**Housekeeping fixed (2026-07-11):** the `gsd-sdk` STATE.md footgun is **closed**. It had already fired
— STATE.md read `status: completed / total_phases: 7 / percent: 100`, i.e. **the whole v1.5 milestone
marked done when only Phase 22 of 22–25 is**. Root cause: with one *shared* `## Phase Details` section,
`extractCurrentMilestone`'s slice ran past it to EOF (that heading is deliberately exempt from being a
boundary) and swallowed v1.4's `### Phase 19/20/21` headings. Fixed by nesting each milestone's phase
details under its own milestone heading and demoting phase headings to `#### ` (still matched as phases,
no longer eligible as boundaries). Verified: `phaseCount` 7 → **4**, dirs 19/20 excluded, phases
21/22/23/25 still resolve. Also added `Plan: N of M` + a body `**Progress:**` line so `state.advance-plan`
and `state.update-progress` stop erroring. Note `progress.percent` is **plan-scoped** (100% = all
*planned* plans done; only Phase 22 is planned) — `completed_phases: 1/4` is the honest signal.

**Deploy gate — OPERATOR (loop must not do these):** build + push image → `kubectl rollout restart deployment/api-service` → then the 4 runtime `human_items` in `22-VERIFICATION.md`: (1) a new foldered-channel session persists the **folder slug**; (2) the **2 pre-existing broken rows are UNCHANGED** (D-07 — Phase 22 fixes the write path only; repairing them is KC-12/Phase 23); (3) the channel-bound delete target (**note: prod has 0 widgets / 0 content_sources, so this path has no live data to exercise yet**); (4) the chat UI still works post-rebuild.

### ✅ Audit gate PASSED (2026-07-11, operator-authorized read-only run)

Operator authorized the loop to run the read-only audit itself. Results:
`.planning/phases/22-centralized-knowledge-context-resolver/22-AUDIT-RESULTS.md`.
**Q1 = 0 rows · Q2 = 0 · Q3 = 0 rows → PASS. Phase 22 executes under Option B.**

**Headline: the `widgets` table is EMPTY in prod (0 widgets, 0 content_sources)** — against a plainly
live DB (4 users, 4 channels, 4 folders, **2,429 videos**, 9 chat_sessions). So the entire widget
divergence class, adopted demos included, **does not exist**; the D-07 risk that triggered the HALT is
**empirically zero**. The stored-column shield is still correct to build (the demo/adoption flow is live
*code*, one signup away from creating the class) — but nothing currently depends on it.

**Live data is channels, and KC-1 reproduces all of it byte-identically:** all 4 channels are foldered
(0 folderless), so the resolver yields `cc-{userId}-{folder.slug}-default` — matching all 4 live Qdrant
collections (+2 `-memory`) exactly. **INV-KC holds for 100% of live data.**

**Two audit-script bugs that would each have produced a confident FALSE PASS** (both fixed in the script):
1. Wrong DB name — it's **`youtube_rag`**, not `ragwidget` (failed loudly; caught).
2. **Silent Qdrant failure** — `wget` doesn't exist in the qdrant image and stderr was piped to
   `/dev/null`, so Q4 returned an **empty list that read as a clean PASS**. Must fetch via `curl` from
   the api-service pod. Also: default kubectl context is the **dormant GKE SIT** cluster — must use
   `KUBECONFIG=~/.kube/vke-prod-config` or you audit a dead cluster.

**🔴 Bonus: F-01 is live in prod.** 2 of 9 `chat_sessions` store a raw `channelId` as `context_id`
instead of the folder slug `claude` — and those collections **do not exist in Qdrant**, so those two
sessions retrieve **nothing** today. KC-03's fix is confirmed load-bearing, and **KC-12** (legacy
session repair, Phase 23) has a bounded workload: **exactly 2 rows**.

Pre-existing orphan collections documented (a deleted channel, a deleted user, and test fixtures) —
not KC-1 regressions, cleanup out of scope.

**The KC-1 HALT is RESOLVED** (operator ruling, Option C — see `HALT-kc1-userid.md` header and
`../../KC1_USERID_DECISION.md`). Spec §6 amended ×4. Phase 22 replanned with the ruling + the
plan-checker's B-1 and S-1..S-4 folded in.

**What the loop is waiting for — the operator runs this (needs prod `kubectl`; hard stop for the loop):**

```
rag-widget/.planning/phases/22-centralized-knowledge-context-resolver/22-AUDIT.sh
```

Read-only. It proves D-07 byte-safety for data that already exists, before any code lands.
**Pass conditions (all three):**
1. **Q1** — divergent standalone widgets are **adopted demos only** (`is_adopted_demo = t` on every row).
   Any `f` row = unshielded divergence.
2. **Q2** — `null_userid_standalone = 0` (the new resolver throws on those).
3. **Q3** — every standalone widget with no stored name has **no** Qdrant collection, or one under
   `cc-{its own user_id}-…` (cross-check against Q4's live collection list).

**ALL THREE PASS →** the loop executes Phase 22 (Option B stands).
**ANY FAIL →** HALT again; documented fallback is **Option A** (message-`user_id` override at the ingest
call site) with the evidence in hand.

**To resume:** report the audit results, then re-invoke the loop.

### Phase 25 (KC-4) result — verifier 3/4 in code, 4th deploy-gated

| Check | Result |
|---|---|
| SC-1/2 — F-04 | ✅ Fixed at **THREE** sites, not the spec's two. The third — `widgetController.getWidgets` — is the **list** bug the spec never named: it made `/widgets` render **empty** for anyone owning standalone widgets. Verifier reverted each site individually; each revert produced **named** failures, and the UC control stayed green (the fix is targeted, not blanket). |
| The oracle | ✅ `scripts/validate-f04-queries.sh` — **real Sequelize against a throwaway `postgres:15`**. UA **2≠4**, UB **0≠2**, UC **1===1**; empty `IN` matches zero rows. `--self-test` rejects 3 corrupted seeds. Cannot reach a real DB (hard-coded container/port, `unset DATABASE_URL`, no override flag). This is what makes the F-04 test story *provable* rather than merely green. |
| SC-3 — routing triple | ✅ All three legs. `/knowledge` at ingress **line 62**, catch-all at **150**. Verifier moved the block below the catch-all: **only ORDERING went red — both presence assertions stayed green.** Proof that a presence-only check would have passed on a config serving the landing page at `/knowledge` (HTTP 200, no error). |
| B-9 — the wrong number | ✅ Indexed-video total comes from `/api/overview.counts.videos`, never `config.videoCount` (YouTube's *reported* total). Degrades to `null` and **omits** the clause rather than printing a confident "0". |
| Permissions | ✅ Not widened. Non-admins keep the standalone CTA; both sides asserted. |
| Invariants | ✅ Zero diff under `src/services/context/`, `database/`, `chat-copilot/`. **Zero migrations.** No collection-name string changed. `overviewController` has **0** resolver references — it reads the stored truth KC-2/KC-3 materialized. |
| Baseline | ✅ **857 passing**; **3 failures = the same 3, confirmed BY NAME**; lint **40** |
| Deploy? | ✅ **NO.** `ingress.yml` was *edited*, never applied. No kubectl, no build/push. |

**Mutations: 39 applied / 38 caught / 1 genuine no-op (substituted).**

## ✅ DEPLOY GATE — **CLOSED 2026-07-13.** v1.5 IS LIVE ON VULTR.

Operator authorized the loop to run the deploy itself (hard stops lifted by explicit instruction).
Merged kc1→kc2→kc3→kc4 into `main` (`497ba5f`), pushed, built `linux/amd64`, pushed
`sha256:be7e960f…`, applied the ingress surgically, rolled out. Init-container applied **013** then
**014**. Running pod's digest matches the pushed digest.

**Live verification — all green:** Qdrant **16 collections BYTE-IDENTICAL** before/after (D-07 holds,
zero renamed); `channels.context_id` null = **0**; all 4 channel names byte-match live Qdrant; KC-19
checker **5 contexts / 4 channels (4 linked) / 1 widget (1 linked) / zero violations** (counts block read,
not just the exit code); KC-12 repaired the **2** legacy sessions (2 → 0); `/knowledge` serves the
**dashboard** (not the landing page); `/api/overview` **401** (mounted+guarded) vs **404** on a bogus path.

### Two things the deploy caught that no prior check did

1. **The prod widget count changed from 0 → 1** (`test-widget-01`, standalone, created *during* the loop's
   own work). Every prior phase was verified against a **0-widget** prod, and 014's widget-backfill path had
   never touched real data. Caught by taking a BEFORE snapshot. Preflighted the exact row through a
   throwaway Postgres on the real prod path (013→014) *before* deploying: stored name byte-identical, FK
   linked, `origin=widget`. Corrected the expected counts from "4 contexts / 0 widgets" to **5 / 1**.

2. **🔴 INSTANCE ELEVEN — `/knowledge` was registered in a file that does not deploy production.**
   The live ingress renders from **`kubernetes/overlays/production/ingress-prod.yaml`**, NOT
   `kubernetes/ingress.yml` (which CLAUDE.md's checklist names). `/knowledge` was absent from the overlay →
   it fell to the `/` catch-all → **the marketing landing page, HTTP 200, no error.** *Every automated check
   was green*: the path was present, correctly ordered, and the verifier had mutation-tested that ordering.
   All correct — against the wrong file. Caught **only** by `kubectl diff` against the live cluster.
   Fixed in `a503ae0` (overlay + the CLAUDE.md checklist that was the root cause).
   Also: applying `kubernetes/ingress.yml` to prod would have **stripped** the live cert-manager TLS issuer,
   ingress class, CORS and rate-limit annotations — so the ingress was applied **surgically** (render the
   overlay, extract only `rag-widget-ingress`, diff until the change was exactly `+ path: /knowledge`).

### The lesson worth keeping

Ten of the eleven defects were caught by **running a check against the broken state**. The eleventh was
caught by **`kubectl diff` — comparing the artifact against the thing it actually deploys to.** A check can
be well-constructed, genuinely able to fail, and mutation-tested, and still be worthless if it points at the
wrong target. **Verify against the running system, not the repo.**

<details><summary>Original operator deploy-gate checklist (now executed — kept for the record)</summary>

1. **Merge in stack order:** kc1 → kc2 → kc3 → kc4.
2. **Build + push** the api-service image; `kubectl rollout restart deployment/api-service`.
   The init-container applies **013** then **014** (neither has ever shipped — this is the real prod path,
   and it is the order the Docker validation exercised).
3. **`kubectl apply -f kubernetes/ingress.yml`** — required for `/knowledge`, and easy to forget because
   nothing fails loudly without it.
4. **Run `scripts/check-knowledge-contexts.ts` and READ THE COUNTS BLOCK, not just the exit code** (W-1: it
   exits 0 on an empty DB — as a pure exit-code gate it cannot tell "clean" from "wrong database").
   Expect **4 contexts / 4 channels linked / 0 widgets / zero violations**.
5. **Assert:** `channels WHERE context_id IS NULL` = 0; `qdrant_collection_name IS NULL` = 0; the 4
   backfilled names **byte-match** the live Qdrant collections; **exactly 2** `chat_sessions` repaired;
   the live Qdrant collection list is **UNCHANGED** (D-07).
6. **Browser-load `https://llmexpert.io/knowledge`** — Phase 25's SC-4, the only criterion the loop did not
   claim. **If the marketing landing page appears, the ingress leg did not take.** It returns HTTP 200
   either way; nothing errors. That is the whole reason the ordering check exists.

</details>

**Known pre-existing prod bug, NOT introduced by this milestone (from KC-2):**
`kernelService.deleteVectorsByWidgetId`'s filter `{key:'widget_id'}` matches **ZERO points** — the live
payload has no `widget_id` (fields live in a `tags` array of `"key:value"` strings). **Deleting a widget has
never deleted its vectors**; the request 200s and removes nothing. KC-2 re-keyed the widget-delete path
correctly, but **the method still exists with its dead filter and no callers**. Recommend deleting or fixing
it in a follow-up.

## Gate log (append-only)

- 2026-07-11 · setup · created llmexpert-platform branch `loop/knowledge-context`; rag-widget clean on main · AUTO · ok
- 2026-07-11 · setup · operator decisions: finish v1.4 Phase 21 first; loop stops before deploy (operator runs rollout/migration/verify) · AUTO · noted
- 2026-07-11 · run 1 · reconciled ledger vs git + `.planning/STATE.md`: **no drift**. Found Phase 21 is *unplanned* (no `21-*` dir; ROADMAP says `Plans: TBD`) · AUTO · ok
- 2026-07-11 · run 1 · **baseline recorded** on main @ b3352f6: `npm test` = 3 failed / 543 passed (2 suites: webhookController TS-error suite failure + 3 named transcriptMemoryService tests); `npm run lint` = 40 errors / 977 warnings. Matches roadmap §8 · AUTO · ok
- 2026-07-11 · run 1 · **HARD STOP — Phase 21 requires editing `chat-copilot/`.** Read-only audit: 0 of 4 RETR criteria doable in rag-widget (token budget `AgentMemoryPlugin.cs:230`, agent loop `ChatCopilotAgent.cs:159`, citation assembly `AgentMemoryPlugin.cs:224-316`, and DIAG is absent from the agent path entirely). Parked per gate-policy hard-stop row; not self-overridden · **HALT · awaiting operator**
- 2026-07-11 · run 1 · **OPERATOR RULING: option (A) — skip Phase 21, run KC-1 now.** Phase 21 stays parked; v1.4 stays open at 83%; chat-copilot freeze **stands unchanged**. This is the path roadmap §10 sanctions ("finish or explicitly park it first") · **RESOLVED · proceeding to KC-1**
- 2026-07-11 · run 1 · scaffolded v1.5 (REQUIREMENTS KC-01..24, ROADMAP phases 22–25, PROJECT/STATE). **Deliberately skipped `/gsd-new-milestone`'s `phases.clear --confirm`** — it would have deleted the Phase 19/20 artifacts unarchived (archive path still pointed at v1.3), destroying `20-VERIFICATION.md` + its 4 open UAT items. Phases 19/20 verified intact after · AUTO · ok
- 2026-07-11 · run 1 · planned Phase 22 (4 plans, spec's suggested split). Planner surfaced a §6 conflict rather than improvising: **`chatService.ts` cannot be converted** (it ships in the browser bundle — importing the resolver drags Sequelize/`pg` into `bundle.js`); it holds zero `cc-${` literals so D-03 is untouched; F-01 fix relocated to its server-side caller, KC-03 still satisfied · AUTO · ok (log back to §6)
- 2026-07-11 · run 1 · plan-checker: **2 BLOCKING.** B-1 = success criterion 4 (`contentSourceService.delete`, the sole F-02 fix) has **no automated test**, and its widget `include` omits `channelId`/`slug` — which would make the resolver read a channel-bound widget as standalone and **re-introduce F-02 through the fix itself**. B-2 = **INV-KC byte-parity break** (below) · ESCALATED
- 2026-07-11 · run 2 · **OPERATOR RULING — HALT RESOLVED: Option C** (audit, then follow §6 literally). Detail in **`../../KC1_USERID_DECISION.md`**. (1) `widget.userId` wins for standalone widgets; **no** message-userId override; throws on null. (2) **Stored-column precedence is part of the resolver contract** + `context-drift` logging — this is what shields **adopted demo widgets**, which `adoptDemoContent` deliberately leaves with `widget.userId ≠ the userId in their stored collection name` (I verified: it re-keys `Widget.userId` *and* `ContentSource.userId`, never the stored name). Neither of the original two options protected them; this does. (3) Null backfill stays in KC-2. (4) **The audit is a KC-1 entry gate, operator-run.** · **RESOLVED**
- 2026-07-11 · run 2 · amended `KNOWLEDGE_CONTEXT_ROADMAP.md` §6 with the 4 decision-doc amendments (stored-column precedence + drift logging; `chatService.ts` DO-NOT-CONVERT/browser-bundle; new `contentSourceService.delete` row incl. the `channelId`+`slug` projection fix + SC-4 unit test; audit-as-entry-gate) · AUTO · ok
- 2026-07-11 · run 2 · authored the entry-gate audit `22-AUDIT.sh` (read-only; Q1 divergent-standalone / Q2 null-userId / Q3 no-stored-name + Q4 live Qdrant collection list, with explicit pass conditions). **Operator-only** — it needs prod Postgres/Qdrant via `kubectl`, a hard stop for the loop. Verified its predicates against the schema: `widgets.channel_id` **is** nullable (`init.sql:706` drops NOT NULL), so `channel_id IS NULL` really does select standalone widgets — otherwise Q1/Q2/Q3 would have returned empty and given a **false PASS** · AUTO · ok
- 2026-07-11 · run 2 · 🛑 **PARKED AT THE AUDIT GATE.** Phase 22 replanned (ruling + B-1 + S-1..S-4 folded in) but **NOT executed**, per the ruling: execution waits on the operator's audit results · **GATE · awaiting operator**
- 2026-07-11 · run 1 · 🛑 **HALT — spec-vs-code conflict on the standalone-widget ingest `userId`.** Spec §6 `resolveForWidget` → `widget.userId`; today's code → the Pub/Sub **message's `user_id`**. Divergence ⇒ **renames the collection for existing data (D-07 violation)**; `widgets.user_id` is **nullable** ⇒ resolver **throws**, stranding imports. D-04 ("behavior-preserving except F-01/F-02/F-05") and §6's literal API contradict each other. Loop escalated per gate policy; **operator chose HALT · human review.** Write-up: `HALT-kc1-userid.md`. **No KC-1 code written or committed** · **HALT · LOOP STOPPED**

## Carry-over context (survives across phases)

- **GSD is in `rag-widget/`, not here.** Drive `/gsd-*` skills with `rag-widget` as the working dir.
  The ledger (this file, run-log) stays in `llmexpert-platform/loop/knowledge-context/`.
- **Locked decisions D-01..D-08** (roadmap §2) are settled — implement as written; a discovery that
  contradicts one HALTS for human review. Canonical name is `cc-{userId}-{contextId}-{type}`
  (dash separator, D-02). One resolver module owns the sole `cc-${` literal (D-03).
- **Do NOT touch `chat-copilot`** (§8). It rebuilds names from the `(userId, contextId)` pair and
  stays unchanged; the resolver must produce byte-identical names (INV-KC).
- **Baseline test state (record before KC-1):** `npm test` already fails on main in
  `webhookController.test.ts` and `transcriptMemoryService.test.ts` (3 failures); `npm run lint` has
  ~40 pre-existing errors (§8). KC-1 edits `transcriptMemoryService.ts` — snapshot its exact failures
  first, hold "no new failures."
- **Migrations validate in a throwaway Docker Postgres** (§8 recipe), both orders (fresh init.sql;
  prior-release + new migration). Every migration mirrors into `init.sql` (idempotent style). The real
  apply is the operator's deploy gate.
- **Branching:** one phase per branch/PR off rag-widget main (`feat/v15-kc1-resolver`, etc.; Phase 21
  gets e.g. `feat/v14-phase21-retrieval-citations`). No push — operator opens PRs.
- **Deferred / out of scope** (§9): slug-generation unification (F-06), Qdrant renames/re-ingest,
  chat-copilot context registry, demo-widget slug adoption.
- **Resume rule (learned the hard way):** on every /clear or restart, re-invoke the outer-loop role
  and reconcile this ledger against `git log` + rag-widget `.planning/STATE.md` BEFORE running a phase.

## Gate log — closing entries

- 2026-07-12 · run KC-4 · reconciled ledger vs git + `.planning/STATE.md`: branch heads match exactly; one cosmetic drift (GSD's `stopped_at` prose stale, counters correct) · AUTO · ok
- 2026-07-12 · run KC-4 · 🔶 **spec-vs-branch-base collision.** Roadmap §6 says KC-4 depends on KC-1 only, but its own KC-20 payload carries `knowledgeContextId` (KC-3's table) and `contextId` (KC-2's column). Verified against the branch — neither exists on a KC-1 base. Surfaced rather than improvised · **ESCALATED**
- 2026-07-12 · run KC-4 · **OPERATOR RULING: stack KC-4 on `feat/v15-kc3-entity`.** Milestone becomes one linear stack; overview reads real stored truth. Cost accepted: KC-4 no longer independently shippable (free — all four merge together anyway) · **RESOLVED**
- 2026-07-12 · run KC-4 · plan-checker **BLOCKING ×2 rounds, 11 blockers.** Round 1 (9): four gates that could not fail, incl. `| tail` swallowing build failures in 5 tasks and a `;` discarding a whole `&&` chain; the seed/discrimination gates had **no gate of their own** (an empty-bodied `assertSeedSanity` passed everything); a self-contradictory fixture contract. Round 2 (2): **the fix for the seventh defect introduced the eighth** — a line-based grep against a two-line ternary that **passed on entirely unfixed code**. Both rounds fixed; PASS at iteration 3 · AUTO · ok
- 2026-07-12 · run KC-4 · executed 3 plans in 2 waves. **39 mutations / 38 caught / 1 no-op.** Executors found instances **9** (a mutation harness `\n`-anchored against a **CRLF** file — mutations "survived" that were never applied) and **10** (gates matching their own explanatory comments, ×3). All caught before shipping · AUTO · ok
- 2026-07-12 · run KC-4 · verifier **PASS 3/4**; SC-4 correctly left as `human_items` (deploy-gated). Verifier reproduced the ingress mutation itself: moving `/knowledge` below the catch-all reddens **only** ORDERING while both presence checks stay green · AUTO · **advance**
- 2026-07-12 · run KC-4 · hazard closed (`b88691b`): wired the F-04 oracle into `package.json` (`npm run validate:f04`). It was the only falsifier of the hand-written Sequelize fake and ran **only when someone remembered** · AUTO · ok
- 2026-07-12 · **🏁 QUEUE EMPTY. Loop stops here per README step 7.** All four v1.5 phases loop-complete. Nothing pushed. The deploy gate for all four is the operator's · **HANDOFF**

## What the loop learned (worth carrying to the next cycle)

The milestone's signature defect — **a check that passes because it checked nothing** — reached **ten**
instances. Three of them appeared *in this phase*, and one was introduced *by the fix for the previous one*.
Vigilance did not catch them. Two mechanical devices did:

1. **Run the gate against the broken state and watch it fail — as an executable step, not advice.**
   (25-01 Task 2's `STEP 0`.) Every one of the three was caught by *running* a check, never by reading one.
2. **An independent oracle whose authority outranks the mock.** The Jest suite is entirely mocked — a
   hand-written fake of Sequelize is *a belief about* Sequelize. `validate-f04-queries.sh` runs the real
   thing against a real (disposable) Postgres. Contract: **if the oracle disagrees with the fake, the fake
   is wrong.**

Corollary worth keeping: a grep gate that greps for a string its own honest comment must contain **cannot
pass**. Scope gates to executable lines — and then prove they still discriminate.

- 2026-07-13 · deploy · **OPERATOR LIFTED THE DEPLOY HARD STOPS** ("go ahead and do the deploy"). Surfaced first that Vultr = the only env (so "testing" = prod), that this merges 72 unreviewed commits, and that 013/014 write to the live DB. Operator chose **full deploy** · **AUTHORIZED**
- 2026-07-13 · deploy · 🔴 **BEFORE-snapshot found prod widgets 0 → 1.** All of 22/23/24 were verified against a 0-widget prod; 014's widget backfill had never touched real data. Preflighted the exact row through throwaway Postgres on the real prod path before deploying (stored name byte-identical, FK linked). Corrected expected counts 4/0 → **5/1** · AUTO · ok
- 2026-07-13 · deploy · 🔴 **INSTANCE ELEVEN: `/knowledge` was in `kubernetes/ingress.yml`, but prod deploys from `overlays/production/ingress-prod.yaml`.** Live ingress had no `/knowledge` → landing page at HTTP 200. **Every automated check was green against the wrong file.** Caught only by `kubectl diff`. Root cause = CLAUDE.md's checklist. Fixed `a503ae0` · AUTO · **fixed before it shipped**
- 2026-07-13 · deploy · ⚠️ `kubectl apply -f kubernetes/ingress.yml` would have **stripped** live TLS/CORS/rate-limit annotations; the full overlay would have flipped chat-copilot `Production`→`Development`. Applied the ingress **surgically** (rendered overlay → extracted `rag-widget-ingress` only → diffed to exactly `+ path: /knowledge`) · AUTO · ok
- 2026-07-13 · deploy · ✅ **VERIFIED LIVE.** D-07: 16 Qdrant collections **byte-identical**. KC-19: 5 contexts / 4 channels (4 linked) / 1 widget (1 linked) / **zero violations** (counts block read). KC-12: 2 → 0. `/knowledge` = **dashboard**, not landing page. `/api/overview` 401 vs 404 control · **DEPLOY GATE CLOSED**
- 2026-07-13 · 🏁 **LOOP COMPLETE.** v1.5 planned, executed, verified, deployed and verified live. Eleven instances of the signature defect; all eleven caught before reaching users.
