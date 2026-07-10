# Transcript Import — `IKernelMemory` DI Bug

**Symptom:** a video transcribes successfully, then the UI hangs at **"processing 95%"** and never reaches *done*.

**Root cause (one line):** `TranscriptImportController` resolves `IKernelMemory` from the **per-user kernel's** service container, but `IKernelMemory` is only registered in the **app-root** container — so the lookup throws and the import returns HTTP 500.

This document shows the objects and flows at the code level, why it is latent-vs-surfaced, and the two candidate fixes.

---

## Where the pipeline actually breaks

The YouTube download + Whisper transcription now works end-to-end (residential-proxy fix). The failure is strictly in the **post-transcription import** step that vectorizes segments into Qdrant.

```mermaid
flowchart LR
  subgraph WK["youtube-video-transcriptor (worker)"]
    DL["Download via residential proxy"] --> CH["Chunk + Whisper"] --> UP["Upload transcript to GCS"]
  end
  subgraph API["api-service"]
    RES["Consume completion result"] --> IMP["POST /api/memory/import-content"]
  end
  subgraph CC["chat-copilot-webapi"]
    CTRL["TranscriptImportController"]
  end
  UP --> RES
  IMP --> CTRL
  CTRL -->|500 Internal Server Error| IMP
  IMP -->|status left at 95%| UIX["UI stuck: processing 95%"]

  DL -.->|OK| CH
  CH -.->|OK| UP
  CTRL:::bad

  classDef bad fill:#ffe0e0,stroke:#d33,color:#900;
```

Everything upstream of `TranscriptImportController` is green. The controller is the single red box.

---

## The two DI containers (the crux)

There are **two different service containers** at play. `IKernelMemory` lives in one; the controller looks in the other.

```mermaid
flowchart TB
  subgraph ROOT["App-root DI container (WebApplication.Services)"]
    direction TB
    AKM["AddKernelMemoryServices() — Program.cs:58"] --> IKM["IKernelMemory (singleton)\nbuilt from GLOBAL KernelMemoryConfig\nKernelMemoryClientExtensions.cs:79"]
    KMGR["KernelManager (singleton)"]
    SKP["SemanticKernelProvider (singleton)"]
  end

  subgraph PUK["Per-user Kernel.Services (fresh container)"]
    direction TB
    NOTE["Built by Kernel.CreateBuilder()\nSemanticKernelProvider.cs:68"]
    CHAT["IChatCompletionService (per-user key)"]
    FILT["SK filters + logging"]
    MISS["IKernelMemory  ❌ NOT registered"]
  end

  SKP -->|"GetUserKernelAsync builds"| PUK
  CTRL["TranscriptImportController.cs:256\nkernel.Services.GetRequiredService IKernelMemory"]
  CTRL -->|"looks HERE"| MISS
  IKM -. "actually registered HERE" .-> CTRL

  MISS:::bad
  IKM:::good
  classDef bad fill:#ffe0e0,stroke:#d33,color:#900;
  classDef good fill:#e2f6e2,stroke:#2a7,color:#060;
```

`SemanticKernelProvider.InitializeCompletionKernel` calls `Kernel.CreateBuilder()` — a **brand-new, isolated** service collection. It registers logging, SK filters, and the chat-completion service, but **never** `IKernelMemory`. The root singleton is invisible to it.

---

## Failing call sequence

```mermaid
sequenceDiagram
  participant API as api-service
  participant CT as TranscriptImportController
  participant KM as KernelManager
  participant PK as Per-user Kernel.Services
  API->>CT: POST /api/memory/import-content (24 segments)
  CT->>CT: EnsureCollectionExistsAsync()  ✅
  CT->>KM: GetUserKernelAsync(userId, channelId)
  KM-->>CT: Kernel (fresh container, no IKernelMemory)  ✅
  CT->>PK: kernel.Services.GetRequiredService<IKernelMemory>()
  PK--x CT: InvalidOperationException — no service registered
  CT-->>API: HTTP 500 "An error occurred while importing the content"
  Note over API: video status left at 95% (processing)
```

Observed log line:

> `No service for type 'Microsoft.KernelMemory.IKernelMemory' has been registered.`
> at `TranscriptImportController.ImportContentAsync(...) TranscriptImportController.cs:line 256`

Note the per-user OpenAI **key is now found** (`Successfully retrieved and set API key … provider OpenAI`) and the kernel **is** created — the failure is purely the `IKernelMemory` resolution afterward.

---

## Why it looked like it "worked before"

```mermaid
timeline
  title Latent bug, surfaced by the YouTube fix
  Jun 04 : c61c017 refactor — line 256 switched to kernel.Services (broken)
  Jul 03 : chat-copilot image redeployed WITH the broken refactor
  (weeks) : YouTube cookies dead — videos never complete, import never runs, bug LATENT
  Jul 09 : residential-proxy fix — videos complete again
  Jul 09 : import step runs for the first time in weeks - 500 surfaces
```

