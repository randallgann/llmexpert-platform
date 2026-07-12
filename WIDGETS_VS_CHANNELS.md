# YouTube Channels vs Widgets — Two First-Class Citizens

**The puzzle:** you have two active YouTube channels with thousands of indexed videos, yet the **Widgets** page looks empty. Nothing is broken — the page is doing exactly what it was built to do. The confusion is a symptom of a deeper truth about this system: a **YouTube Channel** and a **Widget** are two *different kinds of thing*. They overlap (both spin up a vector collection and a chat context), they are meant to be operated side-by-side, but they are managed through separate surfaces and, today, are only loosely stitched together.

This document maps what each entity is, where they converge, where they must stay distinct, and where the abstraction is still incomplete.

---

## TL;DR — why `/widgets` shows nothing

The Widgets page renders **widgets**, not channels. Channels appear there only as options in the "create a channel-based widget" dropdown. If you own channels but have created no widgets, the list is empty even though your channels are alive and fully indexed.

```mermaid
flowchart LR
  U["gannhometech"]
  subgraph OWNS["what you actually own"]
    C1["Channel: Claude<br/>124 videos"]
    C2["Channel: AI News & Strategy Daily<br/>1077 videos"]
    W["(no widgets)"]
  end
  U --> C1
  U --> C2
  U --> W

  subgraph PAGES["where each is shown"]
    PC["/channels page<br/>'YouTube Channels'<br/>lists C1, C2"]
    PW["/widgets<br/>lists widgets<br/>→ empty"]
  end
  C1 --> PC
  C2 --> PC
  W --> PW
```

`src/views/widgets/index.tsx:835` maps over `widgets`; the channels it also fetches (`:170`) feed only the create-widget dropdown (`:502`). Your channels live on `/channels` (`src/views/channels/index.tsx:223` — heading *"YouTube Channels"*).

