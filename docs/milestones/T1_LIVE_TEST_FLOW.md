# T1 live test — what the 11 checks exercised

Run 2026-10-17 against `release/t1` @ `0863726` on the k3s node (see `T1_BASELINE.md` §16 for the
evidence table). Every box below is a real component that handled traffic during the test; the
numbers in brackets are the checklist items that hit it.

## 1. Components touched

```mermaid
flowchart LR
  subgraph Client
    CURL["curl with X-API-Key<br/>[2-10]"]
    BROWSER["Owner's browser<br/>/settings/account [1, 11]"]
  end

  subgraph Edge["Edge (k3s)"]
    ING["ingress-nginx<br/>/v1 prefix"]
    APISIX["APISIX<br/>forward-auth on every /v1 call"]
  end

  subgraph API["api-service pod (new image)"]
    FA["GET /v1/authenticate<br/>key hash, coarse scope,<br/>rate limit, spend pre-gate"]
    RT["/v1 routes<br/>quote, transcribe, jobs,<br/>collections/:id/query, usage,<br/>channels, query"]
    IJS["ingestJobService<br/>expand, quote, accept,<br/>onVideoTerminal"]
    PRC["pricingService<br/>0.10/min std, 0.05 query"]
    TTS["tokenTrackingService<br/>debitUsd, refund,<br/>consumeTokensWithMultiplier"]
    VPS["videoProcStatusSubscriber"]
    TMS["transcriptMemoryService<br/>memory import"]
    VQS["v1QueryService<br/>flat fee vs token metering"]
    DASH["Dashboard SPA<br/>DeveloperApiKeys.tsx"]
    MIG["run-migrations init container<br/>015, 016"]
  end

  subgraph State
    PG[("Postgres youtube_rag<br/>users, channels(kind),<br/>ingest_jobs, videos,<br/>token_transactions,<br/>programmatic_api_keys + audit")]
    RD[("Redis<br/>v1:rl, v1:spend,<br/>v1:quote, v1:idem")]
    QD[("Qdrant<br/>cc-{user}-{ctx}-{type}")]
  end

  subgraph Workers
    PS{{"GCP Pub/Sub<br/>video-processing + status"}}
    TR["youtube-video-transcriptor<br/>yt-dlp via Webshare proxy"]
    CC["chat-copilot-webapi<br/>memory import + RAG answer"]
    YT(("YouTube"))
    OAI(("OpenAI"))
  end

  CURL --> ING --> APISIX
  APISIX -. "forward-auth" .-> FA
  APISIX --> RT
  FA --> RD
  FA --> PG
  RT --> IJS
  RT --> VQS
  IJS --> PRC
  IJS --> TTS
  IJS --> RD
  IJS --> PG
  IJS -- "expand @handle, metadata" --> YT
  IJS -- "publish per video" --> PS
  PS --> TR
  TR --> YT
  TR -- "status started/completed/failed" --> PS
  PS --> VPS
  VPS --> TMS
  TMS --> CC --> QD
  TMS --> IJS
  VQS --> CC
  CC --> OAI
  VQS --> TTS
  TTS --> PG
  BROWSER --> ING --> DASH
  DASH --> PG
  MIG --> PG
```

## 2. Quote, transcribe, replay, completion (checks 2, 3, 4, 5, 9)

