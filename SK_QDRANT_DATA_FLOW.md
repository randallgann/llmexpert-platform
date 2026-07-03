# Semantic Kernel → Qdrant Data Flow

Visual reference for how the three content types — **YouTube video transcripts**,
**uploaded documents**, and **website / URL content** — enter the Chat Copilot
(Semantic Kernel, .NET) service, get embedded, and land in **Qdrant**, and how
they are searched back out at chat time.

All facts below are drawn from the shipped `chat-copilot` source (not the aspirational
design docs, which disagree in places — e.g. collection-name separator). Key sources:
`QdrantCollectionName.cs`, `QdrantCollectionManager.cs`, `TranscriptImportController.cs`,
`PrepareTranscriptStep.cs`, `PrepareDocumentStep.cs`, `KernelMemoryRetriever.cs`,
`MetadataAuditAggregator.cs`, and the `integration-tests/` suite.

## Collection Topology — Dual-Collection per User × Context

Each **user × context** pair owns two isolated Qdrant collections. `contextId` is the
**channelId** for transcripts/web content and the chat session's context (default
`"default"`) for chat-uploaded documents. Collection names are formatted by
`QdrantCollectionName.ToString()` as `cc-{userId}-{contextId}-{type}` (every non-alphanumeric
char normalized to `-`). Vectors are **1536-dim**, **Cosine** distance
(`QdrantCollectionManager.cs:24,298-299`).

```mermaid
graph TB
    subgraph Q["Qdrant Vector DB — 1536-dim · Cosine"]
        direction TB
        subgraph U1["User A × Context (channelId / default)"]
            MEM["cc-userA-ctx-<b>memory</b><br/><i>chat memories + chat-uploaded docs</i><br/>tags: chatid, memory"]
            DEF["cc-userA-ctx-<b>default</b><br/><i>transcripts + web/url + upload content</i><br/>tags: content_type, channel_id, …"]
        end
        subgraph U2["User B × Context"]
            MEM2["cc-userB-ctx-memory"]
            DEF2["cc-userB-ctx-default"]
        end
    end

    CT["content_type discriminator"] -.->|video_transcript| DEF
    CT -.->|upload / url / youtube| DEF
    MT["memory name discriminator"] -.->|Working / LongTerm / Document| MEM

    classDef mem fill:#1d3a5c,stroke:#4a9eff,color:#e6edf3;
    classDef def fill:#3a2c1d,stroke:#d99a4a,color:#e6edf3;
    class MEM,MEM2 mem;
    class DEF,DEF2 def;
```

- **`-memory` collections** — semantic chat memories (`WorkingMemory`, `LongTermMemory`,
  `DocumentMemory`) and documents uploaded through the chat/document flow. Tagged with
  `chatid` + `memory`. Retrieval is filtered by those tags; relevance threshold ~0.6–0.9.
- **`-default` collections** — video transcripts and externally imported content
  (uploads, crawled URLs) via `import-content`. Retrieval uses **null filters** and a
  permissive **0.3** relevance threshold to maximize recall of source material.
- **Isolation**: a user can never read another user's vectors — collection name embeds
  the userId. Collections persist across kernel release / app restart.

## Point Shape — What One Qdrant Record Looks Like

The app does not write points directly; it calls `IKernelMemory.ImportDocumentAsync`,
and Microsoft KernelMemory's Qdrant connector writes the physical point. One input
**segment** → one **document** → **N points** (KernelMemory's `partition` step may split
it). Observed shape from `MetadataAuditAggregator.cs:145-234` / `MetadataAuditTests.cs`:

