# Knowledge Context Refactor — Roadmap & Implementation Spec

**Status:** Approved for implementation · **Date:** 2026-07-11 · **Milestone:** proposed `v1.5 Knowledge Context Abstraction` (rag-widget `.planning/`)
**Companion doc:** [WIDGETS_VS_CHANNELS.md](WIDGETS_VS_CHANNELS.md) — read it first for the conceptual model.
**Audience:** implementing engineers / GSD phase agents. This document is the single source of truth for the milestone. Each phase below is written to be implemented **without further design work** — if a phase agent finds a conflict between this spec and the code, stop and surface it rather than improvising.

---

## 1. Problem statement

The platform has one underlying concept — a **Knowledge Context**, the `(userId, contextId)` pair that names a Qdrant collection `cc-{userId}-{contextId}-{type}` and keys the chat-copilot persona (`UserKernelConfig`) and kernel cache — but no single owner of it. A full code audit (2026-07-11, three parallel sweeps over rag-widget + chat-copilot) found:

- **18 construction sites** of the `cc-…` template in rag-widget (the design doc estimated 3).
- **Four-plus independent implementations** of the channel-vs-widget resolution rules (widgetService, kernelService, intentClassifier, and three inline copies in transcriptMemoryService).
- **Six confirmed or latent defects** caused by exactly this duplication (§4).
- No persisted context identity on `channels` (identity is re-derived from a `Folder` lookup on every hot path).
- No unified UI or API view of channels + widgets (and dashboard counts that silently miss standalone widgets).

The fix is staged over four phases: **centralize the resolver → persist the identity → model it as a first-class entity → surface it in the UI.**

---

## 2. Locked design decisions

These are decided. Phase agents implement them as written; do not re-litigate.

| ID | Decision |
|----|----------|
| D-01 | **The cross-service contract is the `(userId, contextId)` string pair, not the collection name.** chat-copilot independently rebuilds `cc-{userId}-{contextId}-{type}` via `QdrantCollectionName.ToString()` (`chat-copilot/webapi/Models/Storage/QdrantCollectionName.cs:119`) and is the sole *creator* of Qdrant collections (1536-dim, Cosine, via `QdrantCollectionManager.EnsureCollectionExistsAsync`). rag-widget's resolver must produce byte-identical names. **No chat-copilot code changes in this milestone** (phases 1–4 are rag-widget only). |
| D-02 | **Dash separator is canonical**: `cc-{userId}-{contextId}-{type}`. Underscore variants appearing in docs/log strings are wrong and must not be introduced. `NormalizeId` in chat-copilot replaces non-alphanumerics with `-`. |
| D-03 | **One resolver module** — `src/services/context/knowledgeContextResolver.ts` — becomes the only file in `rag-widget/src` allowed to contain the literal `cc-${`. A CI guardrail test enforces this permanently. |
| D-04 | **Resolution rules are preserved exactly** (M1 is behavior-preserving except the named bug fixes): channel → `folder.slug` if the channel has a folder with a slug, else `channel.id`; widget with `channelId` → delegate to that channel's rule (with the **channel's** userId); standalone widget → `widget.slug` else `widget.id`; demo widget → `widget.id` under `DEMO_ACCOUNT_ID`; document-ingest with no valid folder → literal `'default'`. |
| D-05 | **Identity is materialized, not derived** (M2): `channels.context_id` is written once at creation/folder-bind and is authoritative thereafter. Stored value wins over recomputation; disagreement logs a `context-drift` warning. Same rule applied to the existing `widgets.qdrant_collection_name`. |
| D-06 | **`knowledge_contexts` is a new table (M3), not a Folder extension.** Folder is a content-organization concept (hierarchy, `contentType`); KnowledgeContext is a namespace-identity concept. Conflating them is how the leak happened. `widget.channel_id` is retained for UI semantics ("this widget skins that channel") but stops being resolution-load-bearing. |
| D-07 | **Existing Qdrant collections are never renamed and content is never re-ingested.** All backfills record current truth; they never change where data lives. |
| D-08 | **Slug-generation unification is deferred** (two generators exist: `utils/slugify.ts` and `widgetService.generateSlug:769`; plus a 100-vs-255 length inconsistency). Documented in §9 backlog; out of scope for all four phases. |

---

## 3. Verified code inventory (audit of 2026-07-11)

All paths relative to `rag-widget/` unless prefixed `chat-copilot/`. Line numbers verified against `main` on 2026-07-11 — re-verify with grep before editing; they will drift.

### 3.1 Collection-name construction sites (the `cc-` template)

