# HALT — KC-1 spec-vs-code conflict: which `userId` names a standalone widget's collection?

> ## ✅ RESOLVED 2026-07-11 — Option C (audit, then follow §6 literally)
>
> **Ruling doc: [`../../KC1_USERID_DECISION.md`](../../KC1_USERID_DECISION.md)** — its §6 recommendation and
> §8 amendments are the binding detail. Summary of what was decided:
>
> 1. **`widget.userId` wins** for a standalone widget (§6 as written). `resolveForWidget` takes **no**
>    message-userId override and **throws** on null `widget.userId`, matching today's read paths.
> 2. **Stored-column precedence is now part of the resolver contract** — a persisted
>    `widget.qdrantCollectionName` beats any computed name at every consuming site, and disagreement logs
>    `context-drift {widgetId, stored, computed}`. **This is what shields adopted demo widgets**, which
>    `adoptDemoContent` deliberately leaves with `widget.userId != the userId in their collection name`.
>    (Verified in code: it re-keys `Widget.userId` *and* `ContentSource.userId` but never the stored name.)
>    This was the real answer the original two-way framing below missed.
> 3. **Null-userId backfill stays in KC-2**, contingent on the audit finding zero reachable nulls.
> 4. **The audit is a KC-1 entry gate**, run by the operator (needs prod access — a hard stop for the loop):
>    `rag-widget/.planning/phases/22-centralized-knowledge-context-resolver/22-AUDIT.sh`.
>    **If it fails, HALT again** — documented fallback is Option A with evidence in hand.
>
> `KNOWLEDGE_CONTEXT_ROADMAP.md` §6 has been amended (4 amendments; search "AMENDMENT").
> Phase 22 is **replanned and unblocked, but gated on the operator's audit results.**

**Raised:** 2026-07-11 · **Status:** ✅ RESOLVED (Option C) — was: OPEN, blocking Phase 22 (KC-1) execution
**Called by:** operator, on the loop's escalation (gate-policy row: *"a resolver change that would alter a
produced collection name for any existing input (breaks INV-KC byte-parity) → ESCALATE · confirm before it lands"*).
Operator elected to treat it as a **D-xx-class conflict → HALT for human review** rather than let the loop pick.

**Nothing has landed.** Branch `feat/v15-kc1-resolver` contains **zero code commits** — only the v1.5
planning scaffold. The four Phase 22 plans are written (`.planning/phases/22-centralized-knowledge-context-resolver/`,
gitignored, on disk) but **not executed**.

---

## The conflict in one line

`KNOWLEDGE_CONTEXT_ROADMAP.md` §6 specifies `resolveForWidget` returns **`widget.userId`**. The code it is
meant to replace uses the **Pub/Sub message's `user_id`** on the standalone-widget ingest path. Where those
disagree, adopting the spec **changes the Qdrant collection name for existing data** — which D-07 forbids.

## Evidence (verified against `main` @ b3352f6, 2026-07-11)

**The spec (§6, "Resolver API"):**

```ts
// else → { userId: widget.userId, contextId: widget.slug || widget.id }
export async function resolveForWidget(widget: Widget): Promise<KnowledgeContextRef>;
```

**The code today** — `src/services/transcription/transcriptMemoryService.ts`, `processWidgetContent`:

```ts
let effectiveUserId: string = user_id;        // ← the Pub/Sub MESSAGE's user_id
...
if (widget.channelId) {
  channel = await Channel.findByPk(widget.channelId);
  effectiveUserId = channel.userId;           // channel-bound: overridden to the CHANNEL's owner
  ...
} else {
  collectionIdentifier = widget.slug || widget.id;
  // standalone: effectiveUserId is NEVER reassigned — it stays = the message's user_id
}
// → cc-${effectiveUserId}-${collectionIdentifier}-default
```

So:
- **channel-bound widget** → spec and code agree (both end at `channel.userId`). No issue.
- **standalone widget** → code uses **message `user_id`**; spec says **`widget.userId`**. These are two
  different sources of truth and nothing in the schema forces them to agree.

**Two concrete failure modes if the spec is followed literally:**

1. **Silent rename / orphaned vectors (D-07 violation).** Any standalone widget where
   `widget.userId != message.user_id` gets a *different* collection name after KC-1. Its existing vectors
   stay in the old collection and become unreachable. D-07: *"Existing Qdrant collections are never renamed
   and content is never re-ingested."* The repo's own fixtures show the two values diverging
   (`tests/unit/services/transcriptMemoryService.enrichment.test.ts:145` `userId: 'aaaaaaaa-bbbb-…'` vs `:280`
   `user_id: 'user-uuid-9999'`) — synthetic, but proof that nothing enforces equality.