```mermaid
graph LR
    subgraph Point["Qdrant Point"]
        ID["<b>id</b> (string)<br/>d={documentId}//p={partition}<br/>e.g. d=video_dQw4_000//p=0"]
        VEC["<b>vector</b><br/>float[1536]<br/>text-embedding-ada-002"]
        subgraph PL["<b>payload</b> (JSON string)"]
            direction TB
            TX["text — the chunk body"]
            SC["schema — e.g. 20231218A"]
            FL["file — e.g. memory.txt"]
            UR["url"]
            LU["last_update — ISO-8601"]
        end
        subgraph TG["<b>tags</b> (array of 'key:value')"]
            direction TB
            T1["content_type:video_transcript"]
            T2["channel_id:… · video_id:…"]
            T3["__document_id:… · __file_type:…"]
        end
    end

    classDef box fill:#1a222d,stroke:#2a3644,color:#e6edf3;
    class ID,VEC,TX,SC,FL,UR,LU,T1,T2,T3 box;
```

- **DocumentId schemes**: transcripts `video_{VideoId}_{i:000}`; imported content
  `content_{ContentId}_{i:000}`; chat-uploaded docs keyed by chat + memory name.
- **Embedded text body** carries a human-readable header before the raw text, e.g.
  transcripts: `Video: {title}\nURL: {url}\nTime: {start}s - {end}s\n\n{text}`.

## Metadata by Content Type

The `content_type` tag is the primary discriminator. `-default` records carry a rich
tag set; `-memory` records carry only `chatid` + `memory`. Fields marked ⚠ are only
written conditionally (non-empty) and the audit expects them ~0% populated today.

```mermaid
graph TB
    subgraph T["① Video Transcript — import-transcript → -default"]
        direction LR
        TT["content_type: <b>video_transcript</b><br/>user_id · channel_id<br/>video_id · video_title · video_url<br/>start_time · end_time (F1 sec)<br/>import_id (batch GUID)"]
    end
    subgraph C["② Upload / URL Content — import-content → -default"]
        direction LR
        CC["content_type: <b>upload | url | youtube</b><br/>user_id · channel_id<br/>content_id · content_title · content_url<br/>start_time · end_time · timestamp_position<br/>import_id<br/>⚠ channel_name · ⚠ upload_date"]
    end
    subgraph D["③ Chat-Uploaded Document — DocumentIngest → -memory"]
        direction LR
        DD["<b>chatid</b>: chat session GUID<br/><b>memory</b>: DocumentMemory | LongTermMemory | WorkingMemory"]
    end

    classDef t fill:#3a2c1d,stroke:#d99a4a,color:#e6edf3;
    classDef m fill:#1d3a5c,stroke:#4a9eff,color:#e6edf3;
    class TT,CC t;
    class DD m;
```

> Note the divergence: an "uploaded document" can land in **two** shapes depending on
> entry point — (i) via the chat upload flow → `-memory` with just `chatid`/`memory`
> tags, or (ii) via external `import-content` with `sourceType="upload"` → `-default`
> with the full content tag set.

## Ingestion — Three Producers Converge on One Import Path

All three content types are produced by different services but **converge** on
`rag-widget`'s `TranscriptMemoryService`, which subscribes to a single Pub/Sub results
topic (`video-processing-results`) and makes the **only HTTP hop** to chat-copilot:
`POST /api/memory/import-content` at `http://chat-copilot-webapi:3080`. Producers never
embed or touch Qdrant — **embedding + vector storage happen exclusively inside
chat-copilot** via Microsoft KernelMemory. Transport between rag-widget and the
transcriptor is **GCP Pub/Sub** throughout.

