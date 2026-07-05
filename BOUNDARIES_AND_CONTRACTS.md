# Boundaries & Contracts — LLMExpert.io

How the platform is carved into planes, what each plane is allowed to read, and how those contracts force the behavior you can observe on the wire — including the orderings that look surprising at first (a broke key gets `402`, not `404`).

The organizing rule, at every zoom level, is a single dimension: **what a component may read**. **Tenant-blind** components see traffic, counters, and job envelopes — never who owns what; they are relocatable, horizontally scalable, and replaceable. **Tenant-aware** components own tenant data and are the only ones permitted to answer "whose channel is this?". Where real money is spent is marked with `$`.

Grounded in: `rag-widget` (M1–M4, all merged to `main` and deployed to Vultr), `openapi/openapi-v1.yaml`, `ARCHITECTURE_DIAGRAMS.md` (B4/B5 resolutions), `rag-widget/kubernetes/`.

## Platform Planes — Tenant-Blind vs Tenant-Aware

One hostname fans out across five planes. Every component shown runs today — the APISIX gateway and MCP shim (the M3/M4 programmatic edge) are now implemented and deployed alongside the original services. The **edge** and **async** planes are tenant-blind by design: the ingress routes paths, the transcriptor processes job envelopes — neither holds a database credential or can name a tenant. Only the **app plane** (and the stores it owns) may resolve ownership.

- **Three client classes, three auth contracts, never mixed**: browser session cookie, origin-scoped widget key, and the programmatic `X-API-Key` for `/v1`
- **Postgres is the only source of truth** — Qdrant is a rebuildable vector projection, GCS holds artifacts addressed by message-minted paths, Redis is a TTL-reseeded cache of ledger sums
- Redis (new in M2) is deliberately **tenant-blind**: `v1:rl:*` rate windows, `v1:spend:*` period counters, `v1:idem:*` replay store — which is exactly why M3 can hand it to the gateway without a custody problem

```mermaid
graph TB
    subgraph "Clients — one hostname, three auth contracts"
        Browser["Browser<br/>Auth0 session cookie"]
        WidgetC["Embedded widget<br/>origin-scoped widget key"]
        Agent["Agents · SDKs · scripts<br/>X-API-Key llm_live_…"]
    end

    subgraph "Edge — tenant-blind"
        Ingress["NGINX Ingress :443<br/>TLS · path router"]
        APISIX["APISIX gateway<br/>key auth · rate · spend pre-gate"]
        Shim["MCP shim /mcp<br/>JSON-RPC → REST"]
    end

    subgraph "App plane — tenant-aware"
        Landing["Landing page :3003<br/>static · authenticates no one"]
        API["api-service :3001<br/>dashboard SPA · /api · /v1 · widget chat<br/>token engine · Pub/Sub status subscriber"]
        Chat["chat-copilot webapi :3080<br/>RAG core — retrieval + generation $"]
    end

    subgraph "State plane"
        PG[("PostgreSQL :5432 — the truth<br/>users · channels · videos · keys ·<br/>token_transactions ledger")]
        Qdrant[("Qdrant :6333<br/>vector projection — rebuildable")]
        Redis[("Redis :6379 — new in M2<br/>v1:rl · v1:spend · v1:idem<br/>tenant-blind cache, never truth")]
    end

    subgraph "Async plane — tenant-blind, no DB credentials"
        PubSub["Cloud Pub/Sub<br/>video-processing-requests · -progress · -results"]
        Transcriptor["youtube-video-transcriptor<br/>yt-dlp → chunks → Whisper $ · HPA 1–10"]
        GCS["Cloud Storage<br/>audio chunks · transcripts"]
    end

    subgraph "External SaaS"
        Auth0["Auth0"]
        YT["YouTube Data API"]
        OpenAI["OpenAI $"]
        Replicate["Replicate $"]
        Stripe["Stripe"]
    end

    Browser --> Ingress
    WidgetC --> Ingress
    Agent --> Ingress

    Ingress -->|"/"| Landing
    Ingress -->|"/api · /dashboard · /v1"| API
    Ingress -->|"/chat-copilot · websocket"| Chat
    Ingress -.->|"/v1 · /mcp (M3)"| APISIX
    APISIX -.-> Shim
    APISIX -.->|"zone-2 checks only"| API
    Shim -.->|"same key forwarded"| API

    API --> Auth0
    API --> YT
    API --> Stripe
    API --> PG
    API --> Redis
    API --> Chat
    API --> PubSub

    Chat --> Qdrant
    Chat --> OpenAI

    PubSub --> Transcriptor
    Transcriptor --> GCS
    Transcriptor --> Replicate
    PubSub -->|"progress → subscriber"| API

    classDef blind fill:#e7f3f5,stroke:#0c7c8c,stroke-width:2px,color:#0b3a41;
    classDef aware fill:#efebfb,stroke:#6247c9,stroke-width:2px,color:#2a1d59;
    classDef truth fill:#efebfb,stroke:#6247c9,stroke-width:3px,color:#2a1d59;
    classDef ext fill:#f4f6f8,stroke:#8b98a5,stroke-width:1px,color:#39434e;
    class Ingress,Redis,PubSub,Transcriptor,GCS,Landing,APISIX,Shim blind;
    class API,Chat,Qdrant aware;
    class PG truth;
    class Auth0,YT,OpenAI,Replicate,Stripe ext;
```

