# 00. The architecture tour

*For a professional developer who has never seen this system. Read it in twenty minutes; every code reference is a link to a line at a
pinned commit, so what you read is what ran.* Pinned heads, all read 2026-12-11:

| Repo | Head | What it holds |
|---|---|---|
| [rag-widget](https://github.com/randallgann/rag-widget/tree/c3cbbbddfa827ad1d234d6053c4181797d315506) | `c3cbbbd` | Express API, dashboard, embeddable widget, MCP shim, migrations, every Kubernetes manifest |
| [video-processing-service](https://github.com/randallgann/video-processing-service/tree/f1f775e573c991c6d19d5b632aa1ee69e9180109) | `f1f775e` | the Python transcription worker (local folder `youtube-video-transcriptor`) |
| [llmexpert-landing-page](https://github.com/randallgann/llmexpert-landing-page/tree/f36c69dedd82b8a7bcea35f680ff8d6cc6d708cd) | `f36c69d` | the static landing site (local folder `electric-landing-page-template`) |
| llmexpert-chat-service | `75825a0` | the .NET chat service, derived from Microsoft's Chat Copilot. Public since 2026-12-13 with rewritten history; `75825a0` is the code-identical successor of the private repo's `62c9466` that this tour was written against |

## 1. The system in one screen

```mermaid
%% Source: docs/learn/diagrams/00-system.mmd
flowchart TB
    subgraph clients["Clients"]
        B["Browser: landing, dashboard, /talks"]
        W["Embedded widget<br/>(a site's visitor)"]
        A["AI agent (MCP) or any HTTP client"]
    end

    subgraph vm["One Vultr VM, k3s, namespace rag-widget"]
        ING["ingress-nginx + cert-manager<br/>llmexpert.io"]

        FE["frontend<br/>Next.js static export in nginx :80"]
        API["api-service<br/>Express API + React dashboard :3001<br/>migrations run as an init container"]
        CC["chat-copilot-webapi<br/>.NET Semantic Kernel + Kernel Memory :8080"]
        WK["youtube-video-transcriptor<br/>Python worker: yt-dlp, captions, Whisper"]
        GW["apisix-gateway :9080<br/>forward-auth, rate limit, x402 routes"]
        SHIM["mcp-shim :8090<br/>stateless MCP server, 14 tools"]
        ETCD[("apisix-etcd")]

        PG[("PostgreSQL 13<br/>users, channels, videos, widgets,<br/>api keys, balances, ledger")]
        QD[("Qdrant<br/>cc-{userId}-{contextId}-{type}")]
        RD[("Redis 7<br/>rate windows, spend counters,<br/>quotes, free-tier allowances")]
    end

    subgraph gcp["Google Cloud"]
        PS["Pub/Sub<br/>video-processing-requests / -progress / -results"]
        GCS["Cloud Storage<br/>audio chunks, transcripts"]
    end

    EXT["OpenAI (chat + embeddings)<br/>Replicate (Whisper)<br/>Auth0 · Stripe · Base USDC facilitator"]

    B --> ING
    W --> ING
    A --> ING
    ING -->|"/"| FE
    ING -->|"/api, /dashboard, /talks, /api/v1/widget"| API
    ING -->|"/v1, /mcp, /.well-known/x402"| GW
    ING -->|"/chat-copilot (SignalR)"| CC
    GW -->|"/v1 after forward-auth"| API
    GW -->|"/mcp"| SHIM
    SHIM -->|"/v1 through the gateway"| GW
    GW -.-> ETCD
    API -->|"POST chats/{id}/messages<br/>POST api/memory/import-content"| CC
    API --> PG
    API --> RD
    CC --> QD
    API -->|"publish requests;<br/>subscribe progress + results"| PS
    PS -->|"requests-prod-sub"| WK
    WK -->|"progress, results"| PS
    WK <--> GCS
    API -->|"transcript download"| GCS
    WK -.-> EXT
    CC -.-> EXT
    API -.-> EXT
```

Everything in the box runs on one 4 vCPU / 8 GB VM as a single-node k3s cluster. The manifests are plain Kustomize:
[`kubernetes/base`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/kustomization.yaml#L4-L15) lists the eleven resources, the production overlay adds the
ingress and config, and the [k3s overlay](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/k3s/kustomization.yaml) renames every image to `llmexpert.local/*`
with `imagePullPolicy: IfNotPresent` because there is no registry: images are built locally and streamed into the node (§2.4). One
[ingress](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L90) does the first routing decision by path prefix.

**frontend** is the marketing site: a Next.js [static export](https://github.com/randallgann/llmexpert-landing-page/blob/f36c69dedd82b8a7bcea35f680ff8d6cc6d708cd/next.config.mjs#L4) copied into an
[nginx image](https://github.com/randallgann/llmexpert-landing-page/blob/f36c69dedd82b8a7bcea35f680ff8d6cc6d708cd/Dockerfile#L34-L37). It owns `/` and nothing dynamic; its sign-in buttons point at the API's Auth0 login.

**api-service** (rag-widget) is the centre: an Express API that also serves the React dashboard bundle and the public `/talks` page, owns
PostgreSQL, publishes ingest work, and is the only service that talks to the chat service on behalf of users. Schema changes are numbered
migrations run by an [init container](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/api-service.yml#L21-L31) before the app starts.

**chat-copilot-webapi** is a fork of Microsoft's Chat Copilot: Semantic Kernel for the model call, Kernel Memory for vector search over
Qdrant. It is the only service that reads or writes Qdrant. Configured with OpenAI `gpt-4o` for chat and `text-embedding-ada-002` for
embeddings (generator selection at appsettings [161](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/appsettings.json#L161) and [196](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/appsettings.json#L196), the active models at [439–441](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/appsettings.json#L439-L441)); production runs the agent orchestration path
([`Service__UseAgentOrchestration=true`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/chat-copilot-webapi.yml#L48-L49)).

**youtube-video-transcriptor** is a Python worker with no HTTP API. It pulls one Pub/Sub subscription, downloads audio, takes the YouTube
caption track when there is one and otherwise sends five-minute chunks to Whisper on Replicate, and publishes progress and a result.

**apisix-gateway** fronts the programmatic surface: `/v1` and `/mcp`. It authenticates every `/v1` call by asking api-service
(forward-auth), applies a rate-limit backstop, and carries the keyless x402 routes. Its routes are JSON files in git
([`kubernetes/base/apisix/routes`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json)), converged into **apisix-etcd** by a Job.

**mcp-shim** is a stateless MCP server: fourteen tools, each a 1:1 mapping onto a `/v1` endpoint
([`tools.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/tools.ts#L115)). It holds no state and no auth logic; it calls `/v1` back through the gateway.

**PostgreSQL 13** holds everything relational: users and their prepaid balance, channels, videos, widgets, API keys, the ledger, the
Talks metadata. **Qdrant** holds vectors, one collection per user and knowledge context, named only by the resolver
([`collectionName`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/context/knowledgeContextResolver.ts#L162) in rag-widget,
[`GetCollectionNameString`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Services/QdrantCollectionManager.cs#L70) in chat-copilot; the two must stay byte-identical).
**Redis 7** is the fast lane: `/v1` rate windows and spend counters, binding price quotes, free-tier allowances. Its outage policy is
written down: rate limits fail open, the spend gate never does.

**Pub/Sub and Cloud Storage** are the only pieces outside the VM. Three topics carry ingest
([request, progress, result](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/gcp-config.yaml#L10-L19)); two buckets hold audio chunks and finished
transcripts. They are also why the stack does not yet run locally without a Google account (planned, direction §5 weeks 3–4).

## 2. Four request paths

### 2.1 A visitor's question becomes a timestamped answer

A site owner has embedded the widget script, served by api-service from [`/widget-embed`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/app.ts#L301). A visitor types a
question.

1. The embed posts to `POST /api/v1/widget/{widgetId}/sessions/{sessionId}/messages`
   ([`api-client.ts:94`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/widget-vanilla/src/api-client.ts#L94)). The ingress has a dedicated rule for that prefix
   ([`ingress-prod.yaml:415`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L415)); app.ts mounts the public widget routes at
   [line 374](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/app.ts#L374) and the route lands in
   [`sendWidgetMessage`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/publicWidgetController.ts#L437). No login: the widget id is the credential, scoped
   by the widget's allowed origins.
2. **Money before work.** [`widgetBillingGate`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/publicWidgetController.ts#L42) reserves the owner's $0.02
   fee under the owner's row lock, inside the widget's daily cap
   ([`widgetSpendStatus`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/billing/widgetBilling.ts#L89)). A paused widget answers 402 to the visitor before any
   model call. The fee is kept only at delivery ([line 641](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/publicWidgetController.ts#L641)) and refunded once
   if the answer never arrives.
3. **Guardrail.** If enabled, an intent classifier decides whether the question is on topic
   ([line 502](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/publicWidgetController.ts#L502)); a rejection is free.
4. **Retrieval and answer** happen in chat-copilot. [`widgetService.executeQuery`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/widget/widgetService.ts#L226)
   resolves the widget's collection name and posts the message to
   [`chats/{chatId}/messages`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/widget/widgetService.ts#L268) on the chat service, streaming when the client asked
   for SSE. There, [`ChatController.ChatAsync`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/ChatController.cs#L98-L105) takes the
   [agent branch](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/ChatController.cs#L176) and calls
   [`ChatCopilotAgent.ChatAsync`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/ChatCopilotAgent.cs#L75). The agent's one tool,
   [`SearchMemories`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/AgentMemoryPlugin.cs#L85), runs a Kernel Memory cosine search
   ([line 254](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/AgentMemoryPlugin.cs#L254)) against the collection `cc-{userId}-{contextId}-default`, with an optional
   `content_id` tag filter ([`ContentIdFilter`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Plugins/Chat/ContentIdFilter.cs#L26)) when the caller restricted the
   search to named videos. The model answers from the returned passages.
5. **Timestamps.** Every passage carries `start_time` and `timestamp_position` tags written at import
   ([`TranscriptImportController.cs:314`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L314)), so a citation is a video id
   plus seconds. rag-widget turns that into a `youtube.com/watch?v=…&t=…` locator, reading the stored segments to snap to a real
   segment start ([`citationLocator.ts:55`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/citationLocator.ts#L55)), and returns the answer with `sources`.

What to notice: the API never touches Qdrant on the read path; isolation is the collection name, not a filter; and the charge is
decided and reserved before the first byte of model output.

### 2.2 A YouTube channel URL becomes chunks in Qdrant

A signed-in owner adds a channel in the dashboard and selects videos. (The `/v1` `transcribe` tool and a keyless x402 call take the same
pipeline from a different entrance; this is the dashboard one.)

1. **Quote, then debit, then queue.** `POST /api/channels/{id}/quote` prices the selection by duration and stores a binding quote in
   Redis; `POST /api/channels/{id}/process` ([`channelRoutes.ts:75`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/channelRoutes.ts#L75)) spends that quote and
   debits the balance in [`ingestJobService.acceptExisting`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/ingest/ingestJobService.ts#L1056). Only then does
   [`queueVideosForProcessing`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcessor.ts#L24) publish one message per video
   ([line 134](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcessor.ts#L134) → [`pubSubService.ts:77`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/messaging/pubSubService.ts#L77))
   to `video-processing-requests-prod`.
2. **The worker.** The container's entry point is [`cloud-vm-processor.py`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/Dockerfile#L41). It reads its subscription name from
   [`SUBSCRIPTION_ID`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L55) (the k3s config sets `video-processing-requests-prod-sub`,
   [`gcp-config.yaml:19`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/gcp-config.yaml#L19)) and opens a streaming pull
   ([line 1964](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1964)). Each message runs [`process_message`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1324): try the
   caption track first ([line 1421](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1421)); if none, download audio with yt-dlp, split it into
   five-minute chunks with ffmpeg ([line 1537](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1537), length from
   [`CHUNK_LENGTH_SECONDS`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L61)), upload the chunks to Cloud Storage
   ([line 1562](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1562)), transcribe them in parallel on Replicate's Whisper
   ([`transcribe_chunks_parallel`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L832)), and stitch the pieces back with absolute offsets
   ([`combine_transcription_results`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L886)). The transcript JSON goes to the output bucket
   ([`upload_results`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1155)); progress and a final result are published
   ([`publish_completion_result`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1042)).
3. **Back in api-service.** [`videoProcStatusSubscriber`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcStatusSubscriber.ts#L97) consumes the
   progress topic and updates the `videos` row and the dashboard over WebSocket
   ([`handleMessage`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcStatusSubscriber.ts#L155)).
   [`transcriptMemoryService`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L291) consumes the results topic, downloads
   the transcript from the bucket ([line 1201](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L1201)) and posts it to the
   chat service's [`api/memory/import-content`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L1332) with the owner's user
   id and the channel's context id.
4. **Chunks and embeddings.** [`TranscriptImportController`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L214) tags each
   segment with video id, `start_time` and `timestamp_position`
   ([line 314](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L314)) and hands it to Kernel Memory's
   [`ImportDocumentAsync`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L334), which embeds it with OpenAI and upserts the
   point into `cc-{userId}-{channelId}-default`. A failed video is refunded by api-service; nothing is retried on-chain or on-card.

What to notice: the API process is the only writer of money and the only publisher; the worker is stateless and horizontally scalable
in principle (one replica on this VM); the vector store is written by exactly one code path in one service.

### 2.3 An agent's MCP tool call becomes a metered `/v1` query

An agent configured with `https://llmexpert.io/mcp` and a bearer API key calls the `search_talks` tool.

1. **Edge.** The ingress sends `/mcp` to the gateway ([`ingress-prod.yaml:111`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L111));
   the APISIX route [`mcp-shim.json`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/mcp-shim.json#L4) rate-limits by client address and proxies to
   [`mcp-shim-svc:8090`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/mcp-shim.json#L56). The shim is stateless Streamable HTTP: a fresh server per
   request, no sessions ([`httpServer.ts:82`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/httpServer.ts#L82)).
2. **Translate, don't decide.** Each tool is registered from a table ([`mcpServer.ts:62`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/mcpServer.ts#L62)) and its
   handler makes one `/v1` request ([line 89](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/mcpServer.ts#L89)); `search_talks` maps to
   `POST /v1/search/talks` ([`tools.ts:417`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/tools.ts#L417)). The bearer is forwarded as `X-API-Key`
   ([`v1Client.ts:106`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/v1Client.ts#L106)), never inspected, to
   [`V1_BASE_URL`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/config.ts#L41) = the gateway, so every control runs once, on that hop.
3. **Forward-auth.** The `/v1` route ([`v1-api.json`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json#L25)) calls
   `GET /internal/v1/authenticate` on api-service before proxying. That endpoint
   ([`authenticateGatewayRequest`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/v1/v1ForwardAuthController.ts#L81)) looks the key up, checks the action
   scope, consumes a per-key Redis rate window, runs the spend pre-gate, and answers 204 with `X-LLM-*` principal headers
   ([line 142](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/v1/v1ForwardAuthController.ts#L142)) or a problem+json 401/402/403/429 that APISIX relays. A
   600/min gateway backstop sits behind it ([line 40](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json#L40)).
4. **Trust, verified.** Production runs [`V1_TRUST_GATEWAY_AUTH=true`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/kustomization.yaml#L273):
   the app accepts the principal headers only with the shared `X-Gateway-Secret`
   ([`verifyGatewaySecret`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/v1GatewayTrust.ts#L56)), and NetworkPolicies keep anything but the gateway from
   reaching `/v1` directly. With the flag off, the same middleware runs in-process; the dispatch is one env var.
5. **Query and charge.** The route ([`v1Routes.ts:87`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/v1Routes.ts#L87)) runs idempotency, the Redis spend
   pre-gate ([`v1SpendPreGate.ts:26`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/v1SpendPreGate.ts#L26)) and the controller. The Talks adapter turns
   `filters` into video ids, and `v1QueryService` sends chat-copilot the same `chats/{id}/messages` call as §2.1 with the `contentIds`
   restriction. Then the money: a free daily unit if one is left
   ([line 305](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L305)), else a $0.02 debit in a row-locked transaction
   ([line 365](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L365)). PostgreSQL is the source of truth; the Redis counter is a pre-gate that
   re-seeds from it.
6. **No account at all.** Without a key the request matches the x402 route
   ([`v1-x402-pay.json`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-x402-pay.json#L39)), which sets `X-LLM-Auth-Mode: x402` and 10/min per
   address. The [`x402Payment`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/x402Payment.ts#L16) middleware answers 402 with a signed-price document; the
   agent signs a USDC authorization on Base, retries, and the app verifies and settles through a facilitator before doing the work, under
   a shadow user per payer address. The same shim relays the payment in and out of MCP `_meta`.

What to notice: three enforcement layers (edge rate limit, forward-auth, in-app debit) and one source of truth; the shim can be
reasoned about as "an HTTP client"; and the owner's December decision makes all gates free while the code stays as teaching material.

### 2.4 A deploy

There is no CI deploy and no registry. Every change ships by hand, on the owner's word, and each one is recorded in a packet under
`docs/milestones/` ([example](../milestones/T2_P1_DEPLOY_CHECKLIST.md)).

1. **Rollback tag first.** On the node, tag the running image: `k3s ctr -n k8s.io images tag llmexpert.local/<svc>:latest
   llmexpert.local/<svc>:pre-<change>`. The tag is named in the packet, so the undo is one command.
2. **Build for the node.** `docker build --platform linux/amd64 -t llmexpert.local/<svc>:latest .` (the transcriptor uses
   `Dockerfile.optimized` and tag `:optimized`).
3. **Push without a registry.** [`k3s-push-image.sh`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh#L25) streams `docker save` over SSH into
   the node's containerd, then `rollout restart` and waits for `rollout status` ([lines 28–29](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/scripts/production/k3s-push-image.sh#L28-L29)).
   Because the k3s overlay pins `IfNotPresent` on a fixed tag, the restart picks up the imported image. api-service's init container
   runs pending migrations on the way up. chat-copilot is the exception: its data PVC is ReadWriteOnce, so it is scaled 0 → 1 instead
   of rolled.
4. **Verify live, then record.** The packet lists the live checks (a real query, a real 402, the log lines) and the lead writes the
   running image digest, the rollback tag and the Docker cleanup into the packet, then merges and pushes the branch.
5. **Roll back** by pushing the `pre-<change>` tag with the same script. Schema rollbacks use the migration's `.down.sql` and are
   avoided by writing additive migrations.

## 3. Where to read next

**Current.** [`ARCHITECTURE_DIAGRAMS.md`](../../ARCHITECTURE_DIAGRAMS.md), [`SK_QDRANT_DATA_FLOW.md`](../../SK_QDRANT_DATA_FLOW.md)
(collection topology, point shape, the search funnel; the collection naming and search path were checked against the heads above),
[`WIDGETS_VS_CHANNELS.md`](../../WIDGETS_VS_CHANNELS.md) (why channels and widgets share one collection template),
[`BOUNDARIES_AND_CONTRACTS.md`](../../BOUNDARIES_AND_CONTRACTS.md), the `/v1` contract [`openapi/openapi-v1.yaml`](../../openapi/openapi-v1.yaml)
(browsable at `openapi/index.html`), rag-widget's own [`CLAUDE.md`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/CLAUDE.md) (the per-subsystem reference the agents work from),
and [`docs/milestones/`](../milestones/README.md): [`TRANSCRIPTION_API_PLAN.md`](../milestones/TRANSCRIPTION_API_PLAN.md) for the
`/v1`, MCP and x402 design (T1–T4), [`TALKS_COLLECTION_PLAN.md`](../milestones/TALKS_COLLECTION_PLAN.md) for public collections, and
the `ISSUE_<n>` packets for how each change was specified, built, verified and shipped.

**Historical** (kept as written; the deploy target they describe no longer exists): in `rag-widget/docs`, the Minikube, GKE, SIT,
multi-environment and ingress guides, and `KubernetesDeployment.md`; in the worker repo, the `gke-*` notes and `cloudbuild.yaml`; in this
repo, `PROJECT_OVERVIEW.md`, `SHARING_STRATEGY.md`, `KNOWLEDGE_CONTEXT_ROADMAP.md` and `docs/PRODUCT_STRATEGY.md`. Pub/Sub topic names in
`rag-widget/CLAUDE.md` are the non-`-prod` originals; production uses the `-prod` names in `gcp-config.yaml`.

**Planned walkthroughs** ([direction §5](../LEARNING_PLATFORM_DIRECTION.md)): [01 a YouTube URL becomes a timestamped answer](./01-url-to-answer.md) (published); [02 an MCP
tool call becomes a paid query](./02-mcp-call-to-metered-query.md) (published); [03 run it locally, no cloud account](./03-run-it-locally.md) (published); [04 deploying to one VM with k3s, and rolling back](./04-deploy-one-vm-k3s.md) (published); [05 running a solo project with an agent team](./05-solo-project-agent-team.md) (published); [06 evals: what we built, what the talks say, what we are changing](./06-evals.md) (published). Each
expands one section of this tour.

To render this page with its diagram locally: `./diagram-viewer/serve.sh`, then open
`http://localhost:8000/diagram-viewer/?src=../docs/learn/00-tour.md`.

## 4. What it costs to run

Monthly, as of December 2026. The owner pays these personally; only the VM is a fixed line item, the rest are usage-based and small
at the current traffic.

| Item | What it pays for | USD / month |
|---|---|---|
| Vultr VM | the one k3s node (`vc2-4c-8gb`: 4 vCPU, 8 GB, 150 GB disk) | 40 |
| Google Cloud | Pub/Sub, Cloud Storage, Secret Manager | small, usage-based |
| Auth0 | dashboard sign-in | small, usage-based |
| Replicate | Whisper minutes for uncaptioned videos; voice work for the shorts | cents per run |
| OpenAI | chat completions and embeddings | small, usage-based |
