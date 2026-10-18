# T4 baseline and rulings — MCP tools, paid MCP, discovery

Lead's running record for T4 (plan: `TRANSCRIPTION_API_PLAN.md` §"T4"). Started 2026-10-18 on the
owner's "lets go ahead with T4". Sections are appended in order; rulings are numbered R1… and are
decisions the rig implements, not proposals.

## 1. Kickoff (2026-10-18 17:05Z)

- Starting point: rag-widget `main` @ `f46bc5c` (T3 complete, x402 live on Base mainnet, §27 follow-up
  merged but not yet in the running api-service image). mcp-shim image in the cluster predates T1–T3
  (M4 build; its six tools map the pre-T1 `/v1` surface).
- Scope (plan T4a/T4b): `mcp-shim/` tools `transcribe`, `create_collection`, `add_sources`, `quote`,
  `get_status`, `get_transcript`, `query_collection` on top of the existing six; tool descriptions carry
  prices and async polling guidance. Paid MCP: keyless calls carry the x402 payment in the tool call's
  `_meta` per the current x402 MCP convention, forwarded as `PAYMENT-SIGNATURE`; a 402 becomes a tool
  result with the requirements. Shim forwards the real client IP; tighter keyless per-IP limits in
  `kubernetes/base/apisix/routes/mcp-shim.json` (carries the T3 finding: `mcp-shim.json` limits on the
  ingress IP today). Registry/Bazaar listing: owner approval in chat before anything outward-facing.
- Verify: MCP Inspector against `https://llmexpert.io/mcp`; an x402 MCP client test on Sepolia (the
  production config is mainnet; the planner rules how the Sepolia test runs without flipping prod).
- Out of scope: chat-copilot, transcriptor, `/v1` app code unless a ruling says so.
- Baseline bar: rag-widget suite unchanged (T1 bar); `mcp-shim/` has its own jest/lint — the planner
  records the mcp-shim baseline numbers at `f46bc5c` in §2 before any change.
- Packet to plan-planner: see §2 when it lands.

## 2. Baseline (planner, 2026-10-18 17:50Z, rag-widget `main` @ `f46bc5c`)

### 2.1 mcp-shim numbers at `f46bc5c`

Run in `rag-widget/mcp-shim/` after a fresh `npm ci` (540 packages), log in the planner scratchpad
(`t4-mcp-shim-baseline.log`):