```mermaid
graph TB
    subgraph P1["① YouTube Transcripts — youtube-video-transcriptor (Python)"]
        V1["yt-dlp download → 5-min audio chunks"] --> V2["Replicate Whisper API"]
        V2 --> V3["transcript JSON → GCS<br/>rag-widget-transcription-outputs"]
    end
    subgraph P2["② Uploaded Documents — rag-widget (in-process)"]
        D1["POST /content/upload → GCS rag-widget-uploads"] --> D2["documentPubSubHandler<br/>pdf-parse / mammoth / text"]
        D2 --> D3["chunker.ts — chunk + overlap"]
    end
    subgraph P3["③ Website / URL — rag-widget (in-process)"]
        U1["POST /content/url"] --> U2["urlContentProcessor<br/>Firecrawl scrape / crawl"]
        U2 --> U3["chunker.ts — 1000 chars / 200 overlap"]
    end

    V3 -->|"video-processing-results"| BR
    D3 -->|"type: document"| BR
    U3 -->|"type: widget_content · source_type: url"| BR

    BR["<b>TranscriptMemoryService</b> (rag-widget)<br/>subscribes video-processing-results-sub<br/>routes by message type"]
    BR -->|"HTTP POST /api/memory/import-content"| CC

    subgraph CCB["chat-copilot webapi — Semantic Kernel"]
        CC["TranscriptImportController.ImportContentAsync"] --> KM["IKernelManager.GetUserKernelAsync(userId, channelId)<br/>→ IKernelMemory.ImportDocumentAsync"]
        KM --> PIPE["KernelMemory pipeline (InProcess)<br/>extract → partition → gen_embeddings → save_records<br/>text-embedding-ada-002 · 1536-dim"]
    end
    PIPE --> QD[("Qdrant<br/>cc-{userId}-{channelId}-default")]

    classDef prod fill:#233043,stroke:#4a9eff,color:#e6edf3;
    classDef bridge fill:#3a2c1d,stroke:#d99a4a,color:#e6edf3;
    classDef cc fill:#1d3a5c,stroke:#4a9eff,color:#e6edf3;
    classDef db fill:#2d1d3a,stroke:#a04ad9,color:#e6edf3;
    class V1,V2,V3,D1,D2,D3,U1,U2,U3 prod;
    class BR bridge;
    class CC,KM,PIPE cc;
    class QD db;
```

- **Chunking**: documents & URLs are chunked in rag-widget (`chunker.ts`, URL path uses
  ~1000-char targets / 200 overlap); transcripts arrive pre-segmented. KernelMemory's
  `partition` step may sub-split further. One segment → one document → **N points**.
- **Two endpoint generations coexist**: legacy `POST /api/memory/import-transcript`
  (SK Process framework, `video_*` ids) and the current `POST /api/memory/import-content`
  (`content_*` ids). The live rag-widget bridge uses `import-content`.
- **Queues**: `*-processing-requests` topics fan jobs out to processors; all completions
  land on `video-processing-results`; progress flows on `video-processing-progress` →
  WebSocket to the dashboard UI.

## Queue & Topic Map

```mermaid
flowchart LR
    RW["rag-widget API"] -->|"video-processing-queue"| TR["transcriptor (Python)"]
    RW -->|"upload-processing-requests"| DH["documentPubSubHandler"]
    RW -->|"url-processing-requests"| UP["urlContentProcessor"]

    TR -->|"video-processing-results"| TMS["TranscriptMemoryService"]
    DH -->|"video-processing-results"| TMS
    UP -->|"video-processing-results"| TMS
    TR -.->|"video-processing-progress"| WS["videoProcStatusSubscriber → WebSocket UI"]

    TMS -->|"HTTP /api/memory/import-content"| CC["chat-copilot"]
    CC --> Q[("Qdrant")]

    classDef n fill:#1a222d,stroke:#2a3644,color:#e6edf3;
    class RW,TR,DH,UP,TMS,WS,CC n;
    classDef db fill:#2d1d3a,stroke:#a04ad9,color:#e6edf3;
    class Q db;
```


## Search — When Does SK Query Qdrant, and What Does the Request Look Like?

**Short answers:** ① On the **primary chat path, every user turn** triggers retrieval —
it is not optional. ② The query sent to Qdrant is the extracted **user *intent* string**
(not the raw message), embedded to a 1536-dim vector by KernelMemory. ③ It is **not a
full dump** — results are narrowed four ways (collection selection → tag filter →
relevance threshold → token-budget truncation) before anything reaches the prompt.

