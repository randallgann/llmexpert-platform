# Architecture Diagrams - LLMExpert.io

> **Related:** [Semantic Kernel → Qdrant Data Flow](./SK_QDRANT_DATA_FLOW.md) — how video
> transcripts, documents & web content move in and out of Qdrant, the search modalities
> (cosine vs. metadata/counts), the two retrieval planes (Qdrant + Postgres), and the
> KbStats tool-calling mechanism. In the diagram viewer, use the **Documents** switcher in
> the sidebar.

## Programmatic Layer — Features & Status

**Status: live (as of 2026-10-20).** The programmatic-access layer runs on the Vultr k3s node and is live-validated at `https://llmexpert.io/v1` and `/mcp`. Milestones M1–M4 built its six core features (see [`docs/milestones/`](./docs/milestones/README.md)). The Transcription API (T1–T4, see [`TRANSCRIPTION_API_PLAN.md`](./docs/milestones/TRANSCRIPTION_API_PLAN.md)) extended it with collections, a shared transcript cache, x402 payments and paid MCP. In the diagrams, **solid green** nodes are built and deployed; **dashed blue** nodes are not built yet (SDK/CLI, Auth0 M2M, `document`/`website` ingestion, a managed edge).

**Core features (M1–M4):**

- **`/v1` REST API (M1/M2).** OpenAPI 3.1 contract at `openapi/openapi-v1.yaml`, implemented by the API service: read, query and write. T1 added collections, quote, transcribe, jobs and transcripts.
- **APISIX gateway (M3).** Self-hosted data plane and etcd config store in-cluster, fronting `/v1` and `/mcp`. Key auth runs through forward-auth.
- **API keys (M1).** Deterministic-lookup programmatic keys. Since T1, the dashboard mints them (shown once) and revokes them at `/settings/account`.
- **Channel-scoped authorization (M1).** The user is the tenant. Keys carry `query`/`read`/`write` scopes and a channel allowlist (`programmatic_api_keys`, `api_key_channels`, audit table). The gateway checks the scope; the app checks channel access with `authorizeChannelAccess`.
- **Cost governance (M1/M2).** Token engine plus a Redis pre-gate, two-phase authorize→capture; `402`/`429` are returned at the edge.
- **MCP server (M4, extended in T4).** Thin, stateless JSON-RPC→REST shim with 13 tools over `/v1`; the caller's key is forwarded through the gateway. Keyless callers pay per call with x402. Listed in the MCP Registry as `io.llmexpert/transcription`.

**Added by the Transcription API (T1–T4):** collections with any-URL ingest and per-key metering (T1), a shared transcript cache with cross-tenant dedupe (T2), x402 USDC payments on Base mainnet for keyless transcribe and query (T3), and paid MCP via `_meta['x402/payment']` (T4). Captions-first transcription is built but blocked on a residential proxy.

**Gaps — current status:**

- **G1 · Redis — CLOSED.** In-cluster Redis backs the rate-limit windows, spend pre-gate, and idempotency store (M2/M3).
- **G2 · Metering pipeline — PARTIAL.** Per-key token ledger (`TokenTransaction.api_key_id`) and live `GET /v1/usage` shipped; keyless calls settle per request in USDC via x402 (T3). The usage→billing/Stripe rollup for an API tier is not wired yet.
- **G3 · Data model — MOSTLY CLOSED.** `programmatic_api_keys`, `api_key_channels`, `programmatic_api_key_audit`, and `api_key_id` on `TokenTransaction` exist; a first-class Org/Account and Plan/Quota entity remain deferred.
- **G4 · API robustness — CLOSED.** RFC 9457 problem+json, `Idempotency-Key`, cursor pagination, and size/timeout limits are implemented.
- **G5 · Observability — PARTIAL.** Gateway-issued `X-Request-Id` correlates through to app logs and the problem `instance`; APISIX Prometheus metrics + access logs; an audit table exists. Full distributed tracing across Chat→Qdrant→OpenAI is still partial (see [`CHATCOPILOT_TELEMETRY.md`](./CHATCOPILOT_TELEMETRY.md)).
- **G6 · Key lifecycle — MOSTLY CLOSED.** Keys carry `is_active`/`expires_at` and an audit trail. Since T1 the dashboard mints keys (shown once) and revokes them; rotation is not built.
- **G7 · Security posture — PARTIAL.** Edge rate-limit + spend pre-gate + a two-layer trust boundary (shared secret + NetworkPolicy) ship; Cloud Armor/WAF and RAG prompt-injection/exfiltration defenses remain deferred.
- **G8 / G9 · Versioning-deprecation policy and SDK strategy — OPEN.** Only `/v1` exists; no SDK/CLI is built yet.

**Not built yet (next-milestone candidates):** Auth0 M2M / OIDC (API auth Phase 2), `document`/`website` source ingestion (DM1 — currently returns `501`), official SDKs + CLI, a developer portal, and a managed edge (Cloud Armor) for public launch.

**Design decisions (rationale record):**