| check | result |
|---|---|
| `npm run lint` (`eslint . --ext .ts`) | 0 errors, 0 warnings |
| `npx jest --ci` | 3 suites / 10 tests passed, 0 failed, 0 skipped (`protocol`, `statelessness`, `toolCalls`) |
| `npm run build` (`tsc`) | exit 0 |
| `@modelcontextprotocol/sdk` installed | 1.29.0 (package.json `^1.29.0`) |
| rag-widget root suite | unchanged from the T3 §27 close (lead's independent run at `a201fb6`: jest 1820 passed / 13 skipped / 0 failed, lint 0 errors / 1168 warnings). Not rerun for T4-P0; the T4 bar for the root suite is "unchanged" |

The bar for every T4 phase: mcp-shim lint 0/0, jest 0 failed with the new tests added, build 0; the
root suite untouched unless a ruling opens `/v1` code (then the T1 bar applies there).

### 2.2 What the shim maps today (source at `f46bc5c`; the deployed image)

`mcp-shim/` last changed in `45bb800` (shim), `00a7a9f` / `a89f402` (its APISIX route): the M4 build.
No T1–T3 commit touched it, so the source at `f46bc5c` IS the deployed shim's source, assuming the
cluster image was built from main at or after `a89f402` (the planner cannot run `kubectl`; the lead's
§1 note that the image "predates T1–T3" is consistent). Six tools, each `name → /v1 call`:

| tool | /v1 call | scope | read-only |
|---|---|---|---|
| `query_channel` | `POST /query` | query | yes |
| `list_channels` | `GET /channels` | read | yes |
| `list_sources` | `GET /channels/{id}/sources` | read | yes |
| `get_source` | `GET /sources/{id}` | read | yes |
| `add_source` | `POST /channels/{id}/sources` (`type: video` only; document/website → 501) | write | no |
| `get_usage` | `GET /usage` | read | yes |

None of the T1–T3 surface (`/quote`, `/transcribe`, `/collections*`, `/jobs/{id}`,
`/videos/{yt}/transcript`, x402) is reachable through the shim today.

### 2.3 Shim internals the T4 phases build on (read, not changed)

- `httpServer.ts`: `POST /mcp` only; a fresh `McpServer` + `StreamableHTTPServerTransport`
  (`sessionIdGenerator: undefined`, `enableJsonResponse: true`) per request; the API key is taken from
  `Authorization: Bearer …` and `X-Request-Id` is propagated; nothing else from the inbound request is
  read (no `X-Forwarded-For`, no `_meta`).
- `mcpServer.ts`: `registerTool(name, {title, description, inputSchema, annotations}, async (args) ⇒ …)`.
  The SDK 1.29.0 callback is `ToolCallback = BaseToolCallback<CallToolResult, RequestHandlerExtra, Args>`
  (`server/mcp.d.ts:261`); `RequestHandlerExtra` carries `_meta?: RequestMeta` (the request's
  `params._meta`), `requestInfo?: RequestInfo` (the original HTTP request, headers included) and
  `authInfo` (`shared/protocol.d.ts:181-201`). The shim ignores the second argument today.
- `result.ts`: 2xx → `content[0].text` = pretty JSON + `structuredContent` when the body is an object;
  non-2xx → `isError: true` with `HTTP <status> <title>`, `detail`, field errors and the raw problem
  JSON. `ToolResult` has an open index signature "for `_meta` etc." and the SDK's `CallToolResult`
  schema allows `_meta` (`types.d.ts:2502`). A 402 therefore already arrives as a tool error with the
  full body; it just lacks the headers (see P2).
- `v1Client.ts`: sends `Accept`, `X-API-Key` (only when a key is present), `Idempotency-Key`,
  `X-Request-Id`; `POST` bodies as JSON; returns `{ok, status, body, isJson}` and **drops response
  headers** (the `FetchLike` type exposes `headers.get`, so exposing selected headers is local to this
  file). `GET`/`POST` only.
- `config.ts`: `PORT`, `V1_BASE_URL` (default `http://apisix-gateway-svc:9080/v1`), `V1_TIMEOUT_MS`
  (60000). No secrets, no store.
- Tests: `tests/helpers.ts` starts the real app on an ephemeral port with a stubbed `V1Client` that
  records every `/v1` request, and connects the real SDK `Client` over Streamable HTTP, optionally with
  a bearer. New tests follow that harness; the stub's `V1Response` needs a `headers` field once P2
  surfaces `PAYMENT-*`.
- Image: `mcp-shim/Dockerfile` (two-stage, `npm ci --omit=dev`, `node dist/index.js`, `/healthz`);
  k3s overlay renames it `llmexpert.local/mcp-shim`; shipped with `scripts/production/k3s-push-image.sh
  <image> [deployment]` (lead/owner). `kubernetes/base/mcp-shim.yml`: Deployment + Service `mcp-shim-svc:8090`
  + HPA; env `V1_BASE_URL=http://apisix-gateway-svc:9080/v1`, `V1_TIMEOUT_MS=60000`.

### 2.4 Edge facts for the keyless path (read at `f46bc5c`)

- `routes/mcp-shim.json`: `/mcp`, `/mcp/*`; `limit-count` 1200/min `key: remote_addr` (no `real-ip`
  plugin, so the key is the ingress-nginx pod address: the T3 finding); `cors`, `request-id`,
  `prometheus`; upstream `mcp-shim-svc:8090`, read timeout 65 s. No `vars`, so keyed and keyless MCP
  traffic share the route and the bucket.
- `routes/v1-x402-pay.json` / `v1-x402-read.json` (T3 R15): priority 10, match only when
  `http_x_api_key` is empty, `real-ip` with `source: http_x_forwarded_for`, `trusted_addresses:
  [__INGRESS_CIDR__]`, `recursive: true`; `limit-count` 10/min and 60/min on `remote_addr` (post
  real-ip); `proxy-rewrite` sets `X-LLM-Auth-Mode: x402` + the gateway secret. `routes/v1-api.json`:
  forward-auth, 600/min keyed on `http_x_api_key`.
- `APISIX_TRUSTED_INGRESS_CIDR` is `10.42.0.0/24` in the production overlay (`gcp-config.yaml:65`):
  the single node's pod CIDR, which contains the ingress-nginx pod **and the mcp-shim pod**. So a
  `/v1` call from the shim is already "trusted" by `real-ip`: if the shim forwards
  `X-Forwarded-For`, APISIX resolves the client address from it and keys the x402 buckets by caller.
  The §25c check 9 live result (per-client 429 on the x402 route) shows the ingress → APISIX hop
  already carries a usable `X-Forwarded-For`.
- NetworkPolicies: the gateway accepts the shim's `/v1` callback; the shim accepts only the gateway
  (`network-policies.yml:94-136`). Both ingress files already route `/mcp` to `apisix-gateway-svc`.
- Shim → gateway today: no `X-API-Key` when the MCP client sent no bearer, so a keyless
  `POST /v1/transcribe` or `/v1/collections/{id}/query` from the shim already selects
  `v1-x402-pay` and a keyless `GET /v1/jobs/{id}` selects `v1-x402-read` (route selection is by
  header presence, nothing to add); the 402 flows back to the shim as a tool error. What is missing
  is the payment on the way in (`PAYMENT-SIGNATURE`), the two headers on the way out
  (`PAYMENT-REQUIRED`, `PAYMENT-RESPONSE`), and the client address.

### 2.5 Prices and polling facts for the tool descriptions

`src/services/pricing/pricingService.ts` `DEFAULT_PRICING`: standard $0.10 / billed minute
(`PRICE_INGEST_STANDARD_USD_PER_MIN`), whisper $0.25 / billed minute (`PRICE_INGEST_WHISPER_USD_PER_MIN`),
collection query $0.05 flat (`PRICE_QUERY_USD`); billed minutes = `max(1, ceil(seconds/60))`. Quotes
live 15 minutes (`/quote` contract). `/jobs/{id}` is free; terminal statuses `completed | partial |
failed`; `completed` = transcribed **and indexed**. `/videos/{yt}/transcript` is free, `format=json|text`,
needs `collection_id` with a key and defaults to the token's collection with `ct_`. Keyless (x402)
transcribe: one channel-like source, `max_videos_per_channel ≤ 3` (R14). Descriptions must quote the
defaults as defaults ("$0.10/min by default; `quote` returns the exact price").