### When in the code flow (every turn)

Retrieval happens inside `ChatPlugin.ChatAsync`, *after* intent extraction and *before*
the LLM completion — once per user message.

```mermaid
sequenceDiagram
    autonumber
    participant U as User
    participant CP as ChatPlugin.ChatAsync
    participant KMR as KernelMemoryRetriever
    participant KM as IKernelMemory (KM)
    participant Q as Qdrant
    participant LLM

    U->>CP: user message (every turn)
    CP->>CP: GetAudienceAsync
    CP->>CP: GetUserIntentAsync → "user intent" string
    Note over CP: intent (not raw msg) is what gets embedded
    CP->>KMR: QueryMemoriesAsync(userIntent, chatId, tokenBudget, userId, contextId)
    par parallel Task.WhenAll — one search per memory name + transcript
        KMR->>KM: SearchAsync(intent, cc-user-ctx-memory, ByTag chatid+memory, minRel)
        KM->>Q: embed intent → vector search (cosine)
        Q-->>KM: citations + relevance
    and
        KMR->>KM: SearchAsync(intent, cc-user-ctx-default, no filter, minRel 0.3)
        KM->>Q: embed intent → vector search
        Q-->>KM: transcript citations
    end
    KMR->>KMR: pool → OrderByDescending(relevance) → greedily fill token budget
    KMR-->>CP: memoryText (+ citationMap)
    CP->>CP: metaPrompt.AddSystemMessage(memoryText)
    CP->>LLM: prompt + injected context → stream response
    LLM-->>U: answer
```

> **Two paths.** The **primary path** above searches automatically on every turn. There
> is also an **agent path** (`AgentMemoryPlugin.SearchMemories`) where retrieval is an SK
> tool the model calls **on demand** — same thresholds, fixed 4000-token budget. So:
> primary = always; agent = only when the LLM decides to.

### Shape of the search request into Qdrant

```mermaid
graph LR
    subgraph REQ["KM SearchAsync request (per memory name, run in parallel)"]
        direction TB
        QRY["<b>query</b>: user intent string<br/>→ embedded to float[1536] (ada-002)"]
        IDX["<b>index</b>: cc-{userId}-{contextId}-{type}<br/>(collection = user isolation)"]
        FIL["<b>filter</b>: MemoryFilter<br/>ByTag chatid=… · ByTag memory=DocumentMemory|LongTerm|Working<br/>(transcript search: NO filter)"]
        REL["<b>minRelevance</b>: dynamic<br/>Long/Working from MemoryBalance (0.6–0.9)<br/>Document 0.66 · Transcript 0.3"]
        LIM["<b>limit</b>: -1 (unbounded)<br/>bounded later by token budget, not K"]
    end
    REQ --> QD[("Qdrant<br/>cosine similarity")]

    classDef box fill:#1a222d,stroke:#2a3644,color:#e6edf3;
    classDef db fill:#2d1d3a,stroke:#a04ad9,color:#e6edf3;
    class QRY,IDX,FIL,REL,LIM box;
    class QD db;
```

The retriever fires **multiple parallel searches** (one per memory name —
`DocumentMemory`, `LongTermMemory`, `WorkingMemory` — against the `-memory` collection,
plus one unfiltered search against the `-default` transcript collection), then merges
them. There is **no cross-collection score normalization**; raw KM relevance scores are
compared directly.

### Filtered, not dumped — the narrowing funnel