- **MCP = a thin, stateless JSON-RPC→REST shim.** Scope: expose a small set of **MCP tools** that map 1:1 onto existing `/v1` operations (`query_channel`, `list_channels`, `list_sources`, `get_source`, `add_source`, `get_usage`) — the shim translates MCP JSON-RPC ↔ REST and returns results as MCP content. Decisions: **(1)** **tools only** — no `resources`/`prompts`/`sampling`/subscriptions yet (reserved); **(2)** **stateless Streamable HTTP** transport (each request independent, no server-managed session / no SSE), so the shim is a plain stateless Deployment behind APISIX — **no session affinity, HPA-friendly**, which dissolves the stateful-vs-HPA concern; **(3)** **reuse the same key auth** — the MCP client presents the `/v1` API key; the shim forwards it so the *same* gateway auth, scopes, rate-limit, and spend-cap apply — no MCP-native OAuth yet; **(4)** write tools (`add_source`) require the key's `write` scope, identical to REST. **Promote-to-full-MCP-server trigger:** need for resources/prompts/streaming/sampling or MCP-native OAuth — additive, becomes a dedicated stateful MCP service. M4 shipped these six tools; T4 extended the shim to 13 (transcription, collections and x402-paid calls) on the same design. See *MCP Shim* below.
- **Cost governance = reuse the existing token engine + a Redis pre-gate.** Grounded in `rag-widget`: `tokenTrackingService.consumeTokens`/`consumeTokensWithMultiplier` is already an atomic (DB-transaction), `ModelPricing`-multiplier-aware engine with a **hard kill-switch already present** (`payment_required`/token-debt blocks consumption). So cost governance is extend-not-build. Decisions: **(1)** reuse `tokenTrackingService` as the source of truth, add nullable **`api_key_id` on `TokenTransaction`** for per-key attribution; **(2)** enforce in the **native token unit** (the wallet + `ModelPricing` multipliers); **USD is a derived view** — so the key's spend cap is a **token-denominated period budget**, not USD; **(3)** **layered limits**: per-request max → per-key period budget (new on programmatic keys) → per-tenant wallet (`tokenBalance`); **(4)** **two-phase (authorize→capture):** APISIX + **Redis** pre-gate rejects exhausted/over-rate keys (`402`/`429`) *before* any LLM spend (this makes **Redis / gap G1 load-bearing**), then the app post-consumes via the token engine (Postgres = truth), reconciling Redis↔Postgres; **(5)** overshoot completes in-flight then blocks the **next** call via a **per-key `payment_required`-style** state; and the `User` read in `consumeTokens` gets a **`SELECT … FOR UPDATE` (row lock)** to be race-safe under agent concurrency. `402` = budget exhausted; `429` = rate limit. See *Cost Governance* below. *(Revised the authorization design: key field `spend_cap_usd` → token period budget.)*
- **Authorization = User-as-tenant + channel-scoped programmatic keys.** Grounded in the real `rag-widget` schema: there is **no Org/Tenant entity** (everything hangs off `user_id`), channels are single-owner, and authz is ad-hoc per-controller `where:{userId}` scoping. Decisions: **(1)** keep the **User as the tenant**, defer any Org (design the key's owner as an indirection so an Account can be layered later — a milestone change); **(2)** add a **new `programmatic_api_keys` table** rather than overloading the existing widget-locked `api_keys` (different semantics: origin-scoped widget key vs. channel-scoped programmatic key); **(3)** keys carry two scoping dimensions — **action scopes `query`/`read`/`write`** (shared with the Phase-2 Auth0 OAuth scopes) and a **channel allowlist defaulting to least-privilege** (explicit `api_key_channels`, opt-in "all owner channels"); **(4)** **deterministic key lookup** (`llm_live_<key_id>_<secret>`, indexed `key_id` + secret hash) — not the O(n) bcrypt scan the widget keys use; **(5)** **enforcement split** — the APISIX gateway checks the action scope + limits (coarse), the API service enforces channel ownership via a new shared `authorizeChannelAccess(principal, channelId, action)` helper (fine). See *Programmatic Authorization Model* below. *(Follow-on: gap **G3** — adds `programmatic_api_keys`, `api_key_channels`, `programmatic_api_key_audit` to the data model.)*
- **API auth = self-issued API keys now; Auth0-for-API (M2M + device-code) as an additive Phase 2.** Rationale: keeping the gateway self-contained avoids a *second* layer integrating with Auth0 while the API is pre-launch (today only the app service calls Auth0). The gateway validates keys locally — no new Auth0 dependency, and Auth0 scope modeling is deferred. It's not a lock-in: the gateway can later accept an Auth0 bearer *alongside* keys (the OpenAPI already lists both schemes), so Phase 2 is additive, not a migration. **Flip/Phase-2 trigger:** external/partner consumers or the need to see all authentications (website vs API, per-human) consolidated in the Auth0 dashboard. Real token shapes and the required Auth0 setup are captured in `docs/auth-phase2-reference.md`. Tenant scouting confirmed both Auth0 paths are greenfield (no M2M app, no device grant, no scopes defined) and the website is authorization-code + PKCE + refresh.
- **Canonical API contract = OpenAPI 3.1 `/v1`.** The draft contract lives at `openapi/openapi-v1.yaml` (rendered at `/openapi/`). It is the source of truth the SDK, gateway normalization, versioning, and contract tests derive from, and it already encodes the domain model (DM1/DM2), the auth schemes, the RFC 9457 error contract, idempotency, pagination, and the usage/spend endpoint. It evolves with each milestone; T1–T4 added the collections, transcription and x402 paths.
- **Gateway = APISIX (Apache APISIX), self-hosted.** Chosen over Kong because the features needed for a metered public API — OSS OIDC/JWKS validation of Auth0 tokens, rich rate-limiting, and native dynamic API-key issuance — are all OSS in APISIX but Enterprise in Kong. **Data plane is self-hosted in-cluster** (data residency for customer content + keys, LLM-cost/abuse enforcement adjacent to the API, and MCP streaming under our control). **Control plane is deferred** to the launch milestone. **Flip condition:** if at launch we want a polished managed developer portal + analytics and to offload control-plane ops, revisit **Kong + Konnect** (hybrid) — but migrating gateways after routes/plugins/keys are written is the expensive path. **Cluster impact:** APISIX uses **etcd** as its config store, so it adds an etcd StatefulSet alongside the gateway Deployment (see *Kubernetes Deployment Architecture*). MCP stays a separate self-controlled service, not an APISIX plugin.

- **DM1 · Domain boundary — generic `Source`, not per-type endpoints.** A channel holds `Source` members discriminated by `type` (`video` now; `document`, `website` reserved). The retrieval core (query) is source-agnostic; only ingestion input and citation provenance are polymorphic. Ships video-only today; new types are additive, never breaking. Reflected in `openapi/openapi-v1.yaml`. *(Follow-on: the data model gap **G3** must add a generalized `Source` entity replacing the video-specific one.)*
- **DM2 · Container stays `Channel`.** "Channel" is video-flavored but is kept as the container name for product continuity — renaming would cascade through the existing data model and dashboard for little gain while it still holds mixed sources. Revisit at a milestone, not now.

**Diagram consistency fixes (tracked):**

- **D1 · FIXED** — client-layer MCP nodes relabeled "MCP Client / Agents"; the platform-side MCP surface is the thin shim behind the gateway (see *MCP Shim*).
- **D2 · `Ingress → Chat Copilot` exposes Chat directly** — programmatic (ideally all) access should be mediated by the API/gateway. Flag as possible exposure.
- **D3 · "API Service — business logic only"** contradicts it also serving the Dashboard UI (`:3001`) and the session `/api` path.

The programmatic layer is live on the Vultr k3s node: six core features from M1–M4, extended by the Transcription API (T1–T4) with collections, a transcript cache, x402 payments and paid MCP. As of 2026-10-20.

```mermaid
graph LR
    Clients[Agents · scripts · MCP clients]

    subgraph "Programmatic layer — live"
        GW[APISIX gateway + etcd<br/>fronts /v1 and /mcp]
        MCP[MCP server · stateless shim<br/>13 tools · listed in the MCP Registry]
        API["/v1 REST · OpenAPI 3.1 contract<br/>read · query · write"]
        KEYS[API keys<br/>self-serve from the dashboard]
        AUTHZ[Channel-scoped keys<br/>query · read · write scopes]
        COST[Cost governance<br/>token engine + Redis pre-gate · 402 / 429]
    end

    subgraph "Added by the Transcription API (T1–T4)"
        COLL[Collections + any-URL ingest<br/>quote · transcribe · jobs]
        CACHE[Shared transcript cache<br/>cross-tenant dedupe]
        X402[x402 · USDC on Base mainnet<br/>keyless pay-per-call]
        PMCP[Paid MCP<br/>x402 via _meta]
    end

    NEXT["Not built yet:<br/>Auth0 M2M · document/website sources · SDK/CLI"]

    Clients -->|/v1| GW
    Clients -->|/mcp| GW
    GW -->|/mcp| MCP
    MCP -->|forwards the key| GW
    GW -->|/v1| API
    GW --- KEYS
    GW --- AUTHZ
    GW --- COST
    API --- COLL
    API --- CACHE
    GW --- X402
    MCP --- PMCP
    API -.-> NEXT

    classDef done stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    classDef next stroke:#4a9eff,stroke-width:2px,stroke-dasharray:5 5;
    class GW,MCP,API,KEYS,AUTHZ,COST,COLL,CACHE,X402,PMCP done;
    class NEXT next;
```

## System Architecture Overview

> **Hosting (since 2026-10-04):** everything inside "Ingress" through "Data Layer" runs on a
> single-node **k3s** cluster on one Vultr VM (see
> [Kubernetes Deployment Architecture](#kubernetes-deployment-architecture)). Pub/Sub, Cloud
> Storage and Secret Manager are managed GCP services outside the cluster.

```mermaid
graph TB
    subgraph "Client Layer"
        subgraph "Human Clients"
            Browser[Web Browser]
            Widget[Embedded Widget]
        end
        subgraph "Programmatic Access Layer"
            SDK[SDKs<br/>Python / TypeScript]
            CLI[CLI]
            MCP[MCP Client / Agents]
            Code[Code Blocks / Raw REST]
        end
    end
    
    subgraph "Ingress Layer"
        Ingress[NGINX Ingress<br/>SSL/TLS Termination · cert-manager]
    end
    
    subgraph "API Gateway Layer"
        Gateway[APISIX Gateway<br/>key auth via forward-auth · scope<br/>rate-limit · spend pre-gate · routes /v1 + /mcp]
    end
    
    subgraph "Application Layer"
        Landing[Landing Page<br/>:3003]
        API[API Service<br/>+ Dashboard UI<br/>:3001]
        ChatAPI[Chat Copilot<br/>WebAPI<br/>:3080]
        Shim[MCP Shim<br/>:8090]
    end
    
    subgraph "Processing Layer"
        Transcriptor[YouTube Video<br/>Transcriptor]
        PubSub[Google Cloud<br/>Pub/Sub]
        GCS[Google Cloud<br/>Storage]
    end
    
    subgraph "Data Layer"
        Postgres[(PostgreSQL<br/>:5432)]
        Qdrant[(Qdrant Vector DB<br/>:6333)]
        Redis[(Redis<br/>:6379)]
    end
    
    subgraph "External Services"
        Auth0[Auth0<br/>Authentication]
        YouTube[YouTube<br/>Data API + media]
        Replicate[Replicate<br/>Whisper API]
        LLMs[LLM APIs<br/>OpenAI · Anthropic · Google AI]
        SecretMgr[GCP Secret<br/>Manager]
        Firecrawl[Firecrawl]
    end
    
    Browser --> Ingress
    Widget --> Ingress
    SDK --> Ingress
    CLI --> Ingress
    MCP --> Ingress
    Code --> Ingress
    Ingress --> Landing
    Ingress -->|"session /api · status WebSocket"| API
    Ingress -->|"/chat-copilot · SignalR"| ChatAPI
    Ingress -->|"/v1 · /mcp"| Gateway
    Gateway -->|"/v1 · forward-auth"| API
    Gateway -->|/mcp| Shim
    Shim -->|"/v1 back through gateway"| Gateway
    
    API --> Auth0
    API --> Postgres
    API --> Redis
    API -->|"stats · cleanup · deletes"| Qdrant
    API -->|"transcript import · queries"| ChatAPI
    API -->|publish requests| PubSub
    API -->|document uploads| GCS
    API -->|channel + video metadata| YouTube
    API -->|URL content| Firecrawl
    
    ChatAPI --> LLMs
    ChatAPI -->|"vectors (embed · search)"| Qdrant
    ChatAPI -->|LLM API keys| SecretMgr
    
    PubSub -->|requests| Transcriptor
    Transcriptor -->|"progress · results"| PubSub
    Transcriptor -->|yt-dlp audio download| YouTube
    Transcriptor -->|"audio chunks · transcripts"| GCS
    Transcriptor --> Replicate
    
    PubSub -->|"progress · results"| API

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    classDef proposed stroke:#4a9eff,stroke-width:2px,stroke-dasharray:5 5;
    %% Gateway + MCP shim are built & deployed; MCP client + raw REST work today. SDK/CLI not built yet.
    class Gateway,Shim implemented;
    class SDK,CLI proposed;
```

Transcripts reach Qdrant only through chat-copilot: the transcriptor writes the transcript to
Cloud Storage and publishes a result; the API service downloads it and imports the segments
via chat-copilot (Kernel Memory), which embeds them and writes the vectors. The API service
also talks to Qdrant directly, but only for collection stats, cleanup and deletes.

## Authentication Flow (PKCE)

```mermaid
sequenceDiagram
    participant User
    participant Browser
    participant API
    participant Auth0
    
    User->>Browser: Click Login
    Browser->>Browser: Generate code_verifier
    Browser->>Browser: Generate code_challenge
    Browser->>Auth0: Redirect to /authorize<br/>with code_challenge
    Auth0->>User: Show login form
    User->>Auth0: Enter credentials
    Auth0->>Browser: Redirect with auth code
    Browser->>API: POST /api/auth/callback<br/>with code & code_verifier
    API->>Auth0: Exchange code for tokens<br/>with code_verifier
    Auth0->>API: Return tokens
    API->>API: Store refresh token<br/>in HttpOnly cookie
    API->>Browser: Return access token<br/>via state token
    Browser->>Browser: Store access token<br/>in memory
    
    Note over Browser,API: Subsequent API Calls
    Browser->>API: API request with<br/>Bearer token
    API->>API: Validate JWT
    API->>Browser: Return data
    
    Note over Browser,API: Token Refresh
    Browser->>API: POST /api/auth/refresh
    API->>Auth0: Refresh token
    Auth0->>API: New tokens<br/>(with rotation)
    API->>Browser: New access token
```

## Programmatic Auth — API Keys (shipped) / M2M (Phase 2)

**Status:** the **API-key** path is implemented and live (M1/M3) — the gateway verifies a key via forward-auth against the app's deterministic key lookup. Since T3 the gateway also accepts two keyless credentials: a **collection token** (`Authorization: Bearer ct_…`, returned once by `transcribe` or `create_collection`) for status and transcript reads, and an **x402 payment** (USDC on Base) for pay-per-call transcribe and collection query. The **OAuth2 M2M (Auth0)** path is still the deferred **Phase 2** (not yet built; any other bearer token is ignored); it is drawn below as a future scheme the gateway would accept alongside these.

The PKCE flow above **does not apply to programmatic clients** — PKCE presumes a human at a browser performing an interactive redirect and consent. Take away the user and the redirect and PKCE has nothing to protect. It also stores the refresh token in an HttpOnly cookie and the access token in memory (both browser constructs), so it is physically unusable headless anyway.

Programmatic clients authenticate **non-interactively** instead:

- **OAuth2 Client Credentials (Auth0 M2M)** — `client_id` + `client_secret` → access token. No user, no redirect. The token represents the **application / tenant itself**, not a user.
- **API keys** — simplest option; the gateway verifies a key hash directly (not OAuth). Represents a key / tenant.
- **Interactive CLI** is the exception — with a real human it can use **loopback-redirect PKCE** or the **Device Authorization Grant** (like `gcloud auth login`), because there *is* a user to delegate for.

Two consequences: M2M tokens carry **no user identity**, so RBAC and usage-metering key off **client/tenant + scopes**, not a user; and this validation path lives in the **API Gateway**, distinct from the API service's existing user-JWT validation. Acting on behalf of a *specific* end user is a separate delegated path (user mints a scoped key, or a 3-legged flow) — don't conflate it with M2M.

```mermaid
sequenceDiagram
    participant Client as SDK / CLI / Agent
    participant Gateway as API Gateway
    participant Auth0
    participant API as API Service

    Note over Client,Auth0: One-time — register M2M client or mint API key in dashboard

    alt OAuth2 Client Credentials (M2M)
        Client->>Auth0: POST /oauth/token<br/>client_id + client_secret + audience
        Auth0->>Client: access_token (app identity + scopes)
        Client->>Gateway: request + Bearer access_token
        Gateway->>Auth0: validate token signature + scopes
        Auth0->>Gateway: valid
    else API Key
        Client->>Gateway: request + X-API-Key header
        Gateway->>Gateway: verify key hash + look up tenant/scopes
    end

    Gateway->>Gateway: enforce scopes, rate limit, meter usage
    Gateway->>API: forward normalized request<br/>(tenant + scopes context)
    API->>Gateway: response
    Gateway->>Client: response + usage headers
```

## Video Processing Pipeline

```mermaid
graph LR
    subgraph "Initiation"
        User[User] --> Dashboard[Dashboard UI]
        Dashboard --> API[API Service]
    end
    
    subgraph "Message Queue"
        API --> Publish[Publish to<br/>Pub/Sub Topic]
        Publish --> Queue[video-processing-requests]
    end
    
    subgraph "Processing"
        Queue --> Transcriptor[Transcriptor Service]
        Transcriptor --> Download[Download Video]
        Download --> Extract[Extract Audio]
        Extract --> Split[Split into<br/>5-min chunks]
        Split --> Upload[Upload to GCS]
        Upload --> Whisper[Send to<br/>Whisper API]
        Whisper --> Combine[Combine Results]
    end
    
    subgraph "Storage"
        Combine --> JSON[Save Transcript<br/>to GCS]
        Combine --> Embed[Generate<br/>Embeddings]
        Embed --> Vector[Store in<br/>Qdrant]
    end
    
    subgraph "Status Updates"
        Transcriptor --> Progress[Publish Progress]
        Progress --> StatusTopic[video-processing-progress]
        StatusTopic --> StatusSub[API subscribes]
        StatusSub --> WebSocket[WebSocket to UI]
    end
```

## Chat Query Flow

```mermaid
sequenceDiagram
    participant User
    participant Widget
    participant API
    participant ChatCopilot
    participant Qdrant
    participant OpenAI
    
    User->>Widget: Enter question
    Widget->>API: POST /api/query
    API->>API: Validate auth token
    API->>ChatCopilot: Forward query
    ChatCopilot->>Qdrant: Search vectors
    Qdrant->>ChatCopilot: Return relevant chunks
    ChatCopilot->>ChatCopilot: Build context
    ChatCopilot->>OpenAI: Send prompt<br/>with context
    OpenAI->>ChatCopilot: Generate response
    ChatCopilot->>API: Return response
    API->>API: Track usage
    API->>Widget: Send response
    Widget->>User: Display answer
```

## Kubernetes Deployment Architecture

> **Since 2026-10-04 the whole platform runs on ONE Vultr VM** (`vc2-4c-8gb`, 4 vCPU / 8 GB,
> region `ord`) as a single-node **k3s** cluster, replacing the 2–5 node VKE cluster to cut
> hosting cost (~$120/mo → ~$40/mo). Manifests: `rag-widget/kubernetes/overlays/k3s` (layers on
> `overlays/production`). There is no container registry: images are built locally as
> `llmexpert.local/*` and imported straight into the node's containerd with
> `rag-widget/scripts/production/k3s-push-image.sh`. Every app runs one replica and the HPAs are
> pinned to 1 so the platform fits in 8 GB. PVCs use k3s's `local-path` (node disk).

```mermaid
graph TB
    Internet((Internet<br/>llmexpert.io)) -->|"DNS A → VM IP · :80/:443"| LB

    subgraph VM["Vultr VM · vc2-4c-8gb · single-node k3s"]
        subgraph "Edge (kube-system / ingress-nginx / cert-manager)"
            LB[k3s servicelb<br/>binds :80/:443 on the VM IP]
            Ingress[NGINX Ingress Controller]
            CertMgr[cert-manager<br/>Let's Encrypt http01]
        end

        subgraph "Deployments (namespace rag-widget)"
            Landing[frontend · landing page<br/>Replicas: 1]
            API[api-service<br/>Replicas: 1 · HPA pinned 1]
            Chat[chat-copilot-webapi<br/>Replicas: 1]
            Trans[youtube-video-transcriptor<br/>Replicas: 1 · no HPA]
            Gateway[apisix-gateway<br/>Replicas: 1 · HPA pinned 1]
            Shim[mcp-shim<br/>Replicas: 1 · HPA pinned 1]
            Postgres[postgres<br/>Replicas: 1 · PVC 50Gi]
            Qdrant[qdrant<br/>Replicas: 1 · PVC 30Gi]
            Redis[redis<br/>pre-gate · idempotency · gateway limits<br/>Replicas: 1 · PVC 5Gi]
        end

        subgraph "StatefulSets"
            Etcd[apisix-etcd<br/>config store · Replicas: 1]
        end

        subgraph "Services"
            LandingSvc[frontend<br/>:3003]
            APISvc[api-service<br/>:3001]
            ChatSvc[chat-copilot-webapi<br/>:3080]
            PostgresSvc[postgres<br/>:5432]
            QdrantSvc[qdrant<br/>:6333]
            RedisSvc[redis<br/>:6379]
            GatewaySvc[apisix-gateway-svc<br/>:9080]
            EtcdSvc[apisix-etcd<br/>:2379]
            ShimSvc[mcp-shim-svc<br/>:8090]
        end

        subgraph "ConfigMaps & Secrets"
            Config[ConfigMaps<br/>- gcp-config<br/>- apisix-config]
            Secrets[Secrets<br/>- auth0-secret · postgres-secret<br/>- apisix-secret · stripe-secret<br/>- api-keys-secret · gcp-secrets<br/>- transcription-secrets<br/>- youtube-cookies · youtube-proxy<br/>- llmexpert-tls]
        end

        Storage[(local-path PVs<br/>VM disk)]
    end

    subgraph GCP["Google Cloud (managed, outside the VM)"]
        PubSub[Pub/Sub<br/>*-prod topics + subs]
        GCS[Cloud Storage<br/>rag-widget-prod-*]
        SM[Secret Manager]
    end

    LB --> Ingress
    CertMgr -.->|TLS cert| Ingress
    Ingress --> LandingSvc --> Landing
    Ingress -->|"session /api · status WS"| APISvc --> API
    Ingress -->|"/chat-copilot"| ChatSvc --> Chat
    Ingress -->|"/v1 · /mcp"| GatewaySvc --> Gateway
    Gateway -->|"/v1 · forward-auth"| APISvc
    Gateway -->|"/mcp"| ShimSvc --> Shim
    Shim -->|"/v1 back through gateway"| GatewaySvc
    Gateway --> EtcdSvc --> Etcd
    Gateway -->|limit-count| RedisSvc

    API --> PostgresSvc --> Postgres
    API --> QdrantSvc --> Qdrant
    API --> RedisSvc --> Redis
    API --> ChatSvc
    Chat --> QdrantSvc

    Postgres --- Storage
    Qdrant --- Storage
    Redis --- Storage

    API <-->|"gcp-sa-key.json"| PubSub
    Trans <--> PubSub
    Trans --> GCS
    API --> GCS
    Chat --> SM

    Trans --> Config
    Trans --> Secrets
    API --> Config
    API --> Secrets
    Gateway --> Config
    Gateway --> Secrets

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    class Gateway,GatewaySvc,Etcd,EtcdSvc,Shim,ShimSvc,Redis,RedisSvc implemented;
```

## Data Model Overview

```mermaid
erDiagram
    User ||--o{ Channel : owns
    User ||--o{ Widget : creates
    User ||--o{ ChatSession : has
    User ||--o{ TokenTransaction : tracks
    
    Channel ||--o{ Video : contains
    Channel ||--o{ Widget : has
    Channel ||--o{ ChatSession : hosts
    
    Video ||--o{ Transcript : has
    Video ||--o{ VectorEmbedding : generates
    
    ChatSession ||--o{ ChatMessage : contains
    ChatSession }o--|| Channel : belongs_to
    ChatSession }o--|| User : belongs_to
    
    Widget }o--|| Channel : displays
    Widget ||--o{ WidgetConfig : has
    
    User {
        string id PK
        string email
        string auth0_id
        datetime created_at
        json metadata
    }
    
    Channel {
        string id PK
        string user_id FK
        string youtube_channel_id
        string title
        json metadata
        datetime last_sync
    }
    
    Video {
        string id PK
        string channel_id FK
        string youtube_video_id
        string title
        string status
        datetime processed_at
    }
    
    ChatSession {
        string id PK
        string user_id FK
        string channel_id FK
        string external_session_id
        datetime created_at
        boolean is_active
    }
```

## Security Architecture

```mermaid
graph TB
    subgraph "External Access"
        Internet[Internet Traffic]
    end
    
    subgraph "Edge Security"
        CDN[CDN/DDoS Protection]
        WAF[Web Application Firewall]
        SSL[SSL/TLS Termination]
    end
    
    subgraph "Authentication Layer"
        Auth0[Auth0 PKCE Flow]
        JWT[JWT Validation]
        RBAC[Role-Based Access]
    end
    
    subgraph "API Security"
        RateLimit[Rate Limiting]
        Validation[Input Validation]
        CORS[CORS Policy]
        CSP[Content Security Policy]
    end
    
    subgraph "Data Security"
        Encryption[Encryption at Rest]
        Transit[Encryption in Transit]
        Secrets[K8s Secrets Management]
    end
    
    Internet --> CDN
    CDN --> WAF
    WAF --> SSL
    SSL --> Auth0
    Auth0 --> JWT
    JWT --> RBAC
    RBAC --> RateLimit
    RateLimit --> Validation
    Validation --> CORS
    CORS --> CSP
    CSP --> Encryption
    Encryption --> Transit
    Transit --> Secrets
```

## Component Communication Matrix

```mermaid
graph LR
    subgraph "Service Communication"
        API[API Service]
        Chat[Chat Copilot]
        Trans[Transcriptor]
        Landing[Landing Page]
        
        API -->|REST| Chat
        API -->|PubSub| Trans
        Trans -->|PubSub| API
        Landing -->|REST| API
        API -->|WebSocket| Landing
    end
    
    subgraph "Data Access"
        API2[API Service]
        Chat2[Chat Copilot]
        Trans2[Transcriptor]
        
        Postgres[(PostgreSQL)]
        Qdrant[(Qdrant)]
        GCS[(GCS)]
        
        API2 --> Postgres
        API2 --> Qdrant
        Chat2 --> Qdrant
        Trans2 --> GCS
        Trans2 --> Qdrant
    end
```

## Scaling Strategy

> **Target strategy, not current state.** On the single-node k3s VM (since 2026-10-04) every
> workload runs one replica and the HPAs are pinned to 1. Scaling today is vertical: resize the
> VM plan, then raise the HPA limits in `rag-widget/kubernetes/overlays/k3s`. The limits below
> apply once the platform moves back to a multi-node cluster.

```mermaid
graph TB
    subgraph "Horizontal Scaling"
        API[API Service<br/>Min: 1, Max: 3<br/>CPU Target: 70%]
        Trans[Transcriptor<br/>Min: 1, Max: 10<br/>CPU Target: 60%]
        Chat[Chat Copilot<br/>Min: 1, Max: 2<br/>Memory Target: 80%]
    end
    
    subgraph "Vertical Scaling"
        Postgres[PostgreSQL<br/>Start: 2GB RAM<br/>Max: 8GB RAM]
        Qdrant[Qdrant<br/>Start: 4GB RAM<br/>Max: 16GB RAM]
    end
    
    subgraph "Queue Scaling"
        PubSub[Pub/Sub<br/>Auto-scales based<br/>on message volume]
    end
    
    Load[Load Balancer] --> API
    Load --> Trans
    Load --> Chat
```

## Programmatic Authorization — Key & Scoping Model (implemented)

The authorization model, **implemented in M1** as the `programmatic_api_keys`, `api_key_channels`, and `programmatic_api_key_audit` tables. Grounded in the real `rag-widget` schema (no Org entity; the **User is the tenant**; channels are single-owner). A programmatic key is owned by a user and carries two independent scoping dimensions:

- **Action scopes** — `query` / `read` / `write` (shared with the Phase-2 Auth0 OAuth scopes).
- **Channel scope** — a **least-privilege allowlist** (`api_key_channels`), or an opt-in `all_channels` flag for all of the owner's channels.

It's a **new table**, separate from the existing widget-locked `api_keys` (different semantics). `user_id` is the tenant today but modeled as an indirection so an Account/Org can be layered later. Lookup is **deterministic** (indexed `key_id` + secret hash), not the O(n) bcrypt scan the widget keys use. An audit table records issuance/rotation/revocation/use (serves gaps G5/G6).

```mermaid
erDiagram
    User ||--o{ ProgrammaticApiKey : owns
    User ||--o{ Channel : owns
    ProgrammaticApiKey ||--o{ ApiKeyChannel : "scoped to"
    Channel ||--o{ ApiKeyChannel : "granted in"
    ProgrammaticApiKey ||--o{ ProgrammaticApiKeyAudit : logs

    ProgrammaticApiKey {
        uuid id PK
        uuid user_id FK "owner/tenant — indirection for future Account"
        string key_id "public, indexed for fast lookup"
        string secret_hash "verify only"
        string key_prefix "display eg llm_live_xxx"
        enum scopes "array of query|read|write"
        boolean all_channels "true bypasses allowlist"
        int rate_limit_per_minute
        int token_budget_period "spend cap — native tokens; USD derived"
        boolean is_active
        timestamp expires_at
        timestamp last_used_at
    }
    ApiKeyChannel {
        uuid api_key_id FK
        uuid channel_id FK
    }
    Channel {
        uuid id PK
        uuid user_id FK "single owner"
    }
    ProgrammaticApiKeyAudit {
        uuid id PK
        uuid api_key_id FK
        enum action "issue|rotate|revoke|use"
        string ip
        timestamp created_at
    }
```

## Programmatic Authorization — Enforcement Split (implemented)

**Implemented in M3.** Defense in depth across the two edges: the **gateway** does coarse checks via forward-auth against the app (is the key valid, does it hold the action scope the route needs, is it within limits); the **API service** does fine-grained resource authz (does this key's owner actually own the requested channel, and is that channel in the key's allowlist). Data-model authz stays in the app — APISIX never sees the ownership graph.

```mermaid
graph LR
    Client[Client + API key] --> GW

    subgraph "APISIX Gateway — coarse"
        GW[Authenticate key<br/>indexed key_id lookup] --> GScope[Check action scope<br/>route needs query/read/write]
        GScope --> GLimit[Rate limit · quota · spend cap]
    end

    GLimit --> API

    subgraph "API Service — fine-grained"
        API[Resolve key:<br/>owner_id + allowed_channels + scopes] --> AuthZ[authorizeChannelAccess<br/>principal · channelId · action]
        AuthZ --> Query[Owner-scoped query<br/>userId + channel allowlist]
    end

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    class GW,GScope,GLimit,API,AuthZ,Query implemented;
```

## Cost Governance — Spend Caps & Kill-Switch (implemented)

**Implemented in M1 (DB-based) + M2 (Redis pre-gate).** Cost governance reuses the existing token engine rather than building new. `tokenTrackingService` already meters against a prepaid **token wallet** (`User.tokenBalance`), applies `ModelPricing` multipliers, and **already has a kill-switch** — `payment_required` (token debt) blocks consumption. It extends that engine to the programmatic path and adds a fast pre-gate for agent concurrency.

**Two-phase enforcement (authorize → capture):**
- **Pre-gate (APISIX + Redis):** a fast counter check rejects keys that are already over budget (`402`) or over rate (`429`) **before** any LLM spend. This is what makes **Redis (gap G1) load-bearing**.
- **Post-consume (API service, Postgres = truth):** after the query, `consumeTokensWithMultiplier(…, api_key_id)` decrements the wallet atomically and writes the `TokenTransaction` ledger; the Redis counter is updated and periodically reconciled (Postgres wins).

**Layered limits:** per-request max → per-key token period budget → per-tenant wallet. **Overshoot** (a single in-flight call can't be aborted) completes, lands in debt, and blocks the **next** call via a **per-key** `payment_required` state. Enforced in **native tokens** (USD is a derived view). One hardening: `consumeTokens` gets a `SELECT … FOR UPDATE` row lock to stay race-safe under concurrent agent traffic.

```mermaid
graph LR
    Req[API query + key] --> PreGate

    subgraph "APISIX pre-gate · Redis counters"
        PreGate[Budget + rate check<br/>key period budget · tenant wallet]
        PreGate -->|"exhausted"| Block402[402 spend cap]
        PreGate -->|"over rate"| Block429[429 rate limit]
    end

    PreGate -->|"within budget"| LLM[Query runs<br/>retrieval + LLM call]
    LLM --> Consume

    subgraph "API service post-consume · Postgres = truth"
        Consume[consumeTokensWithMultiplier<br/>api_key_id · ModelPricing multiplier<br/>SELECT FOR UPDATE] --> Ledger[TokenTransaction ledger<br/>decrement wallet]
        Ledger -->|"over cap"| PayReq[per-key payment_required<br/>blocks next call]
    end

    Ledger -.->|"reconcile"| PreGate

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    class PreGate,Block402,Block429,Consume,Ledger,PayReq implemented;
```

## MCP Shim — Thin JSON-RPC→REST (implemented)

**Implemented and deployed in M4** (`mcp-shim/` in the `rag-widget` repo; live at `https://llmexpert.io/mcp`). MCP is a **thin, stateless shim** whose tools map 1:1 onto `/v1`, not a full MCP server. T4 extended it from 6 to 13 tools and added keyless, x402-paid calls; it is listed in the MCP Registry as `io.llmexpert/transcription`. It translates an MCP tool call into a REST call, forwarding the **same API key** back through the gateway, so all the `/v1` auth, scopes, rate-limits, and spend-caps apply unchanged.

**Why thin + stateless wins here:** using **stateless Streamable HTTP** (each request independent, no server-managed session, no SSE) means the shim is a plain Deployment with **no session affinity — HPA-friendly**, which avoids the conflict between a stateful MCP server and autoscaling. Tools only; `resources`/`prompts`/`sampling`/subscriptions and MCP-native OAuth are reserved. **Promote to a full (stateful) MCP server** only when those are actually needed.

**Tool → endpoint mapping:**
- `query_channel` → `POST /v1/query` (scope: `query`)
- `list_channels` → `GET /v1/channels` (scope: `read`)
- `list_sources` → `GET /v1/channels/{id}/sources` (scope: `read`)
- `get_source` → `GET /v1/sources/{id}` (scope: `read`)
- `add_source` → `POST /v1/channels/{id}/sources` (scope: `write`)
- `get_usage` → `GET /v1/usage` (scope: `read`)

```mermaid
graph LR
    Agent[AI Agent<br/>MCP client] -->|"JSON-RPC · Streamable HTTP<br/>Authorization: Bearer key"| Ingress[NGINX Ingress]
    Ingress -->|"/mcp"| GW["APISIX /mcp route<br/>routing · request-id · coarse per-IP<br/>(no per-key auth here)"]
    GW --> Shim

    subgraph "MCP Shim · thin · stateless · HPA"
        Shim[Map MCP tool call to /v1 REST<br/>forward key as X-API-Key]
    end

    Shim -->|"/v1 back through the gateway"| GWv1[APISIX /v1 route<br/>forward-auth · scope · rate-limit · spend]
    GWv1 --> API[API Service]

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    class GW,Shim,GWv1,API implemented;
```

## Programmatic Access Layer — Components (partly implemented)

**Status:** the **API-key** auth path, the **MCP** client path (via the shim), the **gateway**, and the `/v1` **backend** are shipped. **SDKs, the CLI, and Auth0 M2M** are still deferred (drawn dashed). A third class of client for the platform, alongside the browser app and the embedded widget. Where those are **human, interactive** clients (a person clicking through Auth0's PKCE login), this layer is for **machine, non-interactive** access — API requests issued from code blocks, scripts, CI pipelines, and autonomous agents.

The defining difference is **authentication**: these clients can't complete an interactive redirect flow, so they authenticate with **API keys** or an **OAuth2 client-credentials grant (Auth0 M2M)**. That, in turn, means the API service grows a key/token validation path plus **per-key rate limiting and usage metering** — which doubles as the foundation for API-tier billing.

**Why it's a value-add:**
- **MCP Server** exposes each channel's knowledge base as tools any AI agent can call — "make your YouTube library queryable by Claude or a custom agent."
- **SDKs + CLI** make the platform embeddable in customers' own backends, notebooks, and automations.
- **Metered API keys** open a usage-based / developer-tier revenue stream on top of the existing seat model.
- **Headless ingestion** lets partners register channels and pull answers without ever touching the dashboard.

```mermaid
graph TB
    subgraph "Programmatic Clients"
        Code[Code Blocks<br/>Notebooks / Scripts]
        SDK[Official SDKs<br/>Python · TypeScript]
        CLI[llmexpert CLI]
        MCP[MCP Client / Agents]
        Agents[Autonomous Agents<br/>Claude / LangChain / custom]
    end

    subgraph "Non-Interactive Auth"
        APIKey[API Keys]
        M2M[OAuth2 Client Credentials<br/>Auth0 M2M]
    end

    subgraph "Backend"
        Ingress[NGINX Ingress]
        GW[APISIX Gateway<br/>key auth · scope · rate-limit · spend]
        API[API Service<br/>business logic + channel authz + metering]
    end

    Code --> SDK
    Agents --> MCP
    Agents --> SDK
    SDK --> APIKey
    CLI --> APIKey
    Code --> APIKey
    MCP --> APIKey

    APIKey --> Ingress
    M2M -.-> Ingress
    Ingress --> GW --> API

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    classDef proposed stroke:#4a9eff,stroke-width:2px,stroke-dasharray:5 5;
    class MCP,APIKey,Ingress,GW,API implemented;
    class SDK,CLI,M2M proposed;
```

## Programmatic Access Layer — Agent Query Flow (implemented)

**As-built (M1–M4).** End-to-end path for an agent (or any code client) asking a question through MCP/REST, reusing the existing Chat Copilot + Qdrant retrieval backend. Compare with the browser-based **Chat Query Flow** above — the difference is purely at the edge: a long-lived API key verified by the gateway's **forward-auth** instead of a session bearer token, and usage metered per key. (An MCP tool call takes the same path, with the shim forwarding the key into `POST /v1/query`.)

```mermaid
sequenceDiagram
    participant Dev as Developer / Agent
    participant Client as MCP client / raw REST
    participant GW as APISIX Gateway
    participant API as API Service
    participant Chat as Chat Copilot
    participant Qdrant

    Note over Dev,GW: One-time — provision a programmatic API key
    Dev->>Client: query(channel, "question")
    Client->>GW: POST /v1/query<br/>X-API-Key: llm_live_...
    GW->>API: forward-auth — verify key · scope · rate · spend pre-gate
    API->>GW: 204 + X-LLM-* principal (or 401/402/403/429)
    GW->>API: proxy query with trusted principal headers
    API->>API: channel authz + meter usage (token ledger)
    API->>Chat: forward query
    Chat->>Qdrant: vector search
    Qdrant->>Chat: relevant chunks
    Chat->>API: generated answer
    API->>GW: JSON response + usage
    GW->>Client: response + X-Request-Id
    Client->>Dev: structured result
```

## API Gateway — Programmatic Edge (implemented as APISIX)

**Status:** built in M3 as self-hosted APISIX. The reasoning below is the original build-vs-buy rationale, kept as the decision record. What's live today: key auth (forward-auth), scope, rate-limit, spend pre-gate, `/mcp` routing, request-id, and CORS. Still deferred (dashed): request **schema validation/normalization** and **`/v2` versioning** (only `/v1` exists).

**The question:** as the programmatic layer grows many distinct client shapes (SDK, CLI, raw REST, MCP agents), should each be resolved at the NGINX ingress, or behind a dedicated gateway?

**Recommendation:** separate the two edges. Keep the **ingress as the *network* edge** (TLS, host/path routing) — dumb and stable. Introduce an **API Gateway as the *programmatic* edge** that owns everything client-shaped: key/M2M auth, per-key quota + metering, schema validation, request normalization (**N client shapes → 1 internal contract**), versioning, and MCP protocol adaptation. This keeps the API service focused on business logic instead of accreting edge concerns, and gives one testable, versioned place for developer-facing behavior.

**When it pays off:** once the programmatic layer is an external product surface — third-party developers, metered API billing, or MCP. Until then (first-party, low volume), the same responsibilities can live as middleware inside the API service; don't build the gateway prematurely.

**Build vs. buy:** a managed gateway (Kong, Tyk, Apigee, Gloo/Ambassador) gives keys, quotas, and rate limits as config — good for the generic REST concerns. MCP is the special case: its JSON-RPC / SSE shape usually warrants a **thin custom adapter** in front, translating to the internal REST contract. **Anti-pattern to avoid:** letting the gateway absorb domain logic — it normalizes and meters, the API service decides.

**Topology note:** the gateway sits *behind* the ingress (ingress routes `/v1` and `/mcp` to it), so nothing about the existing browser/session path changes. A later consolidation option is to promote the gateway to *be* the ingress controller for the API subdomain — one deployment instead of two — but that's an optimization, not a prerequisite.

```mermaid
graph TB
    subgraph "Human Clients"
        Human[Web Browser · Embedded Widget]
    end
    subgraph "Programmatic Clients"
        ProgREST[SDK · CLI · Code<br/>REST]
        ProgMCP[MCP Client / Agents<br/>JSON-RPC · SSE]
    end

    Ingress[NGINX Ingress<br/>TLS · host/path routing]

    subgraph "API Gateway (APISIX) — programmatic edge"
        GMCP[MCP Shim<br/>thin · stateless · JSON-RPC to REST]
        GAuth[Key Auth + Scopes<br/>forward-auth · M2M deferred]
        GQuota[Rate Limit + Spend Pre-gate]
        GValid[Validate + Normalize<br/>N shapes to 1 contract]
        GVer[Versioning /v1 /v2]
        GMeter[Usage Metering]
    end

    subgraph "Backend"
        API[API Service<br/>business logic only]
        Chat[Chat Copilot]
    end

    Human --> Ingress
    ProgREST --> Ingress
    ProgMCP --> Ingress
    Ingress -->|"session /api"| API
    Ingress -->|"/v1 REST"| GAuth
    Ingress -->|"/mcp"| GMCP
    GMCP --> GAuth
    GAuth --> GQuota --> GValid --> GVer --> GMeter --> API
    API --> Chat

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    classDef proposed stroke:#4a9eff,stroke-width:2px,stroke-dasharray:5 5;
    class GMCP,GAuth,GQuota,GMeter implemented;
    class GValid,GVer proposed;
```

## API Gateway — Where Responsibilities Live (implemented as APISIX)

**Status:** the three-edge split is live. Key auth + scopes, per-key quota + metering, and the MCP adapter are built (green); schema validation, shape normalization, and multi-version routing remain deferred (dashed). A programmatic request flows left to right through three edges, each with a single concern — this is what makes the ingress "too many jobs" problem go away.

```mermaid
graph LR
    Req[Programmatic<br/>request]

    subgraph "Network edge — NGINX Ingress"
        I1[TLS termination]
        I2[Host / path routing]
        I3[Coarse IP rate limit]
    end

    subgraph "Programmatic edge — API Gateway (APISIX)"
        G1[Key auth + scopes<br/>forward-auth]
        G2[Per-key rate-limit + spend + metering]
        G3[Schema validation]
        G4[Shape normalization]
        G5[API versioning /v1 /v2]
        G6[MCP protocol adapter]
    end

    subgraph "Business edge — API Service"
        A1[Domain logic]
        A2[Orchestration<br/>Chat · Qdrant · Pub/Sub]
        A3[Persistence]
    end

    Req --> I1
    I2 --> G1
    G6 --> A1

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    classDef proposed stroke:#4a9eff,stroke-width:2px,stroke-dasharray:5 5;
    class G1,G2,G6 implemented;
    class G3,G4,G5 proposed;
```

## API Gateway — Deployment Options (Option A implemented)

**Status:** **Option A (in-cluster, self-hosted APISIX) is built and running** on Vultr. Option B (a managed edge — Cloud LB + Cloud Armor in front) remains a future step for public launch.

**Does the gateway have to live in the cluster?** No — but co-locating it is the right default for now. NGINX being in-cluster doesn't *force* the gateway there; they're different edges. The tradeoff:

- **Option A — In-cluster, self-hosted APISIX (chosen).** One internal hop from the API service, fits the existing GitOps/k8s ops model, and keeps **MCP streaming (SSE / long-lived JSON-RPC) under your control**. Portable, no lock-in. You own upgrades/HA/scaling, plus an **etcd** StatefulSet for APISIX config.
- **Option B — GCP-managed edge.** **Cloud Load Balancing + Cloud Armor** in front of the cluster add global anycast, DDoS, and WAF *before* traffic reaches the cluster. **Google Cloud API Gateway** (managed Envoy) is cheap for stateless REST + keys but weak on streaming — a poor fit for MCP. **Apigee** adds monetization + a developer portal, but is heavy and likely premature.

**Recommended path is layered, not either/or:** run the gateway in-cluster now; when the programmatic surface goes public, add Cloud LB + Cloud Armor *in front* for DDoS/WAF without pulling the gateway logic out of the cluster. Even under Option B, keep the **MCP adapter as a service you control** — don't force long-lived MCP connections through a stateless managed REST gateway.

```mermaid
graph TB
    Clients[Programmatic Clients<br/>SDK · CLI · MCP · Code]

    subgraph "Option A — In-cluster (recommended now)"
        direction TB
        A_Ingress[NGINX Ingress]
        A_GW[APISIX Gateway data plane<br/>Deployment + HPA<br/>+ etcd config store]
        A_API[API Service]
        A_Ingress -->|"/v1 · /mcp"| A_GW --> A_API
        A_Ingress -->|session /api| A_API
    end

    subgraph "Option B — Managed edge in front (when public)"
        direction TB
        B_Armor[Cloud Load Balancing<br/>+ Cloud Armor<br/>global · DDoS · WAF]
        B_MGW[Google Cloud API Gateway<br/>stateless REST + keys]
        B_Ingress[NGINX Ingress]
        B_MCP[MCP Shim<br/>thin · stateless · self-controlled]
        B_API[API Service]
        B_Armor -->|REST| B_MGW --> B_Ingress --> B_API
        B_Armor -->|MCP / SSE| B_MCP --> B_Ingress
    end

    Clients --> A_Ingress
    Clients --> B_Armor

    classDef implemented stroke:#2f9e44,stroke-width:2px,color:#2b8a3e;
    classDef proposed stroke:#4a9eff,stroke-width:2px,stroke-dasharray:5 5;
    class A_GW implemented;
    class B_Armor,B_MGW,B_MCP proposed;
```

---

These diagrams can be rendered in any Markdown viewer that supports Mermaid (GitHub, GitLab, many documentation tools). They provide a comprehensive visual understanding of the LLMExpert.io architecture.