## The /v1 Request Pipeline — Two Zones, One Seam

Zoom into api-service's `/v1` router and the same teal/violet split reappears as the middleware chain (M2, `src/api/routes/v1Routes.ts`). **Zone 1** may read only the caller's own state — key row, wallet, Redis counters — so everything it can refuse with (`401`/`429`/`402`) describes facts the caller already knows about itself. **Zone 2** may read the tenant's data and owns the no-existence-leak contract. The seam between them is now a network boundary: M3 lifted zone 1 into APISIX, so nothing above the seam is allowed to depend on the resource.

- Spending routes run **idempotency replay → spend pre-gate → controller**: a replay was already paid for and performs no new work, so it must never be re-charged or blocked
- Money is only ever spent below the seam; the pre-gate rejects **before** any LLM call or pipeline publish
- Capture is post-consume under a `SELECT … FOR UPDATE` row lock; an in-flight overshoot completes and blocks the **next** call at step 4

```mermaid
graph TB
    REQ["request + X-API-Key"] --> A

    subgraph Z1["ZONE 1 · key-scoped — reads only the caller's own state"]
        A["1 · key auth<br/>indexed key_id · constant-time hash"]
        B["2 · rate window<br/>Redis v1:rl — fixed 60s window"]
        C["3 · idempotency replay<br/>Redis v1:idem — original response, 24h"]
        D["4 · spend pre-gate<br/>wallet + payment_required + Redis v1:spend"]
        A --> B
        B --> C
        C --> D
    end

    A -->|"invalid — indistinguishable variants"| E401["401"]
    B -->|"over rate_limit_per_minute"| E429["429 + Retry-After"]
    C -->|"key seen before"| R2["stored 2xx replayed<br/>gate skipped — already paid"]
    D -->|"budget or wallet exhausted"| E402["402 — before any spend"]

    D ==>|"✂ M3 seam — this hop becomes APISIX → api-service"| V

    subgraph Z2["ZONE 2 · resource-scoped — may read tenant data"]
        V["5 · authorizeChannelAccess<br/>scope → ownership → allowlist"]
        W["6 · the work $<br/>LLM query · Pub/Sub publish"]
        X["7 · capture + reconcile<br/>FOR UPDATE ledger write → INCRBY counter"]
        V --> W
        W --> X
    end

    V -->|"missing scope · not allowlisted"| E403["403"]
    V -->|"foreign ≡ nonexistent"| E404["404 — no existence leak"]
    X -.->|"TTL reseed — Postgres wins"| D

    classDef blind fill:#e7f3f5,stroke:#0c7c8c,stroke-width:2px,color:#0b3a41;
    classDef aware fill:#efebfb,stroke:#6247c9,stroke-width:2px,color:#2a1d59;
    classDef refuse fill:#fdf3e3,stroke:#a66a00,stroke-width:2px,color:#5c3a00;
    classDef okay fill:#e9f6ee,stroke:#2f855a,stroke-width:2px,color:#1c4532;
    class A,B,C,D blind;
    class V,W,X aware;
    class E401,E429,E402,E403,E404 refuse;
    class REQ,R2 okay;
```

## Refusal Precedence — Why 402 Beats 404

An over-budget key probing another tenant's channel gets `402`, not `404`. This ordering is **forced, not stylistic**: under M3 zone 1 runs on a different machine (APISIX) that cannot know who owns `chan-9f2a1c`, so any check needing the resource must run after every check that doesn't. That order was enforced in-process from M1, so the observable behavior did not change when the seam became a network hop.

