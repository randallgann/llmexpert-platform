# 02. An MCP tool call becomes a metered query

*For a developer who has read [the tour](./00-tour.md) and [walkthrough 01](./01-url-to-answer.md). This is the tour's §2.3 at full
depth: how an AI agent's tool call becomes one `/v1` request, how that request is authenticated, rate-limited and priced, and how the
same call is answered to a caller with no account at all.* Pinned head: rag-widget
[`c3cbbbd`](https://github.com/randallgann/rag-widget/tree/c3cbbbddfa827ad1d234d6053c4181797d315506) (shim, gateway routes, API); the
`/v1` contract is [`openapi/openapi-v1.yaml`](../../openapi/openapi-v1.yaml) in this repo. Everything below was read on 2026-12-11,
and the live checks in §6 were run that day without paying anything.

```mermaid
%% Source: docs/learn/diagrams/02-mcp-call-to-metered-query.mmd
sequenceDiagram
    autonumber
    participant A as MCP client (agent)
    participant GW as apisix-gateway (behind ingress-nginx)
    participant S as mcp-shim
    participant API as api-service (/v1)
    participant R as Redis
    participant PG as PostgreSQL
    participant F as x402 facilitator (Base)
    participant CC as chat-copilot + Qdrant

    A->>GW: POST /mcp tools/call search_talks (Authorization Bearer llm_live_... or none)
    GW->>GW: route by bearer, 1200/min keyed or 60/min keyless per address, real-ip
    GW->>S: proxy
    S->>GW: POST /v1/search/talks, X-API-Key from the bearer, X-Forwarded-For kept
    alt keyed
        GW->>API: forward-auth GET /internal/v1/authenticate
        API->>PG: key by id, sha256 secret compared in constant time
        API->>R: v1:rl window, v1:spendusd pre-gate, free unit left?
        API-->>GW: 204 + X-LLM-* headers (a 401, 402, 403 or 429 is relayed to the client and no query runs)
        GW->>API: POST /v1/search/talks + X-Gateway-Secret + X-LLM-*
        Note over API,PG: payer for this answer is the key owner, $0.02 under the owner row lock, or a free unit
    else keyless, a free unit left
        GW->>API: x402 route, 10/min per address, X-LLM-Auth-Mode x402, no forward-auth
        API->>R: consume one unit (3 per address, 500 global, per day)
        Note over API,R: payer for this answer is nobody, the unit was spent up front
    else keyless, no free unit, no PAYMENT-SIGNATURE
        GW->>API: x402 route
        API-->>S: 402 PAYMENT-REQUIRED, price discovery, no query runs
        S-->>A: isError result with the x402 document as structuredContent, this attempt ends here
        A->>A: sign a USDC transfer authorization for the amount (not done in this walkthrough)
        A->>GW: new tools/call with _meta x402/payment, the shim sends it as PAYMENT-SIGNATURE
        GW->>API: x402 route
        API->>F: verify the payment
        API->>PG: nonce row written as verified, claimed before settle
        API->>F: settle, USDC moves on Base
        API->>PG: verified to settled plus a credit to the payer's shadow wallet, one transaction
        Note over API,PG: payer for this answer is the shadow wallet just credited
    end
    API->>API: prepare, authorize, resolve filters to video ids
    API->>CC: POST chats/{id}/messages + contentIds
    CC-->>API: answer + citations
    API->>PG: the debit named above, then a collection_query_events row
    API-->>S: 200 {answer, citations, matched, session_id, usage}
    S-->>A: tool result (text + structuredContent)
```

## 1. The tool call

An agent is configured with the server `https://llmexpert.io/mcp` and, if it has one, `Authorization: Bearer llm_live_…`. It lists
tools and calls `search_talks` with a question and an optional conference slug.

The server behind that URL is **mcp-shim** ([`rag-widget/mcp-shim`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/README.md)), version 0.3.0. Its design rule from M4 is
one sentence: *the shim is just another `/v1` client*. It holds no database, no Redis, no keys and no pricing. Fourteen tools are declared
in one table ([`tools.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/tools.ts#L115)), each naming the `/v1` method and path it maps to and a zod input schema that
mirrors the OpenAPI body; `search_talks` ([line 417](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/tools.ts#L417)) becomes `POST /v1/search/talks` with `question`
and a `filters` object built from `conference`, `year` and `speaker` ([line 439](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/tools.ts#L439)). The conference slugs
are listed in the description, not enforced as an enum, so `/v1` stays the only validator and an unknown slug is its 400, not the shim's.

The fourteen, as `tools/list` returns them today (live check 2026-12-13; the same table is in
[`mcp-shim/README.md`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/README.md)):

| MCP tool | `/v1` request | Scope | Price (default) |
|---|---|---|---|
| `query_channel` | `POST /v1/query` | `query` | $0.02 flat per call |
| `list_channels` | `GET /v1/channels` | `read` | free |
| `list_sources` | `GET /v1/channels/{id}/sources` | `read` | free |
| `get_source` | `GET /v1/sources/{id}` | `read` | free |
| `add_source` | `POST /v1/channels/{id}/sources` | `write` | ingest rate, $0.01/min, 1-minute minimum per video |
| `get_usage` | `GET /v1/usage` | `read` | free |
| `quote` | `POST /v1/quote` | `read` | free |
| `transcribe` | `POST /v1/transcribe` | `write` | $0.01/min standard, $0.03/min whisper, 1-minute minimum |
| `create_collection` | `POST /v1/collections` | `write` | free |
| `add_sources` | `POST /v1/collections/{id}/sources` | `write` | as `transcribe`; videos already in the collection are free |
| `get_status` | `GET /v1/jobs/{id}` | `read` | free |
| `get_transcript` | `GET /v1/videos/{youtubeId}/transcript` | `read` | free |
| `query_collection` | `POST /v1/collections/{id}/query` | `query` | $0.02 flat per call |
| `search_talks` | `POST /v1/search/talks` | `query` | $0.02 flat per call, or the daily free allowance |

The first six are the channel (widget) tools from the original shim; the last eight were added for the transcription API and the
Talks collection. Without a key, `transcribe`, `query_collection` and `search_talks` are payable in USDC via x402 (§4); everything
else needs a key.

Registration is a loop over that table ([`mcpServer.ts:62`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/mcpServer.ts#L62)); each handler makes exactly one `/v1`
request ([line 89](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/mcpServer.ts#L89)). The credential is taken from the MCP request's `Authorization` header and
classified by prefix only ([`extractCredential`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/httpServer.ts#L29)): `ct_…` is a collection token and stays a bearer,
anything else is an API key and is re-sent as `X-API-Key` ([`v1Client.ts:106`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/v1Client.ts#L106)). The shim never
inspects or logs the value. It calls `V1_BASE_URL` = `http://apisix-gateway-svc:9080/v1` ([`config.ts:41`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/config.ts#L41),
set in [`mcp-shim.yml:38`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/mcp-shim.yml#L38)), so the call goes *back through the gateway* and every control runs
once, on that hop, with the client's `X-Forwarded-For` preserved ([line 111](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/v1Client.ts#L111)).

Why stateless: the transport is Streamable HTTP with `sessionIdGenerator: undefined` and JSON responses
([`httpServer.ts:83-84`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/httpServer.ts#L83-L84)), a fresh `McpServer` per request, no SSE stream, so `GET` and `DELETE /mcp`
are 405 and the deployment needs no affinity or session store. The `/v1` answer comes back as text plus `structuredContent`; a `/v1`
problem+json error keeps its status and detail as a tool error ([`result.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/result.ts#L2)). ISSUE_24 reworded those
errors for an MCP caller, who never sends `X-API-Key` and should be told to send `Authorization: Bearer` instead
([`result.ts:129`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/result.ts#L129)).

## 2. The gateway

The ingress sends `/v1` and `/mcp` to APISIX ([`ingress-prod.yaml:101`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L101),
[line 111](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/ingress-prod.yaml#L111)). APISIX's routes are six JSON files in git
([`kubernetes/base/apisix/routes`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json)), converged into etcd by
[`apply-config.sh`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/apply-config.sh#L2), which `PUT`s every object under a fixed id so re-running it makes etcd
equal to git. In the cluster that script is the `apisix-configure` Job ([`apisix.yml`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix.yml#L136)); Jobs are
immutable, so a route change ships as delete-Job, re-apply. Nobody edits etcd by hand.

**Why forward-auth, not APISIX key-auth** (M3). The keys are dynamic rows in PostgreSQL, scoped per key to channels and actions; APISIX
consumers cannot model that. So [`v1-api.json`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json#L24) calls `GET /internal/v1/authenticate`
on api-service before proxying, passing only `X-API-Key`, the gateway secret and the request id ([line 26](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json#L26)).
A 204 comes back with `X-LLM-*` principal headers that APISIX copies upstream ([lines 27–35](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json#L27-L35));
a 401, 402, 403 or 429 is relayed to the client as the app wrote it. `proxy-rewrite` injects `X-Gateway-Secret` and strips any `X-LLM-*`
a client tried to send ([lines 7–20](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json#L7-L20)). The app honours the headers only with that
secret ([`verifyGatewaySecret`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/v1GatewayTrust.ts#L56)), and NetworkPolicies let only the gateway reach `/v1`.

**Where the limits live.** Three layers, from the outside in:

| Layer | What | Where |
|---|---|---|
| Gateway backstop | `/v1` keyed 600/min per key; `/mcp` with a bearer 1200/min per address, keyless 60/min; x402 pay routes 10/min per address | [`v1-api.json:40`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-api.json#L40), [`mcp-shim-keyed.json:15`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/mcp-shim-keyed.json#L15), [`v1-x402-pay.json:54`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-x402-pay.json#L54) |
| Per-key rate window | the key's `rate_limit_per_minute` (default 60), a Redis fixed window `v1:rl:<keyId>:<window>` | [`rateLimit.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/rateLimit.ts#L6), consumed in forward-auth ([line 112](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/v1/v1ForwardAuthController.ts#L112)) |
| Spend pre-gate | balance, debt flag and per-key cap checked against a Redis counter before any model call | [`costGovernance.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/costGovernance.ts#L59), [`v1SpendPreGate.ts:26`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/v1SpendPreGate.ts#L26) |

The `/mcp` routes deliberately carry no forward-auth and no per-key limit: the shim's own `/v1` call would be counted twice (T4 R4).

**The 429 story (ISSUE_4).** APISIX's `limit-count` answered 429 with `{"error_msg": …}` and no `Retry-After`, on every route. The fix
adds a `response-rewrite` on `status == 429` with `Retry-After: 60` and a proper body: problem+json on the x402 routes, a JSON-RPC error on
the `/mcp` routes ([`mcp-shim-keyed.json:29`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/mcp-shim-keyed.json#L29)). The packet's erratum is the
lesson: the same rewrite on `v1-api.json` would also have rewritten the app's own per-key 429 relayed through forward-auth, replacing a
precise message with a generic one, so that route was left alone and its 600/min backstop still answers in the old envelope.

## 3. The key

A key is minted from the dashboard (`POST /api/keys`, [`programmaticKeyRoutes.ts:20`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/programmaticKeyRoutes.ts#L20))
by [`programmaticApiKeyService.createKey`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/programmaticApiKeyService.ts#L98). The format is
`llm_live_<16 hex key id>_<64 hex secret>` ([lines 14–16](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/programmaticApiKeyService.ts#L14-L16)):
the id is public and indexes the row, the secret is 256 bits of entropy and is stored as a single SHA-256
([line 79](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/programmaticApiKeyService.ts#L79)), not bcrypt, because a high-entropy secret needs no
slow hash and the lookup must be O(1), not a scan. Verification splits the key, loads the row by id and compares digests in constant time
([`verifyKey`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/programmaticApiKeyService.ts#L225), [line 242](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/programmaticApiKeyService.ts#L242)).
The row ([`init.sql:1010`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L1010)) carries `scopes` (default `query, read`;
[line 1017](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L1017)), `rate_limit_per_minute` ([line 1020](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L1020)), an optional channel
allow-list and `budget_usd_micros_period`, the per-key spend cap. Authorization is three checks in order: scope, then the channel exists for
this owner (404, so foreign ids are indistinguishable from missing ones), then the allow-list
([`authorization.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/authorization.ts#L9)).

**Money.** Every account has one prepaid balance in US dollars, kept as integer micros (`users.balance_usd_micros`, 1 USD = 1,000,000) with a
ledger row per movement ([`tokenTrackingService.ts:9-16`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/billing/tokenTrackingService.ts#L9-L16)). That is ISSUE_34's
decision: before it, customers bought "tokens" on the billing page while the MCP tools quoted dollars, and the conversion (316 micros per
token) rounded against them. ISSUE_16 set the prices a day after launch, when an agent was quoted $4.00 for one 40-minute talk:
[`DEFAULT_PRICING`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/pricing/pricingService.ts#L57) is now $0.01 per billed minute for a standard transcription, $0.03 for
Whisper, and a flat $0.02 per query ([lines 58–61](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/pricing/pricingService.ts#L58-L61)), with the per-token multiplier
removed from queries. ISSUE_15 fixed the one token field that remained for reporting: the chat service had written prompt plus completion
into a single key, so `/v1` reported `input_tokens 0`.

The spend cap is enforced at [`costGovernance.ts:201`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/costGovernance.ts#L201) (`spendCapExceeded`),
behind a Redis counter `v1:spendusd:<keyId>:<yyyymm>` that expires every 900 s and re-seeds from PostgreSQL
([line 46](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/costGovernance.ts#L46), [line 66](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/programmaticApiKey/costGovernance.ts#L66)):
the cache is a pre-gate, the database is the truth. The actual debit for a query is one row-locked transaction
([`v1QueryService.ts:365`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L365)). And every public-collection query, free or paid, keyed or not,
writes one `collection_query_events` row ([`init.sql:1404`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L1404)) with `caller_kind`, `outcome`, `fee_usd_micros`,
an `ip_hash` or `payer_address`, and `source` (`v1` or `web`), through
[`recordPublicQueryEvent`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/publicQueryEvents.ts#L30). Measurement never costs an answer: a failed write is logged, not
thrown.

## 4. The free path and the paid path

**Live as of 2026-12-11, confirmed by the lead from the cluster:** every gate below is enforced. The owner's December decision ([direction §6](../LEARNING_PLATFORM_DIRECTION.md)) makes the platform free, and on 2026-12-11 the owner chose to leave these gates on: they are the live demonstration of the metering and payment code, not a revenue plan. Read this section as what the code does today, and what any later "switch it off" packet would have to touch.

**Free allowances.** Two separate counters in Redis, both per UTC day. The Talks web page gives an anonymous visitor 10 queries per
address and 1,000 globally (`PUBLIC_FREE_QUERIES_WEB_PER_IP_DAY`, `_GLOBAL_DAY`,
[`gcp-config.yaml:67-68`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/gcp-config.yaml#L67-L68)), consumed in
[`publicSearchController.ts:144`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/publicSearchController.ts#L144) and refused with a sign-in prompt, never a payment
document ([line 152](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/publicSearchController.ts#L152)). The API has its own: 20 per keyed account, 3 per keyless
address, 500 globally ([`publicAllowance.ts:35`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/publicAllowance.ts#L35)), keys `v1:free:u|ip|all:` ([lines 9–11](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/publicAllowance.ts#L9-L11)),
consumed atomically by a Lua script ([line 40](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/publicAllowance.ts#L40)) and refunded on a failed query. The
pre-gate skips the balance check when a free unit is ahead ([`v1SpendPreGate.ts:35`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/v1SpendPreGate.ts#L35)), and
the query service consumes it instead of debiting ([`v1QueryService.ts:305`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L305)). The allowance
fails closed: with Redis down there is no free unit, and a keyless caller gets the 402.

**The paid path for a caller with a key** is §3: pre-gate, then a $0.02 debit.

**The paid path with no account** is x402. A keyless `POST` to `/v1/transcribe`, `/v1/collections/{id}/query` or `/v1/search/{slug}`
matches the gateway's pay route ([`v1-x402-pay.json`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-x402-pay.json#L4)), which has no forward-auth,
limits 10/min per address and stamps `X-LLM-Auth-Mode: x402` ([line 39](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/base/apisix/routes/v1-x402-pay.json#L39)). Only
with that header, the gateway secret and `X402_ENABLED=true` does the [`x402Payment`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/x402Payment.ts#L292)
middleware wake up ([lines 16–28](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/x402Payment.ts#L16-L28)); everywhere else it is inert. Then:

1. **402 is price discovery.** With no `PAYMENT-SIGNATURE`, [`sendPaymentRequired`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/x402Payment.ts#L441) answers
   402 whose JSON body *is* the x402 v2 `PaymentRequired` document, also base64-encoded in a `PAYMENT-REQUIRED` header: `accepts[]` with
   `scheme exact`, `network eip155:8453` (Base), the USDC contract as `asset`, `payTo` (the receive-only address, public by design,
   [`gcp-config.yaml:51`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/gcp-config.yaml#L51)), `amount` in USDC atomic units which equal USD micros,
   and `maxTimeoutSeconds 120`. For transcribe the amount is the quote and `extra.quote_id` pins it. A `bazaar` extension describes the
   resource for x402 indexes; it is kept under 3 KiB because header buffers are 16k at both nginx layers (T3 R18).
2. **The client pays by signing.** An x402 client signs a USDC transfer authorization for exactly that amount and retries with
   `PAYMENT-SIGNATURE`. Over MCP the shim translates: the client's `_meta['x402/payment']` becomes the header
   ([`mcpServer.ts:39-44`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/mcpServer.ts#L39-L44)), and a `/v1` 402 whose body is a `PaymentRequired` becomes an `isError`
   result with that object as `structuredContent` ([`result.ts:8-12`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/result.ts#L8-L12)). The shim never verifies or
   settles anything (T4 R1).
3. **Verify, claim, settle, credit.** The app asks the facilitator to verify, with a fresh JWT per call bound to that path
   ([`facilitatorClient.ts:20-22`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/x402/facilitatorClient.ts#L20-L22)); the payer is the recovered address, which gets a
   shadow user. The nonce is written as `verified` *before* settle ([`x402Ledger.ts:63`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/x402/x402Ledger.ts#L63)) and is
   unique per network ([`init.sql` constraint](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L1344)), so one signature is never settled twice; a repeat is 409 with
   the original facts, answered before any facilitator call. Settle moves the USDC on Base; `verified → settled` and the credit to the shadow
   wallet happen in one transaction ([line 68](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/x402/x402Ledger.ts#L68)), then the query or job debits that credit.
4. **Never 402 after settle.** A 402 would make the client sign again, which is a second charge. So a refused settle is 402 only before
   money moved; an *unknown* outcome is 502 with the nonce and tx hash ([`x402Ledger.ts:78`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/x402/x402Ledger.ts#L78)) and
   is reconciled by hand from the chain; a failure after settle is 500 with the money kept as credit (`settled → credited`,
   [line 86](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/x402/x402Ledger.ts#L86)). Every non-402 error is sent without `accepts`, so no client reads it as a new
   price. The state machine is the five statuses in the schema ([`init.sql:1335`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L1335)).

`GET /.well-known/x402` ([`x402WellKnownController.ts:24`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/x402WellKnownController.ts#L24)) lists the three payable
resources, or `[]` when the rail is off.

## 5. The query itself

Past the gate, a keyed and a keyless search run the same code. [`searchService`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/search/searchService.ts#L15) has four
steps: *prepare* (slug 404 or 503, body and filter validation 400, before any 402), *authorize* (a public collection answers anyone, a
private one its owner), *resolve* (the Talks adapter turns `conference`, `year`, `speaker` into video ids), *run*. A filter that matches
nothing answers 200 `{answer: null, citations: [], matched: 0}` with no charge and no free unit consumed
([line 18](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/search/searchService.ts#L18)). *Run* is the same `v1QueryService.query` as walkthrough 01 §5 with
`restrictContentIds`, so retrieval, citations and the `&t=` locator are identical.

What differs for an API caller is the envelope: `answer`, `citations[]`, `matched` (the number of videos the filters selected, `null` with
no filter; [line 41](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/search/searchService.ts#L41)), `session_id` and `usage` with `free: true` when a unit paid, and no
`allowance` field (that belongs to the web page). The contract is [`/search/{slug}`](../../openapi/openapi-v1.yaml#L656) in the OpenAPI
file, with `ApiKeyAuth` and `X402Payment` as its two security schemes ([line 984](../../openapi/openapi-v1.yaml#L984)). Public queries are
single-turn: the `session_id` is returned but a follow-up with it is a new, separately metered query.

## 6. Try it

No key needed for steps 1–3; each `search_talks` call spends one of the three daily keyless units for your address, and step 4 spends
none. Nothing here asks you to pay.

1. **Any MCP client.** Add a remote server at `https://llmexpert.io/mcp` (Streamable HTTP; no auth header). In Claude Desktop or Cursor
   that is a `mcpServers` entry with that `url`; with the inspector, `npx @modelcontextprotocol/inspector` and paste the URL. List tools:
   expect 14, `search_talks` among them. Six descriptions say "Charged" with a rate (`query_channel`, `query_collection`, `search_talks` at $0.02 flat; `transcribe`, `add_source` and `add_sources` per billed minute), four say "Free" (`quote`, `create_collection`, `get_status`, `get_transcript`), and the other four reads say nothing about price. The whole table is [`tools.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/tools.ts#L115); `add_source` is at [line 210](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/mcp-shim/src/tools.ts#L210). Call `search_talks` with `question`
   `How do teams run LLM inference on Kubernetes?`. Expect a result whose text is the `/v1` JSON: `answer`, `citations[]` with
   `locator.url …&t=<s>`, `matched: null`, `session_id`, `usage`.
2. **The same over raw JSON-RPC**, which is what the client did:
   ```bash
   curl -s -X POST https://llmexpert.io/mcp -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
     -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}' | python3 -c 'import json,sys; print([t["name"] for t in json.load(sys.stdin)["result"]["tools"]])'
   ```
   A `GET` on the same URL is 405: stateless, no SSE.
3. **Straight to `/v1`**, no shim:
   ```bash
   curl -s -X POST https://llmexpert.io/v1/search/talks -H 'Content-Type: application/json' \
     -d '{"question":"How do teams run LLM inference on Kubernetes?","filters":{"conference":"kubecon-eu"}}' | python3 -m json.tool | head -40
   ```
   Expect the §5 envelope with `matched` set to the number of KubeCon EU talks. Put `conference` at the top level instead of inside
   `filters` and you get a 400 telling you where it goes, because a filter must never be dropped silently.
4. **Read a 402 without paying.** Transcription has no free tier, so this shows the whole paid document:
   ```bash
   curl -s -D - -X POST https://llmexpert.io/v1/transcribe -H 'Content-Type: application/json' \
     -d '{"url":"https://www.youtube.com/watch?v=duYk-FjcKAg"}' | sed -n '1,/^\r\?$/p; /^{/,$p' | head -60
   ```
   Expect `HTTP/2 402`, a `payment-required:` header (base64 of the body), and a body with `x402Version: 2`, `resource.description`
   naming the billed minutes, `accepts[0]` with `network eip155:8453`, the USDC `asset`, `payTo 0xE833…6B30`, `maxTimeoutSeconds 120`,
   and an `amount` of 10,000 units per billed minute (on 2026-12-11 that video priced at 43 minutes, `430000`). Stop here. Running it
   again gives a fresh 402 and a new quote; nothing is created and nothing is owed. `curl -s https://llmexpert.io/.well-known/x402` lists
   the same three resources.
5. **With a key**, if you have an account: mint one on the dashboard's API keys page, repeat step 3 with `-H 'X-API-Key: llm_live_…'`,
   then `GET /v1/usage` with the same header: `wallet_usd` is your balance and `consumed_usd` the key's spend this period; the token fields
   carry `Deprecation` and `Sunset` headers ([`v1UsageController.ts:90`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/v1/v1UsageController.ts#L90)).

## 7. What we would do differently

Three notes the packets record.

1. **A cap checked separately from the charge is not a cap** (ISSUE_34 §8.1). The widget's daily cap was pre-checked, then charged, and
   the reviewer's concurrent repro overshot a $1 cap by $1.98 while the planner had called the overshoot "bounded by the rate limits". The
   fix reserves the fee under the owner's row lock before the work. The same rule shaped the key cap and the free allowance: the check and
   the consume are one atomic step, in Lua or in a locked transaction.
2. **Price before you launch, not the day after** (ISSUE_16). The first prices ($0.10 per minute, $0.05 per query with a model multiplier)
   quoted an agent $4.00 for one talk and $8.82 for one channel query; a real buyer ingested about 1,800 minutes at the old rate before
   the repricing deployed. A worked example against a real catalogue would have caught it on paper.
3. **Test the edge against the real upstream** (T3 §25, ISSUE_4 §7). The builder's local APISIX used an echo upstream, so the 16 KB
   response-header problem that 502'd the first live 402 was never exercised; and the 429 rewrite that fixed five routes would have
   broken the sixth, where the app's own 429 flows through forward-auth. Gateway behaviour is only real with the real service behind it.

To render this page with its diagram: `./diagram-viewer/serve.sh`, then `http://localhost:8000/diagram-viewer/?src=../docs/learn/02-mcp-call-to-metered-query.md`.