| # | Site | Variant |
|---|------|---------|
| 1 | `src/services/widget/widgetService.ts:105` (`getCollectionName`) | channel, `-default` baked in — **dead code, no callers** |
| 2 | `src/services/widget/widgetService.ts:788` (`getWidgetCollectionName`) | widget — **dead code, no callers** (the live twin is in kernelService) |
| 3 | `src/services/widget/widgetService.ts:804` (`createWidgetCentric`) | widget creation, persists to `qdrantCollectionName` |
| 4 | `src/services/kernel/kernelService.ts:383,389` (`getCollectionNamePrefix`) | channel, **prefix only** — callers append `-default` |
| 5 | `src/services/kernel/kernelService.ts:501` (`getWidgetCollectionNamePrefix`) | widget, prefix only |
| 6 | `src/services/kernel/kernelService.ts:510` (`getWidgetCollectionName`) | widget, prefix + `-default`; live callers `:585`, `:900`, `usp/agents/companyDataAgent.ts:49` |
| 7 | `src/services/guardrails/intentClassifier.ts:300` (`getCollectionName`) | widget, fallback when `widget.qdrantCollectionName` is null (`:129`) |
| 8 | `src/services/demo/demoWidgetService.ts:55` | demo — `widget.id`, never slug |
| 9 | `src/services/youtube/channelService.ts:770,774,778` (`cleanupQdrantCollection`) | prefix; `:778` is the **legacy no-folder branch — reachable** via `deleteChannel:520 → :556` |
| 10 | `src/services/youtube/channelService.ts:782-783` | appends `-default` **and `-memory`** for deletion |
| 11 | `src/api/controllers/folderController.ts:305-306` (`cleanupQdrantCollectionForFolder`) | `-default` and `-memory`, called from `deleteFolder:396` |
| 12 | `src/services/kernel/kernelService.ts:403`, `src/api/controllers/videoController.ts:516` | append `-default` to prefix (#4) |
| 13 | `src/services/transcription/transcriptMemoryService.ts:417` | log-line only (mirrors formula) |

### 3.2 ContextId resolution implementations (the duplicated rules)

| Implementation | Where | Rule copy |
|---|---|---|
| `widgetService.getContextId` (private, `:111`) + public wrapper `resolveChannelContextId` (`:130`, called by `channelController.ts:436`) | widgetService | channel |
| `widgetService.getWidgetContextId` (`:794`, caller `:962`) | widgetService | widget |
| `kernelService` inline `:147-156` (createKernel), `:245-254` (getKernelInfo), `:316-324` (releaseKernel), `getCollectionNamePrefix:377`, `getWidgetContextId:484` | kernelService | channel ×4, widget ×1 |
| `intentClassifier.getCollectionName:294` | guardrails | widget |
| `transcriptMemoryService` inline `:380-417` (widget content — the only copy handling **both** branches incl. channel-bound redirect), `:614-637` (video), `:850-876` (document — literal `'default'` fallback) | transcription | mixed ×3 |
| `channelService.cleanupQdrantCollection:754-811` | youtube | channel + legacy |
| `widgetChatController.ts:65,235` — inline `widget.slug` else `widgetId` | chat controllers | widget |
| `chatService.ts` — `effectiveContextId` (folder-slug resolved upstream in-file, used `:55`, `:287`) | chat | channel |

### 3.3 ContextId senders to chat-copilot (payload/query sites)

| Cluster | Sites |
|---|---|
| Import requests (`channelId` field carries the contextId) | `transcriptMemoryService.ts:425,637,876`; `demoWidgetService.ts:95` |
| Kernel create payload `contextId` | `kernelService.ts:160,538` |
| Chat-session create / message payloads | `widgetService.ts:177,982`; `chatService.ts:55,287`; `widgetChatController.ts:65,235`; `chatSessionController.ts:46,279`; `chatPersistenceService.ts:36,226`; `clientChatService.ts:329` |
| Persona/model config (keys `UserKernelConfig`) | `systemDescriptionService.ts:38,94,147`; `modelsService.ts:145,178`; `channelController.ts:436` |
| Read-side consumers | `kbStatsService.ts:37,120,150,205`; stored `ChatSession.contextId` read back at `widgetService.ts:653,733`, `widgetChatController.ts:629-637`, `clientChatService.ts:329`, `chatPersistenceService.ts:226` |

### 3.4 chat-copilot consumption (context only — unchanged this milestone)

`ChatController.cs:135` (`ask.ContextId ?? chat.ContextId ?? "default"`) → `KernelManager.cs:54` cache key `"{userId}:{contextId}"` → `KernelMemoryRetriever.cs:88-91,212,252` and `ChatPlugin.cs:367,372` build collection names; ingest uses `TranscriptImportController.cs:108,250` with `request.ChannelId` in the contextId slot (rag-widget already sends the *resolved* contextId in that field). Persona: `UserKernelConfig.cs` keyed `(UserId, ContextId)` via `UserKernelConfigRepository.cs:22,109`. Collections created only by `QdrantCollectionManager.cs:83,290-306` (size 1536, Cosine).

### 3.5 Storage today

- `channels`: has `qdrant_collection_status/_error/_created_at/_last_updated` but **no name/context column** (`database/init.sql:69-91`).
- `widgets`: `qdrant_collection_name VARCHAR(255)` (`init.sql:700`), `slug VARCHAR(100)` with `UNIQUE(user_id, slug)` (`init.sql:708-715`); `channel_id` nullable ("legacy", `src/db/models/widget.ts:121,177`); `user_id` nullable.
- `folders`: owns `slug` (`init.sql:59`), per-user unique, generated by `utils/slugify.generateUniqueSlug` (callers: `channelController.ts:258`, `folderController.ts:90,567`).
- `chat_sessions`: `context_id VARCHAR(255)` (`init.sql:288`), no collection name.
- Migrations: `database/migrations/NNN_description.sql` (+ optional `.down.sql`), runner `database/migrate.ts`, `schema_migrations` table; latest is `012_programmatic_api_keys.sql`. **Every migration must also be mirrored into `init.sql`** (idempotent `ALTER TABLE … IF NOT EXISTS` pattern, see `init.sql:689-715`).

### 3.6 `widgets.qdrant_collection_name` — current read/write map

Writes: `widgetService.ts:804,817` (creation); `kernelService.ts:585,591` (kernel create — **widget-slug formula regardless of channelId**, see F-05); `demoWidgetService.ts:55-56,120`; `transcriptMemoryService.ts:1071`.
Authoritative reads (silent no-op when null): `evalRunController.ts:243`; `contentSourceService.ts:302-307` (vector deletion); `widgetService.ts:869,903,908`; `demoWidgetService.ts:244-260`.
Fallback-recompute reads: `intentClassifier.ts:129`; `companyDataAgent.ts:44-49`.

---

## 4. Defects found during the audit

These are tracked as first-class requirements (§6), not drive-by fixes.

| ID | Defect | Evidence | Fixed in |
|----|--------|----------|----------|
| F-01 | Dashboard chat sessions store **raw `channelId` as `contextId`** with no folder-slug resolution. The stored value is read back to route later messages (`widgetChatController.ts:637`, `clientChatService.ts:329`, `chatPersistenceService.ts:226`), so sessions created this way against a foldered channel query an empty `cc-{userId}-{channelId}-default` collection. | `chatSessionController.ts:46,279`; `chatPersistenceService.ts:36` | Phase 1 |
| F-02 | `contentSourceService.delete` deletes vectors from `widget.qdrantCollectionName`, but for **channel-bound** widgets ingestion writes vectors into the *channel's* folder-slug collection (`transcriptMemoryService.ts:387-410`). Delete either targets the wrong collection or (when the column is null) silently skips. Same silent-skip in `evalRunController.ts:243` and `widgetService.ts:869-908`. | verified by inspection 2026-07-11 | Phase 1 (resolver routing) + Phase 2 (null-hardening) |
| F-05 | `kernelService.createKernelForWidget:585` persists a widget-slug-based collection name onto **any** widget, including channel-bound ones — seeding the F-02 mismatch. | `kernelService.ts:585,591` | Phase 1 |
| F-04 | `dashboardController.getDashboardStats` counts widgets only via `channelId IN (user's channels)` — **standalone widgets are excluded** from `widgetCount` and `getUserWidgets`. | `dashboardController.ts:43-46,110-149` | Phase 4 |
| F-03 | Legacy no-folder channels resolve to `channel.id` context; deletion handles it (`channelService.ts:778`) but nothing else asserts it. Must remain supported by the resolver (D-04). | `channelService.ts:754-811` | Phase 1 (encoded as explicit rule + test) |
| F-06 | Two slug generators; `widgetService.generateSlug` does no uniqueness pre-check (relies on DB constraint); `slugify.ts` truncates at 100 but validates ≤255. | `widgetService.ts:769`, `utils/slugify.ts:33,82` | Deferred (§9) |

---

## 5. Milestone overview

```mermaid
flowchart LR
  P1["Phase KC-1<br/>Centralized resolver<br/>(pure refactor + F-01/F-02/F-05)"] --> P2["Phase KC-2<br/>Materialized identity<br/>(channels.context_id + backfill)"]
  P2 --> P3["Phase KC-3<br/>knowledge_contexts table<br/>(first-class entity + ADR)"]
  P3 --> P4["Phase KC-4<br/>Unified ownership surface<br/>(overview API + UI)"]
  P4 -.->|"optional, independent"| P1
```

| Phase | Name | Risk | Schema change | Deploy artifact |
|-------|------|------|---------------|-----------------|
| KC-1 | Centralized Knowledge-Context Resolver | Low (behavior-preserving + 3 bug fixes) | none | api-service image |
| KC-2 | Materialized Context Identity | Medium (migration + backfill) | `013` | api-service image + migration |
| KC-3 | First-Class KnowledgeContext Entity | Medium-high (new table, FK backfill, ADR) | `014` | api-service image + migration |
| KC-4 | Unified Ownership Surface | Low (additive API + UI) | none | api-service image + ingress |

KC-4 depends only on KC-1 (it needs the resolver for correct linkage display); it may be pulled earlier if desired. KC-3 strictly requires KC-2.

---

## 6. Phase specifications

### Phase KC-1 — Centralized Knowledge-Context Resolver

**Goal:** exactly one implementation of context resolution and collection naming exists in rag-widget; every 3.1/3.2/3.3 site routes through it; the three session-contextId bugs are fixed; a CI guardrail prevents regression.

**Requirements**

- **KC-01**: A module `src/services/context/knowledgeContextResolver.ts` exposes the API below and is the only file under `src/` containing the literal `cc-${`.
- **KC-02**: All resolution implementations in §3.2 and all construction sites in §3.1 delegate to KC-01. Dead functions `widgetService.getCollectionName:94` and `widgetService.getWidgetCollectionName:782` are deleted (re-verify zero callers first).
- **KC-03** (fixes F-01): `chatSessionController.ts` and `chatPersistenceService.ts:36` store the **resolved** contextId (folder slug for foldered channels), not raw `channelId`.
- **KC-04** (fixes F-02/F-05): every vector-delete and kernel-create path for a widget resolves the collection through the resolver, so channel-bound widgets always target the channel's collection. `kernelService.createKernelForWidget` persists the resolver's answer.
- **KC-05**: A guardrail test fails CI if `cc-${` appears in `src/` outside the resolver module (tests excluded).
- **KC-06**: Unit tests cover every resolution rule in D-04, including: foldered channel, folderless channel (legacy), folder row missing/slug-null, channel-bound widget, standalone widget with slug, standalone widget without slug, demo widget, document-'default'. Tests assert byte-equality with the strings chat-copilot's `QdrantCollectionName` would produce for the same inputs.

**Resolver API (implement as specified)**

```ts
// src/services/context/knowledgeContextResolver.ts
export type CollectionType = 'default' | 'memory';

export interface KnowledgeContextRef {
  userId: string;
  contextId: string;
  // provenance, for logging/drift detection — never used for logic
  source: 'folder-slug' | 'channel-id' | 'widget-slug' | 'widget-id' | 'channel-of-widget' | 'document-default';
}

// channel → folder.slug (if folderId set AND folder exists AND folder.slug truthy) else channel.id
export async function resolveForChannel(channel: Channel): Promise<KnowledgeContextRef>;

// widget.channelId set → load channel, return resolveForChannel(channel) with source 'channel-of-widget'
//   (throws if the channel row is missing — matches transcriptMemoryService.ts:390 today)
// else → { userId: widget.userId, contextId: widget.slug || widget.id }
//   NOTE (AMENDMENT 1, 2026-07-11): widget.userId is authoritative — there is NO message-userId
//   override. THROWS if widget.userId is null (matches the read paths today: intentClassifier.ts:296,
//   kernelService.ts:497). This resolves the KC-1 HALT; see KC1_USERID_DECISION.md.
export async function resolveForWidget(widget: Widget): Promise<KnowledgeContextRef>;

// AMENDMENT 1 (2026-07-11) — STORED-COLUMN PRECEDENCE IS PART OF THE RESOLVER CONTRACT.
// For widgets, a persisted `widget.qdrantCollectionName` ALWAYS wins over the computed name at every
// consuming site. Use this, not `collectionName(await resolveForWidget(w), 'default')`, wherever a
// widget's collection is being READ or DELETED.
//
// WHY THIS IS LOAD-BEARING (do not "simplify" it away): `adoptDemoContent` re-keys `widget.userId`
// (and `content_sources.user_id`) to the adopting user but deliberately does NOT touch the stored
// collection name — see demoWidgetService.ts, "so adoption needs no rename". So for every ADOPTED DEMO
// WIDGET, `widget.userId` permanently disagrees with the userId embedded in its collection name
// (`DEMO_ACCOUNT_ID`). Those widgets keep working today ONLY because reads consult the stored column
// first. A call site that recomputes instead would query an EMPTY collection and silently lose the
// user's demo content — a D-07 violation.
//
// On disagreement, log a structured drift warning: logger.warn('context-drift', { widgetId, stored, computed }).
// (This is the KC-09 stored-first rule the spec already prescribes for channels in KC-2, applied one
// phase early to widgets, where an adopted-demo divergence class already exists.)
export async function collectionNameForWidget(widget: Widget, type: CollectionType): Promise<string>;

// for folder-scoped operations (folderController deletion path)
export function refForFolder(userId: string, folderSlug: string): KnowledgeContextRef;

// document-ingest fallback (transcriptMemoryService document path): literal 'default'
export function refForDocumentDefault(userId: string): KnowledgeContextRef;

// THE only cc- template in src/
export function collectionName(ref: KnowledgeContextRef, type: CollectionType): string; // `cc-${ref.userId}-${ref.contextId}-${type}`
export function collectionNamePrefix(ref: KnowledgeContextRef): string;                 // `cc-${ref.userId}-${ref.contextId}`
```

> **AMENDMENT 4 (2026-07-11) — the §7 audit in `KC1_USERID_DECISION.md` is a KC-1 ENTRY GATE.**
> Phase 22 must not execute until the audit has been run against prod (read-only) and passes:
> (1) divergent standalone widgets are adopted demos only (all shielded by a stored name),
> (2) zero null-`userId` standalone widgets, (3) every stored-name-null standalone widget either has no
> Qdrant collection or one under `cc-{user_id}-…`. Record the results in the phase directory. If the
> audit fails, fall back to Option A (message-`user_id` override at the ingest call site) with the
> evidence in hand. Audit runner: `.planning/phases/22-centralized-knowledge-context-resolver/22-AUDIT.sh`.

Notes: keep it dependency-light (models + logger only). Demo widgets need no special entry point — `createDemoWidget` builds its widget with no slug, so `resolveForWidget` already yields `widget.id`; add a unit test pinning that. Do not change `DEMO_ACCOUNT_ID` handling. **But note (Amendment 1): an *adopted* demo widget is exactly the case where `resolveForWidget` no longer reproduces the stored name — that is by design, and stored-column precedence is what protects it.**

**Call-site conversion table** (each site: replace inline logic with resolver calls; keep public function names/signatures where marked KEEP so callers outside the file are untouched)

| File | Change |
|------|--------|
| `widgetService.ts` | `getContextId:111` → body becomes `(await resolveForChannel(channel)).contextId`; `resolveChannelContextId:130` KEEP (wrapper); delete `:94` and `:782`; `getWidgetContextId:794` → resolver; `createWidgetCentric:803-804` → `collectionName(...)` (slug generation unchanged, D-08); `createChatCopilotSession:157` → resolver |
| `kernelService.ts` | inline blocks `:147-156`, `:245-254`, `:316-324` → `resolveForChannel`; `getCollectionNamePrefix:377` KEEP signature, body → `collectionNamePrefix(await resolveForChannel(channel))`; `getWidgetContextId:484` KEEP, → resolver; `getWidgetCollectionNamePrefix:494` / `getWidgetCollectionName:509` KEEP, → resolver — **now channel-aware via `resolveForWidget` (this is the F-05 fix; they become async, update callers `:585`, `:900`, `companyDataAgent.ts:49`)** |
| `intentClassifier.ts` | `getCollectionName:294` → `collectionName(await resolveForWidget(widget), 'default')`; caller `:129` keeps stored-column-first behavior |
| `transcriptMemoryService.ts` | replace inline blocks `:380-417` → `resolveForWidget`; `:614-637` → `resolveForChannel` (load channel as today); `:850-876` → `refForFolder` / `refForDocumentDefault`; keep the `ChatCopilotImportRequest.channelId = ref.contextId` wire mapping and `userId = ref.userId`. **AMENDMENT 1:** the standalone branch's `effectiveUserId` changes from the Pub/Sub message's `user_id` to `widget.userId` — that is the intended, ruled-on behavior (gated on the §7 audit), **not** an accidental substitution. `validateWidgetAccess` already forces the two to be equal for every API-reachable ingest. |
| `channelService.ts` | `cleanupQdrantCollection:754-811` → `const ref = await resolveForChannel(channel)`, delete `collectionName(ref,'default')` and `collectionName(ref,'memory')` — note the resolver's channel rule already covers all three branches incl. legacy `:778` |
| `folderController.ts` | `cleanupQdrantCollectionForFolder:300` → `refForFolder(userId, folderSlug)` + both types |
| `demoWidgetService.ts` | `:55` → `collectionName(await resolveForWidget(widget), 'default')` (demo widget has no slug → `widget.id`, identical string); `:95` → `ref.contextId` |
| `videoController.ts:515-516` | → `collectionName(await resolveForChannel(channel), 'default')` |
| `chatSessionController.ts:46,279` | **F-01 fix**: `contextId: (await resolveForChannel(channel)).contextId` (channel row already loaded at `:31`) |
| `chatPersistenceService.ts:36` | same F-01 fix (resolve, don't pass raw channelId) |
| `widgetChatController.ts:65,235` | inline `widget.slug` else `widgetId` → `resolveForWidget` |
| ~~`chatService.ts`~~ **(AMENDMENT 2 — DO NOT CONVERT)** | **This row was wrong.** `src/services/chat/chatService.ts` **ships in the browser bundle** (webpack entry `src/views/index.tsx` → `src/views/widgets/components/WidgetChatInterface.tsx:7` imports it), so importing a Sequelize-backed resolver would drag `pg` into `public/js/bundle.js` and break the frontend build. It holds **zero** `cc-${` literals, so D-03 is unaffected. Its `effectiveContextId = contextSlug \|\| channelId` is a transport-level default, not a resolution rule. **The F-01 fix relocates to its server-side caller `persistentChatService`** (which today passes no `contextSlug` and so falls back to the raw channelId — the same bug). **`npm run build` is the verification gate.** |
| `contentSourceService.delete` **(AMENDMENT 3 — NEW ROW)** | Route the vector-delete through the resolver so a **channel-bound** widget targets the **channel's** collection (this is the sole implementation of SC-4 / F-02). **CRITICAL:** its widget `include` currently projects only `['id','qdrantCollectionName','userId']` — it **must** add **`channelId`** and **`slug`**, or the resolver sees a null `channelId`, misreads a channel-bound widget as standalone, and **re-introduces F-02 through the fix itself**. Apply stored-column precedence (Amendment 1). **Requires a unit test** (`tests/unit/services/content/contentSourceService.test.ts`) — SC-4 already demands one. |

**Guardrail (KC-05)** — add `tests/unit/services/context/nameGuardrail.test.ts`: recursively read `src/**/*.ts`, assert no file except `knowledgeContextResolver.ts` matches `/cc-\$\{/`. Runs with the normal jest suite; no new CI plumbing needed.

**Success criteria**

1. `grep -rn 'cc-\${' src/ | grep -v knowledgeContextResolver` returns nothing.
2. New resolver unit tests (KC-06) pass; all currently-passing suites still pass (see §8 baseline).
3. A dashboard chat session created via `POST /api/chat-sessions` for a foldered channel stores the folder slug in `chat_sessions.context_id` (manual or integration check).
4. Deleting a content source belonging to a **channel-bound** widget issues the Qdrant points-delete against the channel's folder-slug collection (assert via unit test on `contentSourceService.delete` / resolver wiring, and `LOG_QDRANT`-style log inspection on the test deploy).

**Out of scope for KC-1:** any schema change; slug generation; existing rows in `chat_sessions` with wrong contextId (see KC-2 backfill note); chat-copilot.

**Suggested plan split (GSD):** 01 resolver module + unit tests + guardrail · 02 widgetService/kernelService/intentClassifier/companyDataAgent conversion · 03 transcriptMemoryService/channelService/folderController/demoWidgetService/videoController conversion · 04 session-contextId fixes (chatSessionController, chatPersistenceService, widgetChatController, chatService) + integration test.

---

### Phase KC-2 — Materialized Context Identity

**Goal:** context identity is stored once and read from storage, not re-derived per request; null-column destructive paths stop silently no-oping.

**Requirements**

- **KC-07**: Migration `013_channel_context_identity.sql` (+ `.down.sql`, + `init.sql` sync) adds `context_id VARCHAR(255)` and `qdrant_collection_name VARCHAR(255)` to `channels`, and backfills both for every existing row using exactly the D-04 rule (SQL below).
- **KC-08**: Channel creation (`channelController.createChannel:234-317` → `channelService.createChannelWithMetadata`) writes both columns at insert time via the resolver. Folder auto-creation already precedes the channel insert, so the slug exists.
- **KC-09**: `resolveForChannel` returns the stored `channel.contextId` when present; when absent it computes, **persists the result back**, and proceeds. If stored and computed disagree it returns the **stored** value and logs a structured `context-drift` warning (`{channelId, stored, computed}`).
- **KC-10** (completes F-02): destructive/eval paths that today silently skip on null `widget.qdrantCollectionName` (`contentSourceService.ts:302`, `evalRunController.ts:243`, `widgetService.ts:869-908`, `demoWidgetService.ts:244-260`) fall back to the resolver instead of skipping, and log when they do.
- **KC-11**: `widgets.qdrant_collection_name` is written **only** with the resolver's output (creation `widgetService.ts:817`, kernel-create `kernelService.ts:585-591`, import `transcriptMemoryService.ts:1071`, demo `demoWidgetService.ts:55`), and a one-time section of migration `013` repairs rows where a **channel-bound** widget's stored name disagrees with its channel's resolved collection (F-02 legacy damage).
- **KC-12**: Optional-but-included data repair: backfill `chat_sessions.context_id` for rows where `channel_id` references a foldered channel and `context_id = channel_id::text` (the F-01 legacy rows), setting it to the folder slug. Down-file restores nothing (identity repair, not reversible semantics).

**Migration sketch (013)** — follow the idempotent house style (`ADD COLUMN IF NOT EXISTS`, `DO $$` guards):

```sql
ALTER TABLE channels ADD COLUMN IF NOT EXISTS context_id VARCHAR(255);
ALTER TABLE channels ADD COLUMN IF NOT EXISTS qdrant_collection_name VARCHAR(255);

UPDATE channels c SET
  context_id = COALESCE(f.slug, c.id::text),
  qdrant_collection_name = 'cc-' || c.user_id || '-' || COALESCE(f.slug, c.id::text) || '-default'
FROM channels c2 LEFT JOIN folders f ON f.id = c2.folder_id
WHERE c.id = c2.id AND c.context_id IS NULL;

-- repair channel-bound widgets whose stored name diverged (KC-11)
UPDATE widgets w SET qdrant_collection_name = c.qdrant_collection_name
FROM channels c WHERE w.channel_id = c.id
  AND c.qdrant_collection_name IS NOT NULL
  AND w.qdrant_collection_name IS DISTINCT FROM c.qdrant_collection_name;

-- repair F-01 chat sessions (KC-12)
UPDATE chat_sessions s SET context_id = c.context_id
FROM channels c WHERE s.channel_id = c.id
  AND s.context_id = c.id::text AND c.context_id IS DISTINCT FROM c.id::text;
```

(Implementer: verify the `folders` join column — model says `folderId`/`folder_id`; also mirror all of this into `init.sql` per house rules, and check `COALESCE(f.slug, …)` handles empty-string slugs the way the TS rule does — TS treats `''` as falsy, SQL COALESCE does not; use `NULLIF(f.slug,'')`.)

**Model changes:** add `contextId` / `qdrantCollectionName` attributes to `src/db/models/Channel.ts` (nullable strings, `field:` snake_case).

**Success criteria**

1. Fresh DB from `init.sql` and migrated DB agree on schema (validate with the throwaway-Postgres recipe, §8).
2. After migration, `SELECT count(*) FROM channels WHERE context_id IS NULL` = 0.
3. A request-path profile of channel chat shows no `Folder.findByPk` from the resolver for backfilled channels (stored-value hit path).
4. Deleting a content source on a widget whose `qdrant_collection_name` is null still issues a points-delete (resolver fallback, KC-10) — unit test.
5. `context-drift` warning fires (test by hand-corrupting a row in a test DB) and returns the stored value.

**Out of scope:** knowledge_contexts table; UI; chat-copilot.

**Suggested plan split:** 01 migration 013 + init.sql + model attrs + docker validation · 02 resolver stored-first logic + write-path wiring (KC-08/09/11) · 03 destructive-path hardening (KC-10) + tests.

---

### Phase KC-3 — First-Class KnowledgeContext Entity

**Goal:** the schema says what the system means: one `knowledge_contexts` row per namespace, with channels and widgets pointing at it. `widget.channel_id` stops being resolution-load-bearing.

**Requirements**

- **KC-13**: An ADR records decision D-06 with the alternatives (extend Folder; keep derived) and consequences. Written first, in the same PR as the migration. **VERIFIED (shipped):** there was no existing ADR sequence in the repo — this is **`docs/adr/ADR-0001-knowledge-context-entity.md`**, and it establishes `docs/adr/`. (The guess "likely ADR-0024" was wrong.)
- **KC-14**: Migration `014_knowledge_contexts.sql` (+ `.down.sql`, + `init.sql` sync) creates the table and FK columns:

```sql
CREATE TABLE IF NOT EXISTS knowledge_contexts (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  context_id VARCHAR(255) NOT NULL,           -- the wire identifier (folder slug / widget slug / uuid / 'default')
  display_name VARCHAR(255),
  origin VARCHAR(20) NOT NULL DEFAULT 'channel'
    CHECK (origin IN ('channel','widget','demo','document')),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, context_id)
);
ALTER TABLE channels ADD COLUMN IF NOT EXISTS knowledge_context_id UUID REFERENCES knowledge_contexts(id) ON DELETE SET NULL;
ALTER TABLE widgets  ADD COLUMN IF NOT EXISTS knowledge_context_id UUID REFERENCES knowledge_contexts(id) ON DELETE SET NULL;
```

- **KC-15**: Backfill (same migration): one `knowledge_contexts` row per distinct `(user_id, context_id)` across channels (from KC-2's stored column) and standalone widgets (slug/id rule); `channels.knowledge_context_id` and `widgets.knowledge_context_id` set accordingly; **channel-bound widgets point at their channel's context row**, not one of their own.
- **KC-16**: Sequelize model `src/db/models/KnowledgeContext.ts` + associations (`User hasMany KnowledgeContext`; `Channel belongsTo KnowledgeContext as 'knowledgeContext'`; `Widget belongsTo KnowledgeContext as 'knowledgeContext'`). Also add the missing `User hasMany Widget` association while in there (today widget ownership is query-by-column only).
- **KC-17**: Resolver reads the FK chain first: entity → `knowledge_contexts.context_id`; falls back to KC-2 stored column, then computation (each fallback persists forward and logs). Creation paths (channel create, widget-centric create, demo create) create-or-attach the context row inside the same transaction as the entity insert.
- **KC-18**: `widget.channel_id` is no longer consulted for resolution anywhere (grep-able: `resolveForWidget` reads `widget.knowledgeContextId ?? …`; the channel delegation happens at *creation/backfill* time, when the widget's FK is pointed at the channel's row). Update the model comment at `widget.ts:121` from "legacy" to describe its real, remaining role (UI linkage + persona borrowing in `v1QueryService.ts:80`). **AS SHIPPED:** `channel_id` is demoted from **context resolution** only — it is deliberately **RETAINED as the collection-name-authority key** in `collectionNameForWidget` (channel-bound → the channel's computed name wins; standalone → the STORED name wins). That partition **cannot** be re-keyed on `knowledge_contexts.origin`: one row can be shared by entities of different kinds (a widget slug colliding with a channel's `context_id` attaches to that channel's `origin='channel'` row), and a standalone widget's stored name is the only record of where its vectors live. The resolver's legacy heal path also still reads `channel_id` **by design** (backfill-at-read-time, for a widget the `014` backfill could not reach). The column is not dead and is not dropped.
- **KC-19**: Invariant check script `scripts/check-knowledge-contexts.ts` (run in CI-optional/manually): every active channel and widget has a `knowledge_context_id`; every channel-bound widget shares its channel's context; every `knowledge_contexts.context_id` round-trips through `collectionName()` to a parseable name. Reports, never mutates. **AS SHIPPED — two finding classes beyond this list:** `FK_USER_MISMATCH` (violation — an entity whose context row belongs to *another user*: the stale-adoption class, where an adopted widget still points at the `DEMO_ACCOUNT_ID` row and would send the wrong `(userId, contextId)` pair across the wire) and `CHANNEL_DRIFT` (violation — a channel whose stored `context_id` disagrees with its context row, the one condition under which a channel and its widgets read different collections). Relatedly, `adoptDemoContent` now **re-points the FK** on adoption, so backfill, creation and adoption all agree that the pair is `(adopting user, widget.id)` — a widget's identity never depends on its creation era. The stored-name divergence of an adopted demo widget is reported as `ADOPTED_DEMO_DIVERGENCE` (**INFO**, not a violation — it is the shield working as designed).

**Explicitly unchanged:** chat-copilot (still receives the same contextId strings); Qdrant collection names (D-07); `/v1` contract; Folder table.

**Success criteria**

1. Migration applies on a copy of production schema + on fresh `init.sql`; invariant script reports zero violations post-backfill.
2. Resolver never touches `folders` for entities with an FK (profile as in KC-2).
3. Creating a channel, a channel-based widget, and a standalone widget each yields correct `knowledge_contexts` linkage (integration tests).
4. Full regression: channel chat, widget embed chat, `/v1/query`, transcript ingest, content-source delete all still resolve to identical collection names as before the phase (pin with a before/after fixture test using the KC-06 suite).

**Suggested plan split:** 01 ADR + migration 014 + models + docker validation · 02 resolver FK-first + creation-path transactions · 03 invariant script + regression fixtures + widget.channel_id comment/doc updates.

---

### Phase KC-4 — Unified Ownership Surface

**Goal:** one place shows "here are your knowledge sources, your chat surfaces, and how they connect" — and the empty-`/widgets` confusion is impossible to have.

**Requirements**

- **KC-20** (fixes F-04): `GET /api/overview` (new controller `src/api/controllers/overviewController.ts`, route `src/api/routes/overviewRoutes.ts`, auth-guarded like widgetRoutes) returns, for the resolved user:

```json
{
  "contexts": [{
    "knowledgeContextId": "…", "contextId": "ai-news-strategy-daily-…",
    "displayName": "AI News & Strategy Daily",
    "channel": { "id": "…", "name": "…", "videoCount": 1077, "status": "active" },
    "widgets": [{ "id": "…", "name": "…", "type": "channel-based", "status": "active" }]
  }],
  "standaloneWidgets": [{ "id": "…", "name": "…", "slug": "…", "contentSourceCount": 3 }],
  "counts": { "channels": 2, "widgets": 0, "standaloneWidgets": 0, "videos": 1201 }
}
```

  Counts must include standalone widgets (`WHERE user_id = ? OR channel_id IN (…)`). Also fix the same miscount inside `dashboardController.ts:43-46` and `:110-149`.
- **KC-21**: `/widgets` empty state (`src/views/widgets/index.tsx:813-822`) becomes channel-aware: when the user has channels but no widgets, show "You have N channels with M indexed videos — create a widget to chat with them", with a button that opens the existing create modal pre-set to `createMode='channel-based'` and the first channel selected. (Note the current admin gating at `:110,437-481`: non-admins cannot create channel-based widgets — if that gate is intentional, the empty state for non-admins keeps the standalone CTA; do not silently widen permissions.)
- **KC-22**: `/channels` list (`src/views/channels/index.tsx:263-358`) gains a "Widgets" column: count of widgets bound to each channel, linking to `/widgets?channel=<id>`; `/widgets` reads that param as a filter.
- **KC-23**: New page `/knowledge` ("Knowledge Overview"): renders the KC-20 payload as context cards — channel + its widgets + a "create widget for this channel" affordance per card, standalone widgets in their own section. Follow the repo's lazy-loaded-page auth pattern (rag-widget CLAUDE.md "Lazy-Loaded Page User Authentication Pattern") and register the route in **all three** places per the checklist: `src/views/App.tsx` ProtectedRoute, `src/app.ts:382` SPA fallback array, `kubernetes/ingress.yml` path list **before** the `/` catch-all. Add a sidebar/nav entry consistent with existing nav.
- **KC-24**: `WIDGETS_VS_CHANNELS.md` gets a short "Current state" addendum (resolver module, materialized identity, knowledge_contexts, `/knowledge` page) so the two docs stay coherent.

**Success criteria**

1. `GET /api/overview` returns correct linkage and counts for: user with channels+no widgets, user with channel-bound widgets, user with standalone widgets (integration tests).
2. Dashboard `widgetCount` includes standalone widgets.
3. With the reporter's own account shape (2 channels, 0 widgets), `/widgets` no longer looks broken and `/knowledge` shows both channels with their video counts.
4. Direct browser load of `https://…/knowledge` works on the Vultr deploy (ingress + SPA fallback verified).

**Suggested plan split:** 01 overview endpoint + dashboard count fix + tests · 02 widgets empty-state + channels widget-column + filter param · 03 `/knowledge` page + routing triple + nav + doc addendum.

---

## 7. Requirements traceability

| REQ | Phase | Fixes | Summary |
|-----|-------|-------|---------|
| KC-01 | KC-1 | — | resolver module, sole `cc-` template |
| KC-02 | KC-1 | — | all sites converted; dead code removed |
| KC-03 | KC-1 | F-01 | session contextId resolved, not raw channelId |
| KC-04 | KC-1 | F-02, F-05 | widget vector/kernel paths channel-aware |
| KC-05 | KC-1 | — | CI guardrail test |
| KC-06 | KC-1 | F-03 | exhaustive rule tests, byte-parity with chat-copilot |
| KC-07 | KC-2 | — | migration 013: channels.context_id + collection name + backfill |
| KC-08 | KC-2 | — | creation writes identity |
| KC-09 | KC-2 | — | stored-first resolution + drift warning |
| KC-10 | KC-2 | F-02 | destructive paths never silently skip |
| KC-11 | KC-2 | F-02 | widget collection-name writes via resolver + repair |
| KC-12 | KC-2 | F-01 | legacy chat_sessions contextId repair |
| KC-13 | KC-3 | — | ADR for D-06 |
| KC-14 | KC-3 | — | knowledge_contexts table + FKs |
| KC-15 | KC-3 | — | backfill, channel-bound widgets share channel's row |
| KC-16 | KC-3 | — | models + associations (incl. User→Widget) |
| KC-17 | KC-3 | — | FK-first resolution, transactional creation |
| KC-18 | KC-3 | — | channel_id demoted from resolution |
| KC-19 | KC-3 | — | invariant checker |
| KC-20 | KC-4 | F-04 | overview endpoint + count fixes |
| KC-21 | KC-4 | — | channel-aware /widgets empty state |
| KC-22 | KC-4 | — | widgets column on /channels |
| KC-23 | KC-4 | — | /knowledge page + routing triple |
| KC-24 | KC-4 | — | doc addendum |

---

## 8. Verification environment & house rules (applies to every phase)

- **Baseline failures exist — do not chase them.** As of 2026-07-03, `npm test` fails on main in `tests/unit/api/controllers/webhookController.test.ts` (TS strictness) and `tests/unit/services/transcription/transcriptMemoryService.test.ts` (3 failures); `npm run lint` has ~40 pre-existing errors. Judge new work by the suites/files it touches. **Caution:** KC-1 edits `transcriptMemoryService.ts` — record that suite's exact failures *before* starting, and hold the line at "no new failures."
- **No local Postgres.** Validate migrations + init.sql with a throwaway container: `docker run -d --rm --name migtest -e POSTGRES_PASSWORD=test -e POSTGRES_DB=ragwidget -p 55432:5432 postgres:15`, then pipe `init.sql` and each migration via `docker exec -i migtest psql -U postgres -d ragwidget -v ON_ERROR_STOP=1`. Run both orders: fresh init.sql alone, and init.sql-as-of-previous-release + new migration.
- **Branching:** always branch off `main` in each service repo (`feat/v15-kc1-resolver` etc.). One phase per branch/PR.
- **Deploy loop (final gate per phase):** Vultr VKE is the only environment (prod = non-prod). Build → push → `kubectl rollout restart deployment/api-service` → verify. For KC-1 also run the `/v1` live-test recipe (channel query + chat) and one dashboard channel-chat round-trip; for KC-2/KC-3 run the migration job (init container applies automatically) and the invariant/count checks; for KC-4 verify `/knowledge` through the real ingress.
- **Line numbers in this doc drift.** Re-grep every citation before editing; the identifying code snippets in §3 are the anchor, not the numbers.
- **Do not touch chat-copilot** in this milestone. If a change appears to require it, stop and surface the conflict.

---

## 9. Deferred / backlog (explicitly out of scope)

- Slug-generation unification (F-06): single generator, uniqueness pre-check for widget slugs, reconcile 100/255 length rules.
- Renaming/merging existing Qdrant collections; re-ingestion of any content (D-07 forbids).
- chat-copilot-side adoption of a context registry (it keeps rebuilding names from the pair; fine indefinitely).
- Multi-channel → one context, or one widget → many contexts (the KC-3 schema permits it; no product surface asked for it yet).
- Demo-widget slug adoption (`demoWidgetService` keeps `widget.id` contexts).
- Owner-scoping items and infra consolidation already deferred in v1.4.

---

## 10. Running this milestone with GSD

The GSD planning root is `rag-widget/.planning/` (v1.4 is current; Phase 21 RETR-01..03 still pending — finish or explicitly park it first). Suggested loop:

1. `/gsd-new-milestone` → name it `v1.5 Knowledge Context Abstraction`, seed REQUIREMENTS.md from §7 (KC-01…KC-24, traceability table included) and ROADMAP.md phases from §6 (KC-1→KC-4 become the next four phase numbers, e.g. 22–25, with the "Suggested plan split" lines as the initial plan list).
2. Per phase: `/gsd-discuss-phase` should find nothing open — this doc pre-answers the gray areas (decisions D-01…D-08). Then `/gsd-plan-phase` → `/gsd-execute-phase` → `/gsd-verify-work`, keeping this document as the authoritative spec (`../KNOWLEDGE_CONTEXT_ROADMAP.md` relative to the rag-widget repo).
3. Phase ordering is KC-1 → KC-2 → KC-3 → KC-4; KC-4 may run any time after KC-1 if a UI win is wanted sooner.
4. Any deviation an executor discovers (a moved line, a new call site, a failed assumption) gets logged against the phase and, if it contradicts a D-xx decision, halts for human review.