2. **Hard failure on a nullable column.** `widgets.user_id` **is nullable** — `src/db/models/Widget.ts:78`
   (`public userId!: string | null`), added later by `ALTER TABLE widgets ADD COLUMN IF NOT EXISTS user_id`
   + backfill (`database/init.sql:691`, `:769`). Today a standalone widget with a null `userId` ingests fine
   off the message's `user_id`. Under the spec's resolver it would **throw** → the import dies and the
   ContentSource is stranded.

## Why this is a real fork and not a typo

The spec is internally inconsistent here, which is why it needs a human:

- **D-04 says the resolution rules are preserved exactly** and M1/KC-1 is *"behavior-preserving except the
  named bug fixes."* The named fixes are **F-01, F-02, F-05** — the standalone-ingest `userId` source is
  **not** among them. On this reading, changing it is an unnamed behavior change and therefore out of scope.
- **§6's literal resolver API says `widget.userId`.** On that reading, the change is mandated.

Both cannot hold. D-04 + D-07 (locked decisions) point one way; the §6 API sketch (not a locked decision)
points the other.

## Options

| | Option | Consequence |
|---|---|---|
| **A** | **Preserve today's behavior** — message `user_id` stays authoritative on the standalone ingest path; the resolver takes an explicit `userId` override for that call site; log a `context-drift` warning when `widget.userId` disagrees. | Byte-identical names, no renames, survives the null case. Upholds D-04/D-07. **Deviates from §6's literal API** → §6 must be amended. *(This was the loop's recommendation.)* |
| **B** | **Follow §6 literally** — `resolveForWidget` always returns `widget.userId`. | Simpler, matches the written API. But risks renaming collections for divergent standalone widgets (orphaning their vectors) and throws on null `userId`. **Violates D-07** unless you first prove `widget.userId == message.user_id` for every standalone widget with vectors, and backfill the nulls. |
| **C** | **B, but de-risked first** — run a read-only audit on prod: for every standalone widget holding vectors, does `widget.userId` equal the `user_id` its content was ingested under? Plus: how many have a null `userId`? If zero divergence and zero nulls, B is safe and the spec needs no change. | Costs one audit query. Turns the guess into a fact. |

## What a human needs to decide

1. **Which source of truth wins for a standalone widget's `userId`** — the widget row, or the ingest message?
2. If the answer is "the widget row" (B), **who backfills `widgets.user_id` where it is null**, and is that
   Phase 22 work or Phase 23 (KC-2, materialized identity) work?
3. Amend `KNOWLEDGE_CONTEXT_ROADMAP.md` §6 accordingly — the resolver API as written cannot be implemented
   as-is without answering (1).

## Also blocking, but routine (fix during replan, no human needed)

From the plan-checker's review of the four Phase 22 plans:

- **B-1 — Success criterion 4 has no automated test.** `contentSourceService.delete` is the *sole*
  implementation of SC-4/F-02 and nothing tests it. Its widget `include` projects only
  `['id','qdrantCollectionName','userId']`; **without adding `channelId` and `slug`, the resolver sees a null
  `channelId` and treats a channel-bound widget as standalone — re-introducing F-02 through the fix itself.**
  Needs `tests/unit/services/content/contentSourceService.test.ts`. The spec's SC-4 explicitly asks for a unit
  test; the plans delivered only the log-inspection half.
- **S-1** — 22-03 misses a live suite: `tests/unit/services/transcriptMemoryService.enrichment.test.ts` (note:
  *not* under `tests/unit/services/transcription/`) exercises the three blocks 22-03 rewrites, currently passes,
  and is absent from the plan's verify commands.
- **S-2** — two `<verify>` greps are logically broken: `grep -c 'cc-${' fileA fileB | grep -qv ':[1-9]'` passes
  when *either* file is clean. Replace with `! grep -q 'cc-${' <files>`.
- **S-3** — `widgetService.deleteWidgetVectors:903` has an inner `if (!widget.qdrantCollectionName) return;` the
  plan doesn't address; leaves the new resolver routing dead for null-column widgets.
- **S-4** — the KC-05 guardrail goes transiently red *inside* 22-02 (allowlist not yet shrunk); note it so an
  executor doesn't mistake it for a new failure.

## Separately: a second §6 deviation, already resolved (no human needed)

§6's call-site table says convert `src/services/chat/chatService.ts`. **It cannot be converted as written** —
that file ships in the **browser bundle** (`webpack.config.js` entry `src/views/index.tsx` →
`src/views/widgets/components/WidgetChatInterface.tsx:7` imports it), so importing the resolver would drag
Sequelize/`pg` into `public/js/bundle.js`. It holds **zero** `cc-${` literals, so D-03 is untouched. The F-01
fix is relocated to its server-side caller (`persistentChatService`, which passes no `contextSlug` and so falls
back to the raw channelId — the same bug), which still satisfies KC-03. `npm run build` is the gate. **§6's
table should be amended to say so.**