- Disclosure-safe: the 402 is computed entirely from the caller's own account state — it is identical whether the channel exists, is foreign, or is gibberish
- The existence-hiding contract (foreign = nonexistent = `404`) belongs to zone 2 and is never consulted early enough to leak
- Refusal cost at the gate is roughly one Redis read — no LLM call, no publish, no channels query

```mermaid
sequenceDiagram
    autonumber
    participant Agent as agent · over budget
    participant Gate as zone 1 · spend pre-gate
    participant Authz as zone 2 · authorizeChannelAccess
    participant PG as channels table

    Agent->>Gate: POST /v1/channels/chan-9f2a1c/sources
    Note over Gate: reads ONLY caller state —<br/>wallet row · v1:spend counter
    Gate-->>Agent: 402 spend-cap-exceeded (problem+json)
    Note over Authz,PG: never reached — the channel's existence,<br/>ownership, and allowlisting were never tested
```

## Journey — Agent Query, Two-Phase Cost Governance

`POST /v1/query` is the authorize → capture loop from B5. The pre-gate authorizes against the Redis counter (cold-seeded from Postgres); the RAG core spends; the token engine captures into the ledger under a row lock; the counter is reconciled after the fact. api-service never calls Qdrant or OpenAI for answers — the RAG core is chat-copilot's alone.

- Redis counter carries a reconcile TTL (default 900s): it expires and re-seeds from Postgres, bounding any drift — Postgres always wins
- Per-key attribution rides the existing engine: `consumeTokensWithMultiplier(…, api_key_id)`

```mermaid
sequenceDiagram
    autonumber
    participant Agent as agent
    participant In as ingress
    participant API as api-service
    participant CC as chat-copilot $
    participant Q as qdrant
    participant O as openai $
    participant PG as postgres
    participant R as redis

    Agent->>In: POST /v1/query · X-API-Key
    In->>API: path /v1 → :3001
    API->>R: zone 1 — rate window · spend counter
    Note over API: 402/429 would stop here —<br/>before any spend
    API->>PG: zone 2 — authorizeChannelAccess
    API->>CC: executeQuery(channel, question)
    CC->>Q: top-k chunks (channel collection)
    CC->>O: completion $
    CC-->>API: answer + citations + usage
    API->>PG: capture — SELECT … FOR UPDATE · ledger write
    API->>R: reconcile — INCRBY v1:spend (if exists)
    API-->>Agent: 200 · answer · citations · usage
```

## Journey — Agent Ingestion, 202 to Ready

`POST /v1/channels/{id}/sources` (M2) reuses the existing async pipeline wholesale. The `202` means "row exists, job published" — readiness is something you **read** back later, never a callback. api-service and the transcriptor have never exchanged an RPC: the Pub/Sub message **is** the entire contract, and the `video.id` riding in it (the DB uuid, not the YouTube id) is the only thread that routes Whisper's output back to the right row.

- The transcriptor holds no database credentials — everything it knows arrived in the envelope; everything it learned leaves by topic
- Source status is a pure read-mapping over `videos.processing_status`: `queued → ingesting → ready / error`
- Reserved types (`document`, `website`) return `501` at validation — they never reach the pipeline

```mermaid
sequenceDiagram
    autonumber
    participant Agent as agent
    participant API as api-service
    participant YT as youtube data api
    participant PG as postgres
    participant PS as pub/sub
    participant T as transcriptor $
    participant G as gcs

    Agent->>API: POST …/sources {type video, youtube_video_id}
    Note over API: zone 1 gate ✓ · write scope ✓ ·<br/>duplicate check → 409
    API->>YT: video metadata (title · duration · privacy)
    API->>PG: INSERT video · status queued
    API->>PS: publish video-processing-requests<br/>{jobId, video.id = DB uuid, storage prefix}
    API-->>Agent: 202 Accepted · Source status queued
    PS->>T: job envelope
    T->>G: audio chunks → transcript artifacts
    Note over T: yt-dlp → 5-min chunks →<br/>Replicate Whisper $ → combine
    T->>PS: progress → video-processing-progress
    PS->>API: status subscriber
    API->>PG: queued → ingesting → ready
    Agent->>API: GET /v1/sources/{id}
    API-->>Agent: 200 · status ready
```

## Idempotent Replay — Paid Once, Answered Twice