```mermaid
graph TB
    A["All vectors in Qdrant (all users)"] -->|"① collection selection<br/>cc-{thisUser}-{thisContext}-*"| B["This user × context only"]
    B -->|"② tag filter<br/>chatid + memory (memory coll.)"| C["Relevant memory type & chat"]
    C -->|"③ relevance threshold<br/>0.3 / 0.66 / 0.6–0.9 (cosine)"| D["Above-threshold hits"]
    D -->|"④ rank by relevance +<br/>greedy token-budget fill"| E["Final injected context<br/>past memories · [TranscriptContent] · doc snippets"]
    E --> F["metaPrompt.AddSystemMessage(memoryText)"]

    classDef step fill:#233043,stroke:#4a9eff,color:#e6edf3;
    classDef out fill:#1d3a5c,stroke:#4a9eff,color:#e6edf3;
    class A,B,C,D step;
    class E,F out;
```

- **① Collection** enforces user isolation — a search only ever touches the current
  user's collections (no user-id tag filter needed).
- **② Tag filter** restricts `-memory` results to the active chat (`chatid`) and the
  target memory type; the `-default` transcript search intentionally applies **no
  filter** to maximize recall.
- **③ Threshold** drops weak matches; Working/Long-term thresholds slide with the chat
  session's `MemoryBalance`.
- **④ Token budget** is the real cap (`limit = -1`): hits are sorted by descending
  relevance and included greedily until `chatMemoryTokenBudget` is exhausted — so the
  prompt gets the *strongest* matches that fit, never a full dump.

## Search Modalities — Is It Only Cosine? (What SK Uses vs. What Qdrant Offers)

**Short answer:** at chat time the SK ↔ Qdrant plane is **cosine vector similarity only**,
plus an **exact tag-equality pre-filter** (`MemoryFilter.ByTag`). There is **no** keyword /
full-text search, **no** filtered payload query, **no** count, and **no** tag aggregation
against Qdrant. A small direct-REST surface exists but is **admin/lifecycle-only**.

Crucially, counting-style questions *are* already answerable at chat time — but they are
served from **Postgres**, not Qdrant (see the next section).

```mermaid
graph TB
    subgraph A["✅ Used by SK at chat time — vector plane"]
        A1["Cosine vector similarity<br/>KernelMemory SearchAsync"]
        A2["Exact tag pre-filter<br/>MemoryFilter.ByTag chatid / memory"]
    end
    subgraph B["🛠 Exists in code — admin / lifecycle only (QdrantCollectionManager)"]
        B1["ListCollections · GET /collections"]
        B2["Create / Delete collection"]
        B3["ScrollPointsAsync — UNFILTERED sample ≤200 pts<br/>(feeds GET /api/admin/metadata-audit)"]
        B4["GET /collections/{name} — carries points_count<br/>(not surfaced to chat)"]
    end
    subgraph C["❌ Qdrant supports but code never uses"]
        C1["/points/count with filter<br/>(exact per-tag counts)"]
        C2["Facet API — distinct tag-value counts"]
        C3["Full-text payload index — match:text keyword search"]
        C4["Filtered scroll — enumerate by tag without a vector"]
    end

    classDef ok fill:#1d3a1d,stroke:#4ad97a,color:#e6edf3;
    classDef mid fill:#3a2c1d,stroke:#d99a4a,color:#e6edf3;
    classDef no fill:#3a1d22,stroke:#d94a5c,color:#e6edf3;
    class A1,A2 ok;
    class B1,B2,B3,B4 mid;
    class C1,C2,C3,C4 no;
```

- The scroll call sends **no `filter`** and no vector — it just samples the first ≤200
  points for the metadata-audit diagnostic (`QdrantCollectionManager.ScrollPointsAsync`).
- `GET /api/kernel/collections` returns the user's collection **names only** — no counts.
- Only distance metric ever configured is **Cosine** (`CreateCollectionAsync`).

## Two Retrieval Planes — Vector (Qdrant) + Relational Metadata (Postgres)

The system already has **two** retrieval planes exposed to the agent as separate SK tools.
"How many video transcripts are in my channel brain" is answered **today** by the
relational plane — `KbStatsPlugin` → `IKbStatsBackend` → an internal HTTP hop to rag-widget
→ Postgres `COUNT(*)` — **not** by Qdrant.