```mermaid
sequenceDiagram
  autonumber
  participant C as curl
  participant AX as APISIX
  participant FA as forward-auth
  participant R as /v1 routes
  participant J as ingestJobService
  participant RD as Redis
  participant PG as Postgres
  participant YT as YouTube
  participant PS as Pub/Sub
  participant TR as transcriptor
  participant VPS as status subscriber
  participant CC as chat-copilot / Qdrant

  Note over C,PG: Check 2 — quote is free and exact
  C->>AX: POST /v1/quote {url, channel_url, max_videos_per_channel 3}
  AX->>FA: GET /v1/authenticate (X-Forwarded-Uri)
  FA->>PG: key by key_id, sha256(secret) match, scope read
  FA->>RD: INCR v1:rl window
  FA-->>AX: 204 + X-LLM-* principal
  AX->>R: forward
  R->>J: quote()
  J->>YT: resolve video + expand @Google (max 3)
  J->>PG: dedupe against existing videos
  J->>J: minutes = ceil(duration/60) per video, x 0.10
  J->>RD: SET v1:quote:{key}:{quote_id} (price list, 900 s)
  R-->>C: 200 quote_id, billed_minutes 17, price_usd 1.70
  Note right of PG: wallet unchanged (30017)

  Note over C,CC: Check 3 — transcribe, debit equals quote
  C->>AX: POST /v1/transcribe {…, quote_id} + Idempotency-Key
  AX->>FA: authenticate (scope write, spend pre-gate)
  FA->>RD: GET v1:spend:{key}:{period}
  FA-->>AX: 204
  AX->>R: forward (v1Idempotency, v1EdgeSpendPreGate)
  R->>RD: GET v1:idem:{key}:{hash} — miss
  R->>J: accept(quote_id)
  J->>RD: GET cached quote — charge the cached price, not a re-quote
  J->>PG: BEGIN
  J->>PG: INSERT channels (kind=collection)
  J->>PG: INSERT ingest_jobs (status processing, price 1 700 000 micros)
  J->>PG: INSERT videos x4 (status active)
  J->>PG: debitUsd: UPDATE users trial_tokens -5380, INSERT token_transactions ingest (job, key)
  J->>PG: COMMIT
  J->>RD: INCRBY v1:spend (ingest counts toward key period)
  J->>PS: publish video-processing x4
  R->>RD: SET v1:idem (202 body)
  R-->>C: 202 job_id, collection_id, status processing
  Note right of PG: wallet 30017 → 24637 = ceil(1 700 000 / 316)

  Note over C,RD: Check 4 — idempotent replay
  C->>AX: same POST, same Idempotency-Key
  AX->>FA: authenticate
  AX->>R: forward
  R->>RD: GET v1:idem — hit
  R-->>C: 202 same job_id/collection_id, X-Idempotency-Replayed: true
  Note right of PG: still 1 job, 1 collection, 1 debit

  Note over PS,CC: Check 5 — completes only when queryable
  loop each of 4 videos
    PS->>TR: video-processing message
    TR->>YT: yt-dlp download via Webshare proxy
    TR->>TR: transcribe (standard)
    TR->>PS: status completed (transcript)
    PS->>VPS: status message
    VPS->>CC: transcriptMemoryService import → Qdrant cc-{user}-{collection}
    CC-->>VPS: imported
    VPS->>PG: videos.status completed
    VPS->>J: onVideoTerminal(video, completed)
    J->>PG: videos_completed++ ; status stays processing until all terminal
  end
  J->>PG: UPDATE ingest_jobs SET status completed WHERE status <> 'completed'
  C->>R: GET /v1/jobs/{id} (free, scope read)
  R-->>C: processing (1/4 … 3/4) … completed 4/4, credited_usd 0.00

  Note over C,PG: Check 9 — usage reconciles
  C->>R: GET /v1/usage
  R->>PG: sum token_transactions by key, ingest_jobs by key
  R-->>C: ingest {jobs 2, billed_minutes 21, price 2.10, credited 0.00}, tokens_consumed 16685
```

## 3. Failed video credits back (check 7)

```mermaid
sequenceDiagram
  autonumber
  participant C as curl (owner's dashboard key)
  participant R as /v1 routes
  participant J as ingestJobService
  participant T as tokenTrackingService
  participant PG as Postgres
  participant PS as Pub/Sub
  participant TR as transcriptor
  participant YT as YouTube
  participant VPS as status subscriber

  C->>R: POST /v1/transcribe {url: age-gated Tq92D6wQ1mg, quote_id}
  R->>J: accept()
  J->>T: debitUsd 200 000 micros
  T->>PG: users.trial_tokens_remaining -633 ; token_transactions ingest -633
  J->>PS: publish video-processing
  R-->>C: 202 job processing, price_usd 0.20
  PS->>TR: message
  TR->>YT: yt-dlp download
  YT-->>TR: "Sign in to confirm your age"
  TR->>PS: status failed + error (6 s after accept)
  PS->>VPS: status message
  VPS->>PG: videos.processing_stage error, processing_error text
  VPS->>J: onVideoTerminal(video, failed, error)
  J->>J: refund share for this video = min(line price, remaining debit)
  J->>T: refund 200 000 micros
  T->>PG: token_transactions refund +633 (ingest-refund:…) ; users.token_balance +633
  J->>PG: ingest_jobs credited_usd_micros 200 000, videos_failed 1, status failed, error
  C->>R: GET /v1/jobs/{id}
  R-->>C: failed, credited_usd 0.20, error text
  C->>R: GET /v1/usage
  R-->>C: ingest price 0.20 / credited 0.20, tokens_consumed 0
  Note over T,PG: Observed: debit left trial tokens, refund landed in paid balance (accepted trial→paid parity limitation)
```