> **This is largely resolved as of v1.5** — the knowledge-context abstraction shipped, and there is now a single page that shows the whole estate. See **[Current state](#current-state-v15--knowledge-context-abstraction)** immediately below; the analysis that follows it is the historical record of *why* the system looked this way.

---

## Current state (v1.5 — Knowledge Context Abstraction)

Everything below this section describes the system **before** the knowledge-context milestone. This section records what actually **shipped**. Where the two disagree, this section wins.

### One resolver (KC-1)

`rag-widget/src/services/context/knowledgeContextResolver.ts` is now the **only** file in `src/` allowed to contain the `cc-${` collection-name template — a guardrail test enforces that, so a new copy of the rules cannot quietly appear. Every construction site and every duplicated copy of the resolution logic delegates to it.

That collapse fixed three real bugs:

- **F-01** — chat sessions stored a raw `channelId` where a `contextId` belonged.
- **F-02** and **F-05** — vector-delete and kernel-create, for a channel-bound widget, targeted the **wrong collection**.

### Identity is materialized, not recomputed (KC-2)

Migration `013` added `channels.context_id` and `channels.qdrant_collection_name`, backfilled by the D-04 rule. The **stored** value is authoritative. If a recomputation ever disagrees with what is stored, the system logs a `context-drift` warning and **the stored value wins** — it does not silently "correct" itself to a freshly-derived string. Deriving an identity on the fly is how a broken row starts looking healthy.

### It is an entity now (KC-3)

Migration `014` created `knowledge_contexts (user_id, context_id, display_name, origin)` with `UNIQUE (user_id, context_id)`, plus nullable `knowledge_context_id` FKs on `channels` and `widgets`.

A **channel-bound widget points at its channel's `knowledge_contexts` row.** That is the change that ended `widget.channel_id`'s career as the thing resolution hangs off. `channel_id` is not gone and is not vestigial — it survives as **UI linkage**, as **collection-name authority**, and for the **`/v1` persona borrow** — but it is no longer *resolution-load-bearing*.

- ADR: `rag-widget/docs/adr/ADR-0001-knowledge-context-entity.md`
- Invariant checker: `rag-widget/scripts/check-knowledge-contexts.ts`

### There is now a surface (KC-4)

- **`GET /api/overview`** returns the whole ownership tree: contexts (each = a channel + the widgets bound to it), standalone widgets, and counts.
- **`/knowledge`** — a new page — renders it. This is the answer to the question that opens this document: *"where is my stuff?"* It is one page, and it shows everything you own.
- **`/widgets`** gained a channel-aware empty state and a `?channel=` filter; **`/channels`** gained a **Widgets** column, so the two surfaces finally point at each other.
- **F-04** — the dashboard widget count, *and `GET /api/widgets` itself*, **stopped dropping standalone widgets**. This was **three** sites, not the two the roadmap named: the list endpoint behind the `/widgets` page was also affected, so a user who owned only standalone widgets saw a genuinely **empty list**, not merely a wrong count.

### What did NOT change (D-07)

This bears stating plainly, because the whole milestone was designed around not doing it:

- **No Qdrant collection was renamed.** No collection-name string changed.
- **Nothing was re-ingested.** No content was re-embedded.
- **`chat-copilot` was not touched.** It still rebuilds `cc-{userId}-{contextId}-{type}` from the `(userId, contextId)` pair it is handed (D-01).

The milestone changed how the system *names and reasons about* identity. It did not move a single vector.

### Still open

- **F-06** — slug generation is still not unified.
- Multi-channel → one shared context.
- Demo-widget slug adoption.

---

## The two entities

| | **YouTube Channel** | **Widget** |
|---|---|---|
| **What it is** | A source of content — a YouTube channel (or an "owned" content bucket) whose videos are transcribed and indexed | An embeddable/queryable chat surface with a persona, branding, and its own kernel |
| **Managed on** | `/channels` page (*YouTube Channels*) | `/widgets` page |
| **DB table** | `channels` | `widgets` |
| **Key columns** | `userId`, `folderId` (nullable), `channelType` (`public`/`owned`) | `channelId` (**nullable**), `userId`, `slug`, `qdrantCollectionName`, kernel fields |
| **Owns** | `Videos`, and (legacy) `hasMany Widget` | `ContentSource`s, `ChatSession`s, kernel |
| **Context key** | the **folder slug** (or `channel.id`) | the **widget slug** — *unless* it's bound to a channel |
| **Ingests content?** | Yes — video transcripts | Yes — via its `ContentSource`s |

Both are owned directly by a `User`. Neither is a child of the other in the normal case — `widget.channelId` is nullable and labeled a *legacy* association in the model.

```mermaid
erDiagram
  USER ||--o{ CHANNEL : owns
  USER ||--o{ WIDGET : owns
  USER ||--o{ FOLDER : owns
  FOLDER ||--o{ CHANNEL : "groups · folderId (nullable)"
  CHANNEL ||--o{ VIDEO : has
  CHANNEL ||--o{ WIDGET : "legacy link · channelId (nullable)"
  WIDGET ||--o{ CONTENTSOURCE : owns
  CHANNEL ||--o{ CHATSESSION : ""
  WIDGET ||--o{ CHATSESSION : ""
```

The **Folder** is the quiet third character: a channel points at a folder, and the folder's **`slug`** is the stable, human-readable identifier that names the channel's vector collection and chat context.

---

## One collection template, three ways to fill it

Everything — channels, widgets, `/v1` — ultimately reads and writes one Qdrant collection whose name follows a single template:

```
cc-{userId}-{contextId}-default
```

The only thing that varies is **how `contextId` is resolved**, and that is where the two entities diverge:

| Path | `userId` | `contextId` | Resolver |
|---|---|---|---|
| **Channel** (and channel-based widget, and `/v1`) | `channel.userId` | `folder.slug` if the channel has a folder, else `channel.id` | `widgetService.getContextId` / `getCollectionName` (`:94-120`) |
| **Widget-centric** (channel-less) | `widget.userId` | `widget.slug` (else `widget.id`) | `widgetService.getWidgetContextId` / `getWidgetCollectionName` (`:782-796`) |
| **Ingestion** | redirects to the channel's `userId` when the widget is channel-bound | folder slug (channel) or widget slug (standalone) | `transcriptMemoryService` inline (`:387-417`) |

Same formula, resolved by **three separate, hand-duplicated code paths**. That duplication *is* the incomplete abstraction (more below).

---

## Two widget architectures

A widget comes in two flavors, chosen at creation time (`createMode: 'channel-based' | 'widget-centric'`, `index.tsx:109`):

```mermaid
flowchart TB
  subgraph CB["Channel-based widget (widget.channelId set)"]
    direction TB
    CBW["Widget"] -->|"borrows context from"| CBC["Channel"]
    CBC -->|"folder slug"| CBX["contextId = folderSlug"]
    CBX --> CBCOLL[("cc-{channel.userId}-{folderSlug}-default")]
  end

  subgraph WC["Widget-centric widget (channelId = null)"]
    direction TB
    WCW["Widget"] -->|"own slug"| WCX["contextId = widget.slug"]
    WCX --> WCCOLL[("cc-{widget.userId}-{widgetSlug}-default")]
  end
```

- **Channel-based widget** — bound to a channel via `channelId`. It **reuses the channel's collection and context**. Ask it a question and it answers over the *channel's videos*. It is essentially a chat skin on top of a channel. (`widgetService.createSession → createChatCopilotSession(channel, widget)`.)
- **Widget-centric widget** — channel-less. It has its **own** collection keyed on its own slug, and ingests its own `ContentSource`s. A fully separate namespace. (`POST /api/widgets/centric → createWidgetCentric`, `:802`.)

---

## Where they converge — and where they stay distinct

**Convergence:** a channel, a channel-based widget on that channel, and the `/v1` API all resolve to the **same** `cc-{userId}-{folderSlug}-default` collection and the same chat-copilot context. They share retrieval data *and* persona.

```mermaid
flowchart LR
  V["YouTube videos"] -->|"transcribe + import"| COLL
  CHAN["Channel chat<br/>(dashboard)"] --> COLL
  CBWIDGET["Channel-based widget<br/>(embed)"] --> COLL
  V1["/v1/query · /v1/chat<br/>(channel_id)"] --> COLL
  COLL[("cc-{userId}-{folderSlug}-default<br/>+ UserKernelConfig persona<br/>keyed on (userId, folderSlug)")]

  WCWIDGET["Widget-centric widget"] --> WCOLL[("cc-{userId}-{widgetSlug}-default<br/>separate persona namespace")]
```

- **Retrieval** converges: all channel-facing surfaces read the same vectors.
- **Persona** converges *only if keyed correctly*: chat-copilot resolves persona from `UserKernelConfig(userId, contextId)`. `widgetService.resolveChannelContextId` (`:130`) exists specifically so persona is written under the channel's folder-slug context — its doc comment warns that *"editing persona against any other contextId (e.g. a widget slug) silently fails to apply."*
- **Distinct by design:** a **widget-centric** widget is a separate world — its own collection, its own persona namespace, its own content. It must *not* bleed into any channel's data, and vice-versa. That isolation is real and intentional.

So the "keep distinct" requirement is two-fold:
1. **Channels and widget-centric widgets are separate content namespaces** — never merge their collections.
2. **A channel and its channel-based widget(s) are the same content namespace** — they *should* stay in sync (and the persona-alignment fix ensures the persona does too).

---

## Ingestion — where a transcribed video lands

Video ingestion is, mechanically, driven by a **Widget + ContentSource** (`transcriptMemoryService.processWidgetContent`). But when the widget is channel-bound, the collection naming is **redirected to the channel's key**:

```mermaid
flowchart TB
  VID["Transcribed video segments"] --> PW["processWidgetContent(widget, contentSource)"]
  PW --> Q{"widget.channelId set?"}
  Q -->|"yes"| CH["userId = channel.userId<br/>contextId = folder.slug (or channel.id)"]
  Q -->|"no"| WCX["userId = widget.userId<br/>contextId = widget.slug (or id)"]
  CH --> IMP[("import → cc-{userId}-{contextId}-default")]
  WCX --> IMP
```

This is why the video you just processed landed in `cc-88707cd5-…-ai-news-strategy-daily-nate-b-jones-default` — the **folder slug** of its channel, not any widget slug.

---

## The abstraction gap (what "not properly abstracted yet" means)

The system already *behaves* correctly, but the design leaks in three ways:

1. **`contextId` resolution is not centralized.** The same "compute `cc-{userId}-{contextId}-default`" logic is hand-written in three places (`getContextId`/`getCollectionName`, `getWidgetContextId`/`getWidgetCollectionName`, and inline in `transcriptMemoryService`). Any change to how contexts are named must be made in all three, or they drift. The persona-alignment bug (widget slug vs folder slug) was exactly this class of drift.

2. **No unified "everything I own" view.** Channels and widgets are first-class peers but are shown on separate pages with no combined surface. There is no single place that says *"here are your knowledge sources (channels) and your chat surfaces (widgets), and how they connect."* Hence the empty-looking Widgets page.

3. **The Channel↔Widget link is legacy-flavored and optional.** `widget.channelId` is nullable and annotated "legacy," yet channel-based widgets depend on it for their entire context. The relationship is load-bearing but modeled as vestigial.

### A useful mental model

Think of a single underlying concept — call it a **Knowledge Context** (`cc-{userId}-{contextId}`) — that both entities attach to:

```mermaid
flowchart TB
  subgraph KC["Knowledge Context — cc-{userId}-{contextId}"]
    COLL[("Qdrant collection")]
    PERS["persona (UserKernelConfig)"]
    SESS["chat sessions"]
  end
  CHAN["Channel<br/>(content source: YouTube)"] -->|"contextId = folder slug"| KC
  CBW["Channel-based widget<br/>(chat surface)"] -->|"same contextId"| KC
  V1["/v1 API"] -->|"same contextId"| KC
  WCW["Widget-centric widget<br/>(content + chat)"] -->|"contextId = widget slug"| KC2["separate Knowledge Context"]
```

A **Channel** is a *content producer* for a knowledge context; a **Widget** is a *consumer/surface* over one. Channel-based widgets consume a channel's context; widget-centric widgets both produce and consume their own. Making that shared concept explicit — one resolver, one model, and a UI that shows sources and surfaces side-by-side — is the abstraction the codebase is reaching for but has not yet named.

---

## Practical answers

- **"Why don't my channels show under Widgets?"** — Because that page lists widgets, and you have none. Your channels are on **`/channels`**. To get a channel to appear on the Widgets page, create a **channel-based widget** bound to it.
- **"Do I need a widget to use `/v1/chat`?"** — No. `/v1` operates on a **channel** (`channel_id`) directly and answers over that channel's collection. A widget only adds an embeddable UI and (optionally) a persona.
- **"If I edit a channel-based widget's persona, does `/v1/chat` see it?"** — Yes, *provided* the persona is written under the channel's folder-slug context (which the alignment fix now guarantees). Persona set under a widget slug would not apply to `/v1`.