```mermaid
graph TB
    AGENT["ChatCopilotAgent (Semantic Kernel)<br/>FunctionChoiceBehavior.Auto"]

    subgraph VP["Vector plane — semantic 'what is said'"]
        SM["AgentMemoryPlugin.SearchMemories<br/>→ KernelMemory cosine search"] --> QD[("Qdrant<br/>cc-{userId}-{contextId}-{type}")]
    end
    subgraph RP["Relational metadata plane — inventory 'what exists'"]
        KB["KbStatsPlugin<br/>GetVideoCount · FindVideoByTitle · GetRecentVideos"]
        KB --> BE["IKbStatsBackend → PostgresKbStatsBackend (HTTP)"]
        BE -->|"GET /api/internal/kb-stats?userId&contextId&query=count<br/>X-Internal-Service: chat-copilot"| RW["rag-widget kbStatsService"]
        RW --> PG[("Postgres<br/>videos (per channel_id)<br/>content_sources (per widget_id)")]
    end

    AGENT --> SM
    AGENT --> KB
    QD -.->|"shared key: cc-{userId}-{contextId}-{type} · widgets.qdrant_collection_name"| PG

    classDef v fill:#1d3a5c,stroke:#4a9eff,color:#e6edf3;
    classDef r fill:#1d3a2e,stroke:#4ad9a0,color:#e6edf3;
    classDef db fill:#2d1d3a,stroke:#a04ad9,color:#e6edf3;
    class SM v;
    class KB,BE,RW r;
    class QD,PG db;
```

- **Vector plane (Qdrant)** answers *semantic* questions — "what did the videos say about X."
- **Relational plane (Postgres)** answers *inventory* questions — counts, title lookup,
  recency — scoped by `kbStatsService.resolveContext`, which maps an opaque `contextId`
  (folder slug / channel UUID / widget slug or UUID) to the right rows, always user-scoped.
- The two are joined by the collection-name key; `widgets.qdrant_collection_name` is the
  authoritative reverse index from a Qdrant collection back to a Postgres widget row.

## How KbStats Enters the Chat Context — Tool-Calling, Not Pre-Injection

The two planes reach the LLM by **two different mechanisms**. Vector memories are
*retrieve-then-stuff* (fetched every turn, pre-pended as a system message). KbStats is
*pull-on-demand* — a Semantic Kernel **tool** the model calls only when it decides to, on
the **agent path** (`ChatCopilotAgent`, `FunctionChoiceBehavior.Auto()`); the result comes
back mid-loop as a **function-result message**, not a pre-injected block.

```mermaid
sequenceDiagram
    autonumber
    participant U as User
    participant AC as AgentChatController
    participant AG as ChatCompletionAgent<br/>(FunctionChoiceBehavior.Auto)
    participant LLM
    participant KB as KbStatsPlugin
    participant RW as rag-widget → Postgres

    U->>AC: "how many transcripts do I have?"
    AC->>AG: clone kernel · import KbStats + Memory plugins<br/>instructions embed userId + contextId
    AG->>LLM: ChatHistory + tool schemas<br/>([Description] steers selection)
    Note over LLM: model decides a catalog Q → call a tool
    LLM-->>AG: tool_call GetVideoCount(userId, contextId)
    AG->>KB: SK auto-invokes GetVideoCountAsync
    KB->>RW: GET /api/internal/kb-stats?...&query=count
    RW-->>KB: { count: 42 }
    KB-->>AG: "There are 42 videos/transcripts available…"<br/>(pre-formatted NL string, not a raw int)
    AG->>LLM: append as FUNCTION-RESULT message in ChatHistory
    Note over LLM: 2nd iteration — reads tool result
    LLM-->>AG: final natural-language answer
    AG-->>U: "You have 42 transcripts in this channel."
```

Key mechanism facts:

