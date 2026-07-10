# Kernel vs `IKernelMemory` — How Isolation Actually Works

**The puzzle:** every user+channel gets its own `Kernel`, yet all those kernels share **one** `IKernelMemory`. How can a per-tenant, "isolated" kernel share a memory object with everyone else and still be isolated?

**The resolution:** the word *isolation* is doing **two different jobs**, on two independent axes. The `Kernel` isolates **completion** (which LLM + whose key). The vector store isolates **data** (which Qdrant collection). `IKernelMemory` sits between them as a **stateless engine** that carries no tenant state — so sharing it leaks nothing.

---

## Two axes of isolation

| Concern | Isolated by | Granularity | Carries tenant state? |
|---|---|---|---|
| **Chat completion** (the LLM you talk to) | the **`Kernel`** | per `userId:contextId` | **Yes** — the user's API key + model live inside the kernel |
| **Vector data** (embeddings) | the **Qdrant collection name** + tag filters | per `userId:contextId` collection | **No** — routed per call |

`IKernelMemory` is neither of those. It is the shared **embedding+vector engine**. Tenancy is a **per-call parameter** (`Index = cc_{user}_{context}_default`), not a property baked into the object.

```mermaid
flowchart TB
  UA["User A / channel 1"]
  UB["User B / channel 2"]

  subgraph K["KernelManager — one Kernel per userId:contextId"]
    KA["Kernel A<br/>completion = User A key + model"]
    KB["Kernel B<br/>completion = User B key + model"]
  end

  MEM["IKernelMemory<br/>ONE shared engine<br/>embeds with GLOBAL key/model"]

  subgraph Q["Qdrant — data isolated by collection"]
    CA[("cc_userA_chan1_default")]
    CB[("cc_userB_chan2_default")]
  end

  UA --> KA
  UB --> KB
  KA -->|"chat completion (per-tenant LLM)"| UA
  KB -->|"chat completion (per-tenant LLM)"| UB
  UA -->|"memory op · Index=collA"| MEM
  UB -->|"memory op · Index=collB"| MEM
  MEM -->|"upsert / query collA only"| CA
  MEM -->|"upsert / query collB only"| CB

  MEM:::shared
  classDef shared fill:#eef4ff,stroke:#4a9eff,color:#123;
```

Completion is isolated *inside* each kernel. Memory is isolated *downstream* in Qdrant. The engine in the middle is deliberately shared.

---

## Why sharing the engine leaks nothing

A shared, stateless engine parameterized per call is the same pattern as a shared **database connection pool** or **HTTP client**: one client, many tables — the `WHERE`/table (here, the collection `Index` + tag filter) does the separation, not a separate client per tenant.

```mermaid
sequenceDiagram
  participant A as User A (import)
  participant B as User B (search)
  participant M as IKernelMemory (shared)
  participant Q as Qdrant
  A->>M: ImportDocumentAsync(Index=cc_userA_.., tags{user_id:A})
  M->>Q: upsert vectors into cc_userA_.. ONLY
  B->>M: SearchAsync(Index=cc_userB_.., filter user_id:B)
  M->>Q: query cc_userB_.. ONLY
  Q-->>B: User B results only
  Note over M,Q: same engine, different Index per call → no cross-tenant path
```

Corroboration in the codebase: **every** memory consumer injects the same root singleton via `[FromServices] IKernelMemory` — `ChatMemoryController`, `DocumentController`, `KernelMemoryRetriever`. The app has always treated memory as one shared engine. (The transcript-import bug was the lone code path that wrongly tried to pull it from the per-user kernel instead — see [Transcript Import — IKernelMemory DI Bug](./TRANSCRIPT_IMPORT_DI_BUG.md).)

---

## What a per-(user:context) Kernel actually contains

```mermaid
sequenceDiagram
  participant C as Caller
  participant KM as KernelManager
  participant SKP as SemanticKernelProvider
  C->>KM: GetUserKernelAsync(userId, contextId)
  KM->>KM: key = "userId:contextId" · lookup cache
  alt cache miss
    KM->>SKP: GetCompletionKernel(userConfig)
    SKP->>SKP: Kernel.CreateBuilder()  (fresh container)
    SKP->>SKP: register completion svc with USER key + model
    SKP->>SKP: add SK filters + enabled plugins
    SKP-->>KM: Kernel  (NO IKernelMemory inside)
    KM->>KM: cache UserKernelInfo(kernel, lastAccess)
  else cache hit
    KM->>KM: refresh LastAccessTime
  end
  KM-->>C: Kernel
  Note over KM: KernelCleanupService evicts idle kernels — Qdrant collections persist
```

A kernel is a lightweight, disposable **compute context** for chat (completion service + filters + plugins). It is cached per `userId:contextId` and can be evicted at any time — its data does not live there. The durable, isolated data lives in Qdrant collections that outlive any kernel.

---

## The one thing a shared engine does **not** isolate

Data isolation is total. The single thing the shared `IKernelMemory` does **not** give you is a **per-tenant embedding credential/model** — every tenant's text is embedded with the **global** embedding key/model from `KernelMemoryConfig`.

| Aspect | Shared `IKernelMemory` (today) | Per-user `IKernelMemory` (Fix B) |
|---|---|---|
| Data separation | ✅ by collection | ✅ by collection |
| Completion key/model | per-user (in the Kernel) | per-user (in the Kernel) |
| **Embedding** key/model | **global** | per-user (BYO embed billing) |
| Embedding consistency within a collection | ✅ guaranteed | ⚠️ risky if a user changes model/key |

So the only reason to build a per-user memory engine is **per-tenant embedding billing or per-tenant embedding model choice** — not data isolation, which the collections already guarantee. And note: embeddings *should* be produced by a single consistent model within a collection, which actually argues **for** the shared engine.

---

## The mental model, in one analogy

- **`Kernel`** = each user's own **brain** for the conversation — configured with *their* chosen LLM and *their* API key. Genuinely per-tenant.
- **`IKernelMemory`** = a shared **librarian** who files and fetches documents.
- **Qdrant collections** = each tenant's **own locked filing cabinet** (`cc_{user}_{context}_*`).

The librarian is shared, but only ever opens the *one* cabinet named in your request. Sharing the librarian ≠ sharing cabinets — which is why one memory engine serving isolated kernels is not a contradiction.
