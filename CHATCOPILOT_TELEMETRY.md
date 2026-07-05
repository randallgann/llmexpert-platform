# Chat-Copilot Telemetry & Round-Trip Time

How chat round-trip time is measured today, where the measurement stops, and the
concrete places to instrument next. Grounded in the real code:
`rag-widget/src/types/telemetry.ts`, `rag-widget/src/db/models/ChatTelemetry.ts`,
`chat-copilot/webapi/Plugins/Chat/ChatPlugin.cs`, and `chat-copilot/webapi/Program.cs`.

## Round-Trip Telemetry — What's Measured Today

**The round-trip feature is entirely client-side, in `rag-widget`.** The browser
stamps `performance.now()` at three moments (`src/types/telemetry.ts`
`TelemetryTimestamps`): **send clicked**, **first response chunk**, **response
complete** — yielding `rttMs` (total) and `ttftMs` (time-to-first-token). Each
interaction is POSTed to `/api/telemetry` and stored in the **`chat_telemetry`**
table (`ChatTelemetry` model: `rttMs`, `ttftMs`, `modelName`, `region`, `isError`,
`isPartial`). The `/telemetry` dashboard aggregates **avg / p50 / p95 / p99** and
error rate.

That's a solid *outer* measurement — but note what it is: a **black-box wall-clock**
that lumps network + queueing + the entire server pipeline into two numbers. It
cannot say *where* the time went. And `ttftMs` is measured at the client, so it
includes network latency, not just server think-time.

```mermaid
sequenceDiagram
    participant U as User
    participant W as rag-widget (browser)
    participant API as API Service
    participant CC as chat-copilot (SK webapi)
    participant AI as LLM / Qdrant

    U->>W: Click Send
    Note over W: sendTimestamp = performance.now()
    W->>API: POST chat message
    API->>CC: relay
    Note over CC,AI: server pipeline — BLACK BOX (no timing)
    CC-->>W: first stream chunk
    Note over W: firstChunkTimestamp → ttftMs
    CC-->>W: ...streaming tokens...
    CC-->>W: complete
    Note over W: completeTimestamp → rttMs
    W->>API: POST /api/telemetry (rttMs, ttftMs, model, error)
    Note over API: stored in chat_telemetry · dashboard shows p50/p95/p99
```

## Inside the Black Box — the Server Pipeline (Untimed)

A single chat message runs through ~8 stages in `ChatPlugin.ChatAsync`
(`chat-copilot/webapi/Plugins/Chat/ChatPlugin.cs:209`). The stages are only
*labeled* for the progress UI (`UpdateBotResponseStatusOnClientAsync`,
`ChatPlugin.cs:749`) — **none is timed.** The big surprise for latency work: there
are **three separate LLM round-trips** per chat, not one — *audience* extraction
(`:427`) and *user-intent* extraction run as their own completions **before** the
main answer streams (`:682`).

chat-copilot has telemetry *infrastructure* but no timing: Application Insights is
**off by default** (`appsettings.json` connection string `null`), and the Semantic
Kernel OpenTelemetry spans (enabled in `Program.cs:69-99`) export to the **console,
in Development only** — no OTLP exporter, so in production those spans leave nothing
observable. Token counts per function are captured (`GetTokenUsages`,
`ChatPlugin.cs:639`); durations are not.

```mermaid
graph TB
    A[Save user message] --> B[Render system prompt]
    B --> C[Extract audience<br/>LLM call 1 of 3]
    C --> D[Extract user intent<br/>LLM call 2 of 3]
    D --> E[Memory / Qdrant retrieval]
    E --> F[Build bot-response prompt]
    F --> G[Completion streaming<br/>LLM call 3 of 3]
    G --> H[Save response · semantic memory · token usage]

    classDef llm stroke:#ff6b6b,stroke-width:2px,color:#c0392b;
    classDef untimed stroke:#8b98a5,stroke-dasharray:4 4;
    class C,D,G llm;
    class A,B,E,F,H untimed;
```

## Improvement Targets — From One Number to a Breakdown

The dashboard tells you RTT is (say) 8s; it can't tell you that 3s was two
pre-answer LLM calls, 1s was retrieval, and 4s was the completion. These are the
cheapest, highest-leverage places to add that visibility — roughly in priority
order.

- **Wire an OTLP exporter in production.** The SK spans **already exist** (the GenAI
  OTel switch is on in `Program.cs`); today they only hit the dev console. Adding an
  OTLP endpoint is the single cheapest path to per-stage + per-LLM-call latency.
- **Time the 3 LLM round-trips.** Audience + intent + completion each deserve a
  duration; the two pre-answer calls are the most likely hidden cost and a candidate
  to parallelize, merge, cache, or skip.
- **Wrap the stage status hooks with a `Stopwatch`.** `UpdateBotResponseStatusOnClientAsync`
  (`ChatPlugin.cs:749`) already fires at each stage boundary — natural insertion
  points for per-stage timing.
- **Measure server-side TTFT** in the streaming loop (`ChatPlugin.cs:699`) — the
  client's `ttftMs` includes network; a server timestamp isolates model think-time.
- **Time Qdrant retrieval** (`KernelMemoryRetriever.QueryMemoriesAsync`, `:295`).
- **Add a correlation id** so a client `chat_telemetry` row (rttMs) joins to the
  server spans — one end-to-end trace instead of two disconnected views.

```mermaid
graph LR
    subgraph "Measured today · client wall-clock"
        RTT[rttMs · ttftMs<br/>performance.now → chat_telemetry]
    end

    subgraph "Blind spots · server-side (targets)"
        direction TB
        T1[per-stage durations]
        T2[3 LLM round-trips<br/>audience · intent · completion]
        T3[Qdrant retrieval time]
        T4[server-side TTFT]
        T5[OTLP exporter in prod<br/>SK spans already emit]
        T6[correlation id<br/>join client RTT to server spans]
    end

    RTT -.->|"cannot see into"| T1

    classDef target stroke:#4a9eff,stroke-width:2px,stroke-dasharray:5 5;
    class T1,T2,T3,T4,T5,T6 target;
```