- **Where it runs**: agent path only (`ChatCopilotAgent.CreateAgentAsync`), on a **cloned**
  kernel with a duplicate-import guard. The primary `ChatPlugin.ChatAsync` path does **not**
  call KbStats — it only does the vector retrieve-then-inject.
- **How the model is steered**: the `[KernelFunction]` + `[Description]` attributes become
  the tool schema; the agent **instructions** additionally hard-code guidance and inject the
  concrete `userId` / `contextId` so they are passed as arguments (scoped per chat, never
  global).
- **What comes back**: the plugin returns a **human-readable sentence**, so the
  function-result message is already grounded context — the LLM just phrases the final reply.
- **Injection contrast**:
  - *Vector memories* → `metaPrompt.AddSystemMessage(memoryText)` — **always, pre-call**.
  - *KbStats* → SK function-result message — **conditional, mid-loop tool call**.

## Proposed Enhancement — Metadata & Aggregation Over Both Planes

The seam for this **already exists**: `IKbStatsBackend` has a **reserved, unregistered**
`QdrantKbStatsBackend` stub (currently returns `-1`). The enhancement is to make the agent
robustly answer catalog/aggregation questions by routing each to its authoritative plane —
and to light up Qdrant-native counting where a vector-plane truth is wanted.

```mermaid
graph TB
    Q["User: 'How many video transcripts are in my<br/>channel brain?' / 'What topics do I have?'"]
    Q --> R{"Router — which plane is authoritative?"}

    R -->|"inventory · status · dedupe · title · recency"| PGP["Postgres plane (LIVE)<br/>content_sources / videos COUNT(*)<br/>filter source_type = video_transcript"]
    R -->|"vector-plane truth · distinct tag values ·<br/>'chunks actually embedded'"| QDP["Qdrant plane (TO BUILD)<br/>register QdrantKbStatsBackend"]

    subgraph NEW["New Qdrant-native capabilities to wire (all supported by Qdrant, unused today)"]
        N1["/points/count + filter content_type<br/>→ exact vectors per type"]
        N2["Facet API on channel_id / content_type<br/>→ distinct values & per-value counts"]
        N3["Filtered scroll / match:text<br/>→ keyword catalog lookups"]
    end
    QDP --> N1
    QDP --> N2
    QDP --> N3

    PGP --> ANS["Grounded answer + citation of source plane"]
    N1 --> ANS
    N2 --> ANS

    classDef q fill:#233043,stroke:#4a9eff,color:#e6edf3;
    classDef live fill:#1d3a2e,stroke:#4ad9a0,color:#e6edf3;
    classDef build fill:#3a2c1d,stroke:#d99a4a,color:#e6edf3;
    classDef out fill:#1d3a5c,stroke:#4a9eff,color:#e6edf3;
    class Q,R q;
    class PGP live;
    class QDP,N1,N2,N3 build;
    class ANS out;
```

**Recommended split (source-of-truth per question):**

- **Postgres is authoritative for inventory** — it has `processing_status`, dedupe
  constraints (`videos (channel_id, youtube_id)`, `content_sources`), `source_type`, and
  timestamps. "How many transcripts do I have" should count `content_sources WHERE
  widget_id = ? AND source_type = 'youtube'` (or `videos` per `channel_id`). This is the
  live path — extend `kbStatsService` with per-`source_type` counts rather than inventing
  a new one.
- **Qdrant is authoritative for the vector plane** — "how many chunks are actually
  embedded/searchable" can drift from the Postgres inventory (failed embeds, partial
  ingests). Wire `QdrantKbStatsBackend` to `/points/count` with a `content_type` filter for
  an exact per-type vector count, and use the **Facet API** for distinct `channel_id` /
  `content_type` values. This turns the current `-1` stub into a real consistency check.
- **Keep the two-plane split explicit** in the answer: report the inventory number
  (Postgres) and, when asked about search coverage, the embedded-chunk number (Qdrant) —
  and flag drift between them as a data-quality signal.

