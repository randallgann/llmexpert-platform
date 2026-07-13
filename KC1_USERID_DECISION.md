# KC-1 HALT — Which `userId` Names a Standalone Widget's Collection?

> **Status: OPEN decision** — blocks Phase 22 (KC-1) execution. Raised 2026-07-11 by the
> knowledge-context loop; escalated per gate policy (a resolver change that would alter a produced
> collection name for existing input breaks INV-KC byte-parity). **Nothing has landed** — branch
> `feat/v15-kc1-resolver` has zero code commits. Source HALT:
> [loop/knowledge-context/HALT-kc1-userid.md](loop/knowledge-context/HALT-kc1-userid.md) ·
> Spec: [KNOWLEDGE_CONTEXT_ROADMAP.md](KNOWLEDGE_CONTEXT_ROADMAP.md) §6.
>
> This document adds four code-verified findings that **narrow the conflict considerably** relative
> to the HALT write-up, then lays out the options, tradeoffs, and a recommendation.

## 1. The conflict in one line

Every Qdrant collection is named `cc-{userId}-{contextId}-{type}`. For a **standalone widget**
(no `channelId`), the KC-1 spec says the new central resolver returns **`widget.userId`**
(`KNOWLEDGE_CONTEXT_ROADMAP.md:174`), but the ingest code it replaces uses the **Pub/Sub message's
`user_id`** (`transcriptMemoryService.ts:384`). Where those two values disagree, adopting the spec
changes the collection name for existing data — which locked decision **D-07** ("existing
collections are never renamed, content never re-ingested") forbids, and locked decision **D-04**
("resolution rules preserved exactly; M1 is behavior-preserving except named fixes F-01/F-02/F-05")
also forbids, since this change is not among the named fixes.

**The spec is internally inconsistent: §6's literal API contradicts D-04 + D-07. A human has to pick.**

```mermaid
flowchart LR
  subgraph candidates["Three candidate sources of truth for a standalone widget's userId"]
    MSG["1 · Pub/Sub message user_id<br/><i>what ingest uses today</i>"]
    ROW["2 · widgets.user_id column<br/><i>what §6 specifies — and what reads already use</i>"]
    STORED["3 · widgets.qdrant_collection_name<br/><i>stored at creation — what reads consult FIRST</i>"]
  end
  MSG --> NAME["cc-{userId}-{contextId}-default"]
  ROW --> NAME
  STORED -->|"already a full name"| NAME
```

The HALT frames this as a two-way fork (message vs. row). The verified picture below shows it is
really a **three-source design** in which the stored column, not either computed value, is what
actually protects existing data on the read side.

## 2. Where `userId` actually comes from today (verified against main)

### Ingest path (write side)

```mermaid
flowchart TB
  A["API: add content to widget<br/>(upload / URL / YouTube)"] --> B{"validateWidgetAccess<br/>contentSourceService.ts:408"}
  B -->|"widget.userId == caller"| OK["request accepted"]
  B -->|"channel.userId == caller<br/>(channel-bound only)"| OK
  B -->|"neither"| DENY["403 — never reaches ingest"]
  OK --> PS["Pub/Sub completion message<br/>carries user_id = caller"]
  PS --> P{"processWidgetContent<br/>transcriptMemoryService.ts:363<br/>widget.channelId set?"}
  P -->|"yes (channel-bound)"| CH["userId = channel.userId<br/>contextId = folder.slug else channel.id<br/><b>spec and code AGREE</b>"]
  P -->|"no (standalone)"| SA["userId = MESSAGE user_id<br/>contextId = widget.slug else widget.id<br/><b>spec says widget.userId instead</b>"]
  CH --> Q["chat-copilot import →<br/>vectors land in cc-{userId}-{contextId}-default"]
  SA --> Q
```

### Read / delete paths (all already keyed off the widget row, not the message)

```mermaid
flowchart TB
  R1["guardrail search<br/>intentClassifier.ts:129"] --> S1{"stored<br/>widget.qdrantCollectionName?"}
  S1 -->|present| T["use STORED name<br/>(protects adopted demos)"]
  S1 -->|null| U["compute from widget.userId<br/>THROWS if null — intentClassifier.ts:296"]
  R2["kernel create / query<br/>kernelService.ts:495"] --> U2["compute from widget.userId<br/>THROWS if null — kernelService.ts:497"]
  R3["vector delete<br/>widgetService.deleteWidgetVectors:903"] --> S2{"stored name?"}
  S2 -->|present| T
  S2 -->|null| V["silent no-op<br/>(the F-02-adjacent gap KC-2 fixes)"]
```

### Summary matrix — standalone widgets only

| Path | userId source today | Behavior if `widget.userId` is null |
|------|--------------------|-------------------------------------|
| Ingest — `processWidgetContent` (`transcriptMemoryService.ts:384`) | **message `user_id`** | works (message value used) — but see Finding 1: such a request can't pass the access check anyway |
| Guardrail search — `intentClassifier.ts:129` | stored column, else **`widget.userId`** | **throws** (`:296`) if stored column also null |
| Kernel create/query — `kernelService.ts:495-509` | **`widget.userId`** | **throws** (`:497`) |
| Vector delete — `deleteWidgetVectors` (`widgetService.ts:903`) | stored column only | silent no-op |
| Widget creation — `createWidgetCentric` (`widgetService.ts:803`) | creator's id, persisted to both `widget.userId` **and** the stored name | n/a — always set |
| Demo creation — `demoWidgetService.ts:44-56` | `DEMO_ACCOUNT_ID`, persisted to both | n/a — always set |

## 3. Four findings that narrow the HALT

**Finding 1 — the API already forces the two values to be equal at ingest time.**
`validateWidgetAccess` (`contentSourceService.ts:408-433`) only admits a standalone-widget content
request when `widget.userId === caller`, and the caller's id is what becomes the message `user_id`.
So for every ingest reachable through the API today, **message `user_id` equals `widget.userId` by
construction** — Options A and B below produce byte-identical names for all *future* traffic. The
fork only matters for (a) historical rows ingested under older rules, and (b) any non-API publisher
into the Pub/Sub topic.

**Finding 2 — §6 is not a typo: the read side already implements it.**
`intentClassifier.ts:296`, `kernelService.ts:497`, and (dead) `widgetService.ts:782` all compute
from `widget.userId` and throw on null. The spec's `resolveForWidget` matches the *read* paths; the
HALT's framing ("the code uses message user_id") is true only of the one ingest site. The real
question is whether write-side behavior should converge on the read side's answer.

**Finding 3 — adopted demo widgets are the one *real, by-design* divergence class.**
`createDemoWidget` stores `cc-{DEMO_ACCOUNT_ID}-{widget.id}-default` and comments "so adoption
needs no rename"; `adoptDemoContent` then re-keys `widget.userId` to the adopting user **without
touching the stored collection name** (`demoWidgetService.ts`). After adoption,
`widget.userId ≠ the userId inside the collection name` — permanently and on purpose. These
widgets are protected today **only** because reads consult the stored column first. Neither Option
A nor Option B protects them; **stored-column precedence does.** Note also that
`adoptDemoContent` re-keys `ContentSource.userId` rows too — so an audit comparing
`widget.userId` to `content_sources.user_id` would *miss* this class entirely; the audit must
compare against the stored collection-name prefix instead (§7).

**Finding 4 — the null-`userId` "hard failure" mostly already exists.**
`widgets.user_id` is nullable (`Widget.ts:78`; added by `ALTER TABLE` + backfill-from-channel,
`init.sql:691`, `:769`). But: standalone creation always sets it, the backfill covers channel-bound
rows, a null-userId standalone widget cannot pass `validateWidgetAccess` to ingest anything, and
the read paths already throw for it. A resolver that throws on null changes nothing *reachable* —
the audit (§7) confirms whether any such rows exist at all.

```mermaid
sequenceDiagram
  participant U as Anonymous visitor
  participant D as demoWidgetService
  participant W as widgets row
  participant Q as Qdrant
  U->>D: try demo (YouTube URL)
  D->>W: create — userId = DEMO_ACCOUNT_ID<br/>stored name = cc-DEMO-{id}-default
  D->>Q: import first chunk → cc-DEMO-{id}-default
  U->>D: sign up → adoptDemoContent(widgetId, newUserId)
  D->>W: userId = newUserId · stored name UNCHANGED
  Note over W,Q: widget.userId ≠ userId in collection name — forever
  U->>Q: chat query → stored-column-first read → cc-DEMO-{id}-default ✓ finds vectors
  Note over Q: a resolver computing cc-{newUserId}-{id}-default instead<br/>would look in an EMPTY collection → demo content silently lost (D-07 violation)
```

## 4. The failure modes D-07 is guarding

| # | Failure | Trigger | Verified reality |
|---|---------|---------|------------------|
| 1 | **Silent rename / orphaned vectors.** Resolver produces a different name than the one the data lives under; old vectors become unreachable, deletes miss them. | Any standalone widget where the historical ingest userId ≠ `widget.userId` | Adopted demo widgets are a confirmed instance (Finding 3) — but they are shielded by stored-column-first reads, *provided every converted call site keeps that precedence* |
| 2 | **Hard failure on null.** Resolver throws where today's ingest would proceed; import dies, ContentSource stranded at `memory_import`. | Standalone widget with null `userId` receiving content | Unreachable through today's API (Finding 4); audit confirms the historical count |

The corollary of failure mode 1: the load-bearing invariant is **"never recompute what is already
stored"** — exactly the stored-first rule the spec itself adopts for channels in KC-09/KC-2. The
A-vs-B choice only governs the *fallback computation* and the one write site where a message
`user_id` even exists.

## 5. Options

```mermaid
flowchart TB
  START{"Who is the source of truth for a<br/>standalone widget's userId?"}
  START -->|"the ingest message"| A["<b>Option A — preserve behavior</b><br/>resolver takes explicit userId override<br/>at the ingest call site only;<br/>log context-drift on disagreement"]
  START -->|"the widget row"| B["<b>Option B — follow §6 literally</b><br/>resolveForWidget always returns widget.userId"]
  START -->|"prove it first"| C["<b>Option C — audit, then B</b><br/>read-only prod audit;<br/>if only adopted demos diverge and no nulls exist,<br/>B is byte-safe → land B + amend §6"]
  A --> AMEND1["§6 must be amended<br/>(API grows an override param)"]
  B --> RISK["unproven byte-parity for historical rows;<br/>relies entirely on stored-column precedence<br/>for adopted demos"]
  C --> SAFE["decision made on facts;<br/>spec amended once, minimally"]
```

| | Option | Upholds D-04/D-07? | Spec change needed | Cost / risk |
|---|--------|--------------------|--------------------|-------------|
| **A** | **Preserve today's behavior** — message `user_id` stays authoritative at the ingest call site via an explicit `userId` override parameter; `context-drift` warning when it disagrees with `widget.userId`. *(The loop's original recommendation.)* | Yes, byte-identical by construction | §6 API gains an override param; contract becomes two-headed ("row, except at ingest") | Carries the read/write split forward into the new abstraction; the resolver's answer depends on who's asking. Given Finding 1, buys byte-safety only against *hypothetical* divergent history |
| **B** | **Follow §6 literally** — `resolveForWidget` returns `widget.userId`, throws on null. | Only if no divergent-and-unshielded rows exist — **currently unproven** | §6 unchanged, but must gain an explicit stored-column-precedence note (see §6 below) | One clean contract matching the read side. Risk concentrated in historical data and in any converted call site that drops stored-first precedence (the HALT's B-1 shows how easy that is: `contentSourceService.delete` projecting only 3 widget attributes re-introduces F-02) |
| **C** | **B, de-risked by a read-only audit first** — enumerate divergent and null rows in prod before landing anything. | Yes — turns B's assumption into a checked fact | Same as B, plus the audit findings recorded in the phase docs | One SQL pass + one Qdrant listing (§7). If the audit surprises, fall back to A with evidence in hand |

**What A and B actually disagree on, after the findings:** nothing for future API traffic
(Finding 1), nothing for adopted demos (shielded by stored column either way, Finding 3), nothing
for nulls (unreachable, Finding 4). The residual difference is historical standalone rows ingested
before the current access check — a set whose size nobody has measured. That is precisely what the
audit answers.

## 6. Recommendation

**Option C: run the audit, then land B — with two hard riders. Fall back to A only if the audit
finds unshielded divergence.**

Rationale: the spec's `widget.userId` is not an arbitrary API sketch — it is what every read path
already does. Option A would enshrine the read/write split inside the very abstraction KC-1 exists
to eliminate, to defend against a divergence class that (per Findings 1–4) is either impossible
going forward, already shielded, or measurable in one query. Byte-parity (INV-KC) is preserved not
by picking the message's value, but by *proving* the two values coincide wherever data exists and
letting the stored column shield the one class where they deliberately don't.

The riders, without which B is unsafe:

1. **Stored-column precedence is part of the resolver contract, not call-site trivia.** Every
   converted read/delete site must keep `widget.qdrantCollectionName` first (adopted demos depend
   on it). Amend §6 to say `resolveForWidget` — or its callers, consistently — return the stored
   name when present and log `context-drift` `{widgetId, stored, computed}` when it disagrees with
   the computed value. This is exactly the KC-09 rule the spec already prescribes for channels,
   applied one phase early to widgets. Fold the HALT's B-1 fix in here: `contentSourceService.delete`
   must include `channelId` and `slug` in its widget projection, with a unit test (spec SC-4 already
   demands one).
2. **The audit is a phase gate, not advice.** If it finds any standalone widget whose vectors live
   under a name the post-KC-1 read path would not produce (stored column null AND historical ingest
   userId ≠ `widget.userId`), that row set goes to the human before any code lands — that's the
   D-07 line. Expected result based on the code archaeology: divergent set = adopted demo widgets
   only (all shielded), null set = 0.

Decision answers, in the HALT's terms: **(1)** the widget row wins, with the stored column above
both; **(2)** null backfill is not needed for KC-1 if the audit confirms zero reachable nulls — the
materialized-identity work stays in KC-2 where the spec put it; **(3)** §6 amendments are listed
below.

## 7. The audit (run before Phase 22 executes)

Read-only, against prod Postgres + Qdrant. Note: `content_sources.user_id` is **re-keyed on demo
adoption** (`adoptDemoContent`), so it cannot serve as ingest-time provenance — compare against the
stored collection-name prefix and the live Qdrant collection list instead.

```sql
-- 1. Standalone widgets whose stored collection name embeds a DIFFERENT userId
--    than widget.user_id (expected: exactly the adopted demo widgets)
SELECT id, user_id, slug, qdrant_collection_name,
       (qdrant_collection_name LIKE 'cc-00000000-0000-0000-0000-000000000001-%') AS is_adopted_demo
FROM widgets
WHERE channel_id IS NULL
  AND qdrant_collection_name IS NOT NULL
  AND qdrant_collection_name NOT LIKE 'cc-' || user_id || '-%';

-- 2. Standalone widgets with NULL user_id (expected: 0)
SELECT count(*) AS null_userid_standalone
FROM widgets WHERE channel_id IS NULL AND user_id IS NULL;

-- 3. Standalone widgets with NO stored name — the only rows where the resolver's
--    computed fallback would actually be exercised (each needs a Qdrant existence check)
SELECT id, user_id, slug, created_at
FROM widgets WHERE channel_id IS NULL AND qdrant_collection_name IS NULL;
```

Then list actual collections (`GET /collections` on Qdrant) and check every collection matching
`cc-*` maps back to a name some current widget/channel resolution would produce. Anything
unmatched is pre-existing orphanage to document, not a KC-1 regression.

Pass condition for landing Option B: query 1 returns only shielded rows (stored name present —
which it is, by definition of the query), query 2 returns 0, and every query-3 row either has no
Qdrant collection at all or has one under `cc-{user_id}-…`.

## 8. Spec (§6) amendments required — under every option

| # | Amendment | Why |
|---|-----------|-----|
| 1 | `resolveForWidget` doc: stored `widget.qdrantCollectionName` takes precedence over the computed name at consuming sites; disagreement logs `context-drift`. Under Option A additionally: the API grows an explicit `userId` override for the ingest call site. | Findings 3 + §6 as written silently drops the shield that keeps adopted demo widgets working |
| 2 | Call-site table: `chatService.ts` row is wrong — that file ships in the browser bundle (webpack entry → `WidgetChatInterface.tsx:7`), holds zero `cc-` literals, and cannot import a Sequelize-backed resolver. The F-01 fix relocates to its server-side caller (`persistentChatService`). `npm run build` is the gate. | Already investigated and resolved by the loop; the spec table just needs to say so |
| 3 | Call-site table: `contentSourceService.delete` widget include must add `channelId` and `slug` (currently projects only `id, qdrantCollectionName, userId`) + unit test per SC-4. | HALT finding B-1 — without it the KC-1 conversion re-introduces F-02 through the fix itself |
| 4 | Record the audit (§7) as a KC-1 entry gate and its results in the phase directory. | Makes the D-07 proof durable instead of tribal |

## 9. Also blocking, but routine (loop fixes these during replan — no decision needed)

These ride along from the HALT for completeness: **S-1** the plan misses the live suite
`tests/unit/services/transcriptMemoryService.enrichment.test.ts` (not under `transcription/`) in
its verify commands; **S-2** two `<verify>` greps pass when either file is clean — replace with
`! grep -q 'cc-${' <files>`; **S-3** `widgetService.deleteWidgetVectors:903` early-returns on a
null stored name, leaving resolver routing dead for null-column widgets (KC-2 territory, but the
plan should say so); **S-4** the KC-05 guardrail goes transiently red inside plan 22-02 —
expected, not a failure.