Writes accept an `Idempotency-Key`. The Redis store maps `(key_id, Idempotency-Key)` to the original 2xx response for 24 hours; a retry is answered from the store **before** the spend gate runs. That ordering is deliberate: a replay re-serves work that was already paid for, so it must never be re-charged — and it gives agents a safe retry loop even at the budget edge, where the retry of a succeeded write can never be refused and can never double-spend.

- Only successful (2xx) responses are stored — a failed request may be retried with the same key
- Replays are marked `X-Idempotency-Replayed: true` and cause no second row and no second publish

```mermaid
sequenceDiagram
    autonumber
    participant Agent as agent
    participant Idem as zone 1 · idempotency store
    participant Gate as zone 1 · spend pre-gate
    participant App as zone 2 · controller + pipeline

    Agent->>Idem: POST …/sources · Idempotency-Key add-src-1
    Idem->>Gate: miss — first sighting
    Gate->>App: within budget
    App-->>Agent: 202 · row created · job published
    Note over Idem: stores {status, body} · EX 24h

    Agent->>Idem: retry · same Idempotency-Key
    Idem-->>Agent: 202 replayed · X-Idempotency-Replayed true
    Note over Gate,App: skipped — already paid ·<br/>no second row · no second publish
```

## Degradation Policy — What Fails Open vs Closed

Redis is a cache and accelerator, never truth — so each consumer applies its own documented policy when Redis is unreachable. The asymmetry is deliberate: availability beats rate enforcement, a rare duplicate beats blocked writes, but **spend enforcement never fails open**.

- Rate limiter: fail **open** with a throttled warning
- Idempotency: fail **open** — the write proceeds without replay protection
- Spend gate: fall back to the authoritative Postgres sum; only if Postgres also fails is the request rejected

```mermaid
graph TB
    Down["Redis unreachable"] --> RL
    Down --> ID
    Down --> SP

    RL["rate limiter"] -->|"fail OPEN<br/>throttled warning"| Go["request proceeds"]
    ID["idempotency store"] -->|"fail OPEN<br/>retry may duplicate"| Go
    SP["spend pre-gate"] -->|"fall back"| PGS["authoritative Postgres sum<br/>getPeriodConsumption"]
    PGS -->|"reachable"| Enf["budget enforced — 402 or proceed"]
    PGS -->|"Postgres also down"| Deny["request rejected<br/>spend NEVER fails open"]

    classDef blind fill:#e7f3f5,stroke:#0c7c8c,stroke-width:2px,color:#0b3a41;
    classDef refuse fill:#fdf3e3,stroke:#a66a00,stroke-width:2px,color:#5c3a00;
    classDef okay fill:#e9f6ee,stroke:#2f855a,stroke-width:2px,color:#1c4532;
    class RL,ID,SP blind;
    class Deny refuse;
    class Go,Enf,PGS okay;
```

## M3 Relocation — The Seam Becomes a Network Hop

M3 does not add enforcement; it **moves** it. The teal slice of the `/v1` pipeline — key auth, rate window, idempotency, spend pre-gate, and the Redis they lean on — lifts out of Express and lands in APISIX at the gateway. api-service keeps only what needs tenant data. M2's test suite pins the responses (`402` before any spend, `429` + `Retry-After`, replay semantics, the fail-open/fail-closed matrix), so the relocation must be invisible on the wire.

- The gateway also gains the coarse action-scope check (B4's coarse/fine split); channel ownership stays fine-grained in the app
- The MCP shim rides the same gateway: same key forwarded, same scopes, same 402s

```mermaid
graph LR
    subgraph M2["M2 — before · all in api-service"]
        EX["Express /v1 router<br/>zone 1: auth · rate · idem · gate<br/>zone 2: authz · work · capture"]
        RD[("Redis<br/>v1:rl · v1:spend · v1:idem")]
        EX --- RD
    end

    subgraph M3["M3 — implemented · seam is a network hop"]
        GW["APISIX gateway<br/>zone 1: auth · scopes · rate · gate"]
        RD2[("same Redis<br/>same counters")]
        AS["api-service<br/>zone 2 only: authz · work · capture"]
        GW --- RD2
        GW -->|"one network hop"| AS
    end

    EX ==>|"relocated the teal slice —<br/>behavior pinned by M2 tests"| GW

    classDef blind fill:#e7f3f5,stroke:#0c7c8c,stroke-width:2px,color:#0b3a41;
    classDef aware fill:#efebfb,stroke:#6247c9,stroke-width:2px,color:#2a1d59;
    class EX,RD,GW,RD2 blind;
    class AS aware;
```