## 4. Collection query with flat fee vs legacy channel query (checks 6, 10)

```mermaid
sequenceDiagram
  autonumber
  participant C as curl
  participant FA as forward-auth
  participant R as /v1 routes
  participant Q as v1QueryService
  participant CC as chat-copilot
  participant OAI as OpenAI
  participant T as tokenTrackingService
  participant PG as Postgres

  Note over C,PG: Check 6 — collection query, $0.05 flat
  C->>FA: POST /v1/collections/{id}/query (scope query, spend pre-gate)
  FA-->>R: 204
  R->>Q: query(billing = flat)
  Q->>PG: channel kind=collection, owner matches principal
  Q->>CC: RAG answer over cc-{user}-{collection}-… (Me at the zoo + Google videos)
  CC->>OAI: completion
  CC-->>Q: answer, sources (empty — pre-existing, same on legacy path)
  Q->>T: debitUsd 50 000 micros as consumption
  T->>PG: token_transactions consumption -159, no model_id / multiplier
  R-->>C: 200 answer, citations [], usage {fee_usd "0.05", cost_usd 0.05}

  Note over C,PG: Check 10 — legacy channel query unchanged
  C->>FA: POST /v1/query {channel_id cc29b8c3}
  FA-->>R: 204
  R->>Q: query(billing = tokens)
  Q->>CC: RAG answer over the channel collection
  CC-->>Q: answer, usage 1976 tokens
  Q->>T: consumeTokensWithMultiplier(1976, openai-gpt4o)
  T->>PG: token_transactions consumption -9880 (x5 multiplier)
  R-->>C: 200 usage {cost_usd 3.122}
  C->>R: GET /v1/channels
  R->>PG: channels WHERE kind = 'channel'
  R-->>C: 2 channels, no collections
```

## 5. 402 at the edge with no side effects (check 8)

```mermaid
sequenceDiagram
  autonumber
  participant C as curl (t1-budget key, period budget 10 tokens)
  participant AX as APISIX
  participant FA as forward-auth
  participant R as /v1/transcribe
  participant J as ingestJobService
  participant RD as Redis
  participant PG as Postgres

  C->>AX: POST /v1/transcribe {url}
  AX->>FA: authenticate
  FA->>RD: v1:spend for the key — coarse gate passes (nothing spent yet)
  FA-->>AX: 204
  AX->>R: forward
  R->>J: quote inline (no quote_id) → 317 tokens
  J->>PG: checkIngestBudget: 317 > 10 remaining
  R-->>C: 402 application/problem+json spend-cap-exceeded + price_usd, price_usd_micros, billed_minutes
  Note over PG: counts before = after: channels 6, ingest_jobs 1, token_transactions 21, wallet 24637
```

## 6. Dashboard key mint (checks 1, 11)

```mermaid
sequenceDiagram
  autonumber
  participant B as Owner's browser
  participant SPA as Dashboard SPA (DeveloperApiKeys.tsx)
  participant API as api-service (session auth)
  participant K as programmaticApiKeyService
  participant PG as Postgres
  participant FA as forward-auth (later)

  B->>SPA: /settings/account → Developer API keys → Create Developer Key
  SPA->>API: POST create key {name test-001, scopes query/read/write, all collections}
  API->>K: generate llm_live_{key_id 16 hex}_{secret 64 hex}
  K->>PG: INSERT programmatic_api_keys (secret_hash = sha256(secret), key_prefix, all_channels true)
  K->>PG: INSERT programmatic_api_key_audit (issue)
  API-->>SPA: plaintext once
  SPA-->>B: "Developer Key Created" panel, Done
  B->>FA: GET /v1/usage with the new key
  FA->>PG: hash match, active
  FA-->>B: 200
  Note over B: console clean; key later used for check 7, then to be revoked
```

## 7. What was *not* on the path

Not exercised by this run: whisper quality (only `standard`), `POST /v1/collections` and
`/collections/{id}/sources` (transcribe creates the collection itself), x402, MCP, and a `partial`
job (every job was all-success or all-fail). Deploy-side: no APISIX, ingress or transcriptor change
shipped; the init container ran 015/016 once and reported "up to date" on the next restart.