The refactor shipped broken, but the upstream YouTube outage meant the import path was never exercised. Fixing the download un-hid it.

---

## Object model

```mermaid
classDiagram
  class TranscriptImportController {
    -IKernelManager _kernelManager
    +ImportContentAsync(request) IActionResult
  }
  class IKernelManager {
    <<interface>>
    +GetUserKernelAsync(userId, contextId) Kernel
  }
  class KernelManager
  class ISemanticKernelProvider {
    <<interface>>
    +GetCompletionKernel(userConfig) Kernel
  }
  class SemanticKernelProvider {
    -InitializeCompletionKernel(userConfig) Kernel
  }
  class Kernel {
    +IServiceProvider Services
  }
  class KernelMemoryClientExtensions {
    +AddKernelMemoryServices(appBuilder)$
  }
  class IKernelMemory {
    <<interface, app-root singleton>>
  }

  TranscriptImportController --> IKernelManager : ctor inject
  IKernelManager <|.. KernelManager
  KernelManager --> ISemanticKernelProvider : builds via
  ISemanticKernelProvider <|.. SemanticKernelProvider
  SemanticKernelProvider ..> Kernel : Kernel.CreateBuilder()
  KernelMemoryClientExtensions ..> IKernelMemory : registers in ROOT
  TranscriptImportController ..> IKernelMemory : resolves from Kernel.Services (WRONG container)
```

---

## Fix A — resolve from the app-root container (restore prior behavior)

Inject the already-registered root singleton into the controller and drop the per-user lookup.

```mermaid
flowchart LR
  CTRL["TranscriptImportController\nctor: IKernelMemory _memory"] --> ROOTIKM["IKernelMemory (root singleton)\nglobal KernelMemoryConfig key"]
  ROOTIKM --> IMPORT["ImportDocumentAsync → Qdrant"]
  ROOTIKM:::good
  classDef good fill:#e2f6e2,stroke:#2a7,color:#060;
```

```csharp
// ctor: add  IKernelMemory memory  → this._memory = memory;
// line 253-256 removed; use:
await this._memory.ImportDocumentAsync(uploadRequest);
```

- **Pros:** tiny, low-risk; exactly what worked for months; singleton already registered.
- **Con:** embeddings use the **global** embedding key from `KernelMemoryConfig`, **not** each user's BYO key. (Requires that global embedding key to be set.)

> **This is the faithful restoration, not a reversal of intent.** Line 329's own comment says *"resolves same singleton from DI"* — the author expected a shared singleton and just reached for it the wrong way. Every other memory consumer (`ChatMemoryController`, `DocumentController`, `KernelMemoryRetriever`) already injects that same root singleton via `[FromServices]`.
>
> **Data isolation is unaffected.** Each per-channel Qdrant collection (`cc_{user}_{context}_default`, passed as `Index` on every call) keeps tenants separate regardless of whether the memory engine is shared. See [Kernel vs IKernelMemory — How Isolation Actually Works](./KERNEL_MEMORY_ISOLATION.md).

---

## Fix B — register `IKernelMemory` into the per-user kernel (BYO-key intent)

Build a per-user `IKernelMemory` (user's embedding key + Qdrant) inside `InitializeCompletionKernel`, so `kernel.Services` resolves it as line 256 expects.

```mermaid
flowchart TB
  SKP["SemanticKernelProvider.InitializeCompletionKernel"] --> BUILD["KernelMemoryBuilder\n(user embedding key + Qdrant)"]
  BUILD --> REG["builder.Services.AddSingleton IKernelMemory"]
  REG --> PUK["Per-user Kernel.Services\nnow HAS IKernelMemory"]
  CTRL["TranscriptImportController.cs:256"] --> PUK
  PUK:::good
  classDef good fill:#e2f6e2,stroke:#2a7,color:#060;
```

- **Pros:** matches the multi-tenant BYO-key design; per-user embeddings; line 256 becomes correct as written.
- **Con:** larger change to `SemanticKernelProvider`; must thread embedding config + Qdrant per user; more test surface.

---

## Decision needed

| | Fix A (root singleton) | Fix B (per-user memory) |
|---|---|---|
| Change size | ~5 lines in the controller | ~30-50 lines in the provider |
| Embedding key | global | per-user (BYO) |
| Risk | low | medium |
| Matches original design | yes (shared singleton, per line 329 + all other consumers) | no — adds a new capability (per-tenant embeddings) |
| Data isolation | preserved (by collection) | preserved (by collection) |

Both require a chat-copilot rebuild + redeploy to the Vultr registry.

> **On isolation:** per-user/channel isolation comes from the Qdrant **collection** (`Index`), not from separate memory engines — so neither fix changes tenant separation. The only thing Fix B adds is a **per-tenant embedding key/model**. Full model: [Kernel vs IKernelMemory — How Isolation Actually Works](./KERNEL_MEMORY_ISOLATION.md).
