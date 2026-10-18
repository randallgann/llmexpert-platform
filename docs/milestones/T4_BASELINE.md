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

## 3. Research with sources (planner, 2026-10-18; subagent + local reads, versions pinned)

### 3a. The x402-over-MCP convention

- **Official package:** `@x402/mcp` **2.28.0** (published 2026-09-29; the same line as our `@x402/core`
  2.28.0), coinbase/x402 monorepo `typescript/packages/mcp` (repo now `x402-foundation/x402`, HEAD
  `0e6e8c55` 2026-10-15). Normative wire spec: `specs/transports-v2/mcp.md` (`b74dd052`, 2026-02-03).
  x402 **v2** types (`PaymentRequired` / `PaymentPayload` / `SettleResponse` re-exported from
  `@x402/core/types`).
- **Wire shape** (spec, and `dist/esm/index.mjs` lines 97-99 of the package):

  | HTTP v2 (what `/v1` speaks) | MCP (what the shim must speak) | encoding |
  |---|---|---|
  | `402` + `PAYMENT-REQUIRED` (base64) | tool result `isError: true`, `structuredContent` = the `PaymentRequired` object, `content[0].text` = `JSON.stringify(structuredContent)` (both REQUIRED by the spec) | plain JSON |
  | `PAYMENT-SIGNATURE` (base64) | `params._meta["x402/payment"]` = the `PaymentPayload` object (`MCP_PAYMENT_META_KEY`) | plain JSON |
  | `PAYMENT-RESPONSE` (base64) | `result._meta["x402/payment-response"]` = the `SettleResponse` object (`MCP_PAYMENT_RESPONSE_META_KEY`) | plain JSON |

  CDP docs (`x402/buyer/mcp-payments`) state the equivalence explicitly. Payment-invalid and
  settle-refused use the same shape (`isError: true` + a fresh `PaymentRequired`; a refused settle
  additionally carries `_meta["x402/payment-response"]` with `success:false`). The package also
  defines a JSON-RPC error code `-32042` that clients accept, but the tool-result form is the
  "server generated & recommended shape" (README "MCP SDK Limitation": the TS SDK turns `McpError`
  into `isError` results and drops `error.data`), and MCP 2026-07-28 reserves `-32020..-32099` and
  lists `-32042` as a code implementations MUST NOT emit. **Use the tool-result shape only.**
- **Package exports:** server `createPaymentWrapper(resourceServer, {accepts, resource, hooks,
  extensions})` (verify → handler → settle at the MCP server, with its own facilitator client),
  helpers `extractPaymentFromMeta`, `attachPaymentResponseToMeta`, `createPaymentRequiredError`,
  `createToolResourceUrl` (`mcp://tool/<name>`); client `createx402MCPClient` /
  `wrapMCPClientWithPayment` / class `x402MCPClient` (`callTool` → `{content, isError, paymentMade,
  paymentResponse}`; on a `PaymentRequired` result it signs and retries the same `tools/call` with
  `_meta["x402/payment"]`, raising its timeout to `accepts[].maxTimeoutSeconds`, cap 600 s). The
  handler reads the payment at `extra._meta` (bundle line 848).
- **Consequence for us:** the server wrapper would move verify/settle into the shim, against the
  shim's contract (no business logic, `/v1` is the single enforcement point) and against T3's
  settle-first orchestration in api-service. The shim therefore **translates**, it does not pay:
  `_meta["x402/payment"]` → base64 `PAYMENT-SIGNATURE` on the `/v1` call; `/v1`'s `402` → the
  `PaymentRequired` tool result; `/v1`'s `PAYMENT-RESPONSE` → `_meta["x402/payment-response"]`.
  `@x402/core/http` has the codec (`encodePaymentSignatureHeader` / `decodePaymentRequiredHeader` /
  `decodePaymentResponseHeader`, already used by `scripts/x402/buyer.ts`); `@x402/mcp` is imported
  for the two `_meta` key constants (and nothing else) so an upstream rename fails at compile time.
- De-facto alternatives seen and not chosen: Vercel `x402-mcp` 0.1.1 (2025-09-24), `@civic/x402-mcp`,
  `r402-mcp` (same `_meta` keys), Cloudflare `agents` `x402.ts`.

### 3b. MCP spec facts

Current revision **2026-07-28** (versioning page); SDK 1.29.0's `LATEST_PROTOCOL_VERSION` is
`2025-11-25`. Facts hold across 2025-06-18 / 2025-11-25 / 2026-07-28:

- `_meta` is reserved by MCP for attaching metadata on requests and results; key grammar = optional
  dot-labelled prefix + `/` + name; prefixes whose second label is `modelcontextprotocol` or `mcp`
  are reserved; reverse-DNS prefixes are recommended. `x402/payment` is grammatically valid and not
  reserved. Results carry `_meta` (SDK `ResultSchema` is a loose object with `_meta`).
- Errors: protocol errors (unknown tool, invalid args) are JSON-RPC errors; "API failures, business
  logic errors" are tool results with `isError: true` (SEP-1303 strengthened this in 2025-11-25).
  A 402-class condition is a business failure → `isError: true` is the spec-aligned choice.
- Payments: no merged SEP (SEP-2009 x402 proposal closed 2025-12-27; issue #3393 closed 2026-09-28
  pointing at the SEP process). Nothing in the spec about HTTP 402.
- Transport: custom HTTP response headers are not forbidden; HTTP **402 for a `tools/call` is not a
  defined status** and clients (the Inspector included) treat it as a transport failure. The shim
  keeps HTTP 200 with the JSON-RPC result; `PAYMENT-REQUIRED` as an extra HTTP header on the MCP
  response is permitted but no client reads it (not added).

### 3c. `@modelcontextprotocol/sdk` (TypeScript)

Latest 1.32.1 (2026-10-05); shim has **1.29.0** installed (§2.1). `registerTool` callback
`(args, extra)`: `extra._meta` = `request.params._meta` (`protocol.js:345`), `extra.requestInfo.headers`
= the HTTP headers. Unknown `_meta` keys pass through on both sides (loose objects, no `strict()`);
`validateToolOutput` skips when `isError` is true, so a `PaymentRequired` `structuredContent` is not
checked against a tool's `outputSchema`. No SDK bump needed for T4.

### 3d. MCP Inspector

`@modelcontextprotocol/inspector` **2.11.0** (2026-10-14; Node ≥ 22.19). CLI:

```bash
npx @modelcontextprotocol/inspector --cli https://llmexpert.io/mcp --method tools/list
npx @modelcontextprotocol/inspector --cli https://llmexpert.io/mcp --method tools/call \
  --tool-name quote --tool-args-json '{"url":"https://youtu.be/dQw4w9WgXcQ"}' --header "Authorization: Bearer <key>"
```

`--header` repeats; `--metadata k=v` sets `_meta` on every method and `--tool-metadata k=v` on
`tools/call` (values JSON-parsed), so a manual paid retry can carry `x402/payment=<json>`; signing
happens elsewhere. Live verify (lead): `tools/list` shows 13 tools; keyed `quote` returns 200 content;
keyless `transcribe` returns the `isError` `PaymentRequired` result (no HTTP error).

### 3e. Keyless MCP calls and the x402 APISIX routes

- Route selection needs nothing new: the shim sends `X-API-Key` only when the MCP client presented a
  bearer; without it, `POST /v1/transcribe` and `POST /v1/collections/{id}/query` match
  `v1-x402-pay` and the six reads match `v1-x402-read` (§2.4). Both set `X-LLM-Auth-Mode: x402`.
- Round-trip: inbound `_meta["x402/payment"]` → `PAYMENT-SIGNATURE`; `/v1` 402 → the body IS the
  `PaymentRequired` JSON (T3 R6: header and body identical), so the shim can use the body and
  needs the header only as a cross-check; `/v1` `PAYMENT-RESPONSE` → `_meta`. The retry is the same
  `tools/call` with the same arguments: for `transcribe` the R14 body-hash quote cache returns the
  same `quote_id` within the quote TTL, so the signed amount binds (R10). The shim must not alter
  the body between the unpaid and the paid call (same key order, same normalisation: it already
  re-serialises `args` deterministically from the validated object).
- Never-pay-twice: `x402MCPClient` re-pays only on a `PaymentRequired`-shaped result. The `/v1`
  409 (replay), 502 (settle unknown) and 503 (unavailable) must surface as `isError` results whose
  `structuredContent` is the problem body (`payment_id`, `tx_hash`, nonce, `pay_to`, `amount_atomic`
  survive) and **never** contain `accepts`, so no client treats them as a new price. The shim
  recognises `PaymentRequired` by `status === 402 && body.x402Version === 2 && Array.isArray(body.accepts)`.
- Timeouts: the paid retry raises the MCP client's timeout to `maxTimeoutSeconds` (120 s). The shim's
  `V1_TIMEOUT_MS` (60 s) and the `/mcp` route read timeout (65 s) bound the settle + job-create path;
  T3 live settles took seconds. Keep as is; a 60 s abort surfaces as a transport error result
  (not `PaymentRequired`), so the client does not re-pay.

### 3f. Real client IP across the hops

Path: client → ingress-nginx → APISIX (`/mcp` route) → shim → APISIX (`/v1` routes) → api-service.

- Hop 1 (ingress → APISIX): ingress-nginx sets `X-Forwarded-For` to the client address (§25c check
  9 proved the x402 route rate-limits per client through it).
- Hop 2 (APISIX → shim): APISIX forwards `X-Forwarded-For` as the inbound chain plus `remote_addr`
  (its nginx template sets `X-Forwarded-For` from `$var_x_forwarded_for`; it also sets `X-Real-IP`
  to `remote_addr`). **To confirm by the builder in compose**: log the shim's inbound headers once
  (not committed) and record the exact chain in the P2 handoff note.
- Hop 3 (shim → APISIX `/v1`): the shim's `remote_addr` is its pod address, inside the trusted
  `10.42.0.0/24` (§2.4), so `real-ip` (`recursive: true`) walks the forwarded chain right-to-left,
  skips trusted addresses and lands on the client. The shim therefore forwards the inbound
  `X-Forwarded-For` **verbatim** (never a client-supplied value from elsewhere: only the header it
  received from the gateway). `v1-x402-pay` (10/min) and `v1-x402-read` (60/min) then key by caller.
- Hop 1 again for `/mcp` itself: today `mcp-shim.json` has no `real-ip`, so its 1200/min backstop
  keys on the ingress pod address (the T3 finding). P3 adds `real-ip` with the same
  `__INGRESS_CIDR__` placeholder and splits keyed/keyless (§4, R4).
- Where per-IP limits apply (decision, R3/R4): keyless callers get their own bucket at **both**
  layers (the `/mcp` keyless route for protocol chatter and unpaid 402s; the `/v1` x402 routes for
  the paid work), keyed callers keep the per-key limits downstream and a per-IP backstop on `/mcp`.
  The shim's own address is never the key because every hop resolves the forwarded chain.

### 3g. Discovery: registries and Bazaar

- **Official MCP Registry** (modelcontextprotocol/registry, preview; HEAD `11b7b0e2` 2026-10-11).
  A remote-only `server.json` (schema `2025-12-11`): `name` (`io.github.<user>/<x>` or reverse-DNS
  `io.llmexpert/<x>`), `title`, `description`, `version`, `remotes: [{type: "streamable-http", url}]`,
  optional `remotes[].headers[]` with `isRequired`/`isSecret`; no `packages`. Publishing needs an
  account: the official `mcp-publisher` CLI, distributed as a binary from the
  modelcontextprotocol/registry GitHub releases (Homebrew `mcp-publisher`), **not** the npm package
  of the same name, which is an unrelated project (checked 2026-10-18: `npm view mcp-publisher`
  describes a browser auto-posting tool; never `npx mcp-publisher`) (`init`, `login github` device flow / `login dns --domain
  llmexpert.io` with an apex TXT `v=MCPv1; k=ed25519; p=…` / `login http`, then `publish`). The
  registry does not verify control of the remote URL; one remote URL per server name. **No paid /
  x402 / pricing field** in the schema (grepped `draft/server.schema.json`). → The rig prepares the
  file and the DNS/GitHub steps; the owner executes the login and publish (hard stop: account/token,
  outward-facing).
- **x402 Bazaar** (`specs/extensions/bazaar.md`; CDP `x402/bazaar`): automatic, "no registration form";
  the CDP facilitator indexes a resource after a **settled payment whose `PaymentRequired` carried
  `extensions.bazaar`** (T3 already sends it on the HTTP routes, so `/v1/transcribe` and the
  collection query are catalogued as HTTP resources once a mainnet settle happened: §25 proof). MCP
  tools are a distinct `info.input.type: "mcp"` entry (`toolName`, `inputSchema`, `transport`
  `streamable-http`, `example`), keyed by (`resource.url`, `toolName`); CDP's own Bazaar MCP server
  is `https://api.cdp.coinbase.com/platform/v2/x402/discovery/mcp`. **Not confirmed:** whether a
  settle that reaches the facilitator through `/v1` (HTTP `resource.url`, HTTP bazaar entry) can
  carry an MCP-type entry for the shim's tool; the echo path runs client → `_meta` → shim →
  `PAYMENT-SIGNATURE` → api-service → facilitator, and api-service builds its own requirements. A
  distinct MCP-type Bazaar listing therefore needs either an api-service change (a `/v1` ruling) or
  confirmation from CDP; P4 treats it as a decision, not a deliverable (R9).

## 4. Phase split (planner recommendation)

Four phases, each one branch off rag-widget `main` @ `f46bc5c`, stacked on the previous phase's
handed-off head (T2 ruling). Three would be possible (P3 is small) but the edge change deploys
differently (configure Job + gateway restart) from the shim image, so it stays its own review unit.

| phase | branch | scope | done when |
|---|---|---|---|
| **T4-P1 tools** | `feat/t4-tools` | `mcp-shim/src/tools.ts`, `v1Client.ts` (GET query params only), tests, README. Seven tools: `transcribe`, `create_collection`, `add_sources`, `quote`, `get_status`, `get_transcript`, `query_collection`, keyed path only. Descriptions carry the default prices and polling guidance. Six existing tools unchanged. | mcp-shim lint 0/0, jest 0 failed (new tests: each tool's mapping + the description text contains the price and polling lines), build 0; Inspector CLI `tools/list` against the compose stack shows 13 tools (builder, local); root suite untouched |
| **T4-P2 paid MCP** | `feat/t4-paid-mcp` | `v1Client.ts` (request header `PAYMENT-SIGNATURE`, `X-Forwarded-For`; response headers exposed), `mcpServer.ts` (`extra._meta`, inbound forwarded chain), `result.ts` (`PaymentRequired` result, `_meta` receipt, never-`accepts` on 409/502/503), deps `@x402/core` + `@x402/mcp` 2.28.0 exact, tests; `scripts/x402/mcp-buyer.ts` (R6) | shim bar; harness tests for the full table in §3e; the buyer script run on the compose stack on Sepolia (R5) by the builder with a throwaway key, output in the handoff note with secrets redacted |
| **T4-P3 edge** | `feat/t4-edge` | `routes/mcp-shim.json` → keyed + keyless routes with `real-ip` (R3/R4), `apply-config.sh` route list, `tests/unit/kubernetes/x402Edge.test.ts` extension (R8), compose edge unchanged (already forwards), CLAUDE.md MCP section | root suite at the T1 bar (edge test only); `apply-config.sh --dry-run` renders six routes; the shim's 402 through the full compose path (edge → apisix → shim → apisix → api) keyed by the client address |
| **T4-P4 discovery** | `feat/t4-discovery` | `mcp-shim/registry/server.json` + `mcp-shim/README.md` listing section (registry steps, DNS TXT, what the owner runs), the shim's `instructions` string naming x402 and the paid tools, `/.well-known/x402` unchanged | shim bar; `server.json` validates against the `2025-12-11` schema offline (`mcp-publisher validate` or ajv in a test); no publish, no DNS change |

Deploy (lead's checklist, after P2 or P3 as the lead decides): build + `k3s-push-image.sh` for
`llmexpert.local/mcp-shim`, rollout; after P3 the configure Job re-run and the gateway unaffected
(routes only, no static config). Live verify: Inspector `tools/list` and a keyed `quote` against
`https://llmexpert.io/mcp`; one keyless $0.05 `query_collection` on mainnet (R5).

## 5. Rulings needed from the lead (planner recommendations)

1. **R1 Shim never pays.** The shim translates `_meta["x402/payment"]` ⇄ `PAYMENT-SIGNATURE` and the
   402/receipt back, and does no verify/settle (`@x402/mcp`'s `createPaymentWrapper` is not used).
   Recommend: yes. Keeps `/v1` the single enforcement point and T3's settle-first flow.
2. **R2 Wire shape** = `specs/transports-v2/mcp.md`: `PaymentRequired` as `isError:true` +
   `structuredContent` + `content[0].text`; receipt in `result._meta["x402/payment-response"]`;
   `/v1` 409/502/503 as `isError` with the problem body as `structuredContent`, never with `accepts`;
   HTTP status stays 200; no JSON-RPC `-32042`. Recommend: yes.
3. **R3 Client address.** The shim forwards the `X-Forwarded-For` it received from the gateway,
   verbatim, on every `/v1` call; trust stays the existing `APISIX_TRUSTED_INGRESS_CIDR`
   (`10.42.0.0/24`, which contains the shim). Recommend: yes; no new CIDR variable. Note the
   accepted exposure: any pod in that CIDR can assert a forwarded address, bounded by the
   NetworkPolicies (only ingress, the shim and chat-copilot reach the gateway).
4. **R4 `/mcp` routes.** Split `mcp-shim.json` into `mcp-shim-keyed.json` (`http_authorization`
   matches `^Bearer `, priority 10, `real-ip`, 1200/min per client) and `mcp-shim-keyless.json`
   (no `Authorization`, `real-ip`, **60/min per client**; the x402 routes' 10/min and 60/min still
   apply downstream per client). Recommend those numbers; the keyless bucket also covers
   `initialize`/`tools/list`, which paid clients send unauthenticated.
5. **R5 Sepolia test without touching prod.** Recommend: the x402 MCP client test runs against the
   **compose stack** (`edge:8080/mcp` → apisix → shim → apisix → api-service) with the api-service
   container given `X402_ENABLED=true`, `X402_NETWORK=eip155:84532`, `X402_PAY_TO` (the public
   receive address), `X402_PUBLIC_ORIGIN=http://localhost:8080` and the x402.org facilitator (no
   CDP secret), exported in the builder's shell, never written to compose files or `.env`. The
   production config stays mainnet; the live check after deploy is one keyless `query_collection`
   at $0.05 on Base mainnet from the owner's wallet (lead). No staging flag, no second network in
   prod.
6. **R6 Client script.** `scripts/x402/mcp-buyer.ts` in the rag-widget root (beside `buyer.ts`,
   same redaction rules, key from `X402_BUYER_KEY` only, cap from `X402_BUYER_MAX_USD`), using
   `@x402/mcp` `createx402MCPClient` + `ExactEvmScheme` over `StreamableHTTPClientTransport`. Adds
   `@x402/mcp` 2.28.0 and `@modelcontextprotocol/sdk` to the root **devDependencies** (scripts
   only; not shipped). Recommend: yes, root `package.json` devDeps are not `/v1` code.
7. **R7 Versions.** mcp-shim: `@x402/core` and `@x402/mcp` pinned exact `2.28.0`;
   `@modelcontextprotocol/sdk` stays `^1.29.0` (resolved 1.29.0). Recommend: yes; no SDK bump in T4.
8. **R8 Root-suite touch.** P3 extends `tests/unit/kubernetes/x402Edge.test.ts` (route files, real-ip,
   limits). It is a kubernetes render test, not `/v1` code. Recommend: allowed under the T1 bar.
9. **R9 Discovery scope.** P4 prepares the registry `server.json` under the name
   `io.llmexpert/transcription` (DNS verification by the owner: one apex TXT record) with
   `io.github.<owner>/llmexpert-transcription` as the fallback if DNS is not wanted; the MCP-type
   Bazaar entry is **deferred** until the facilitator attribution question in §3g is confirmed
   (the HTTP resources are already catalogued). Recommend: yes; nothing is published by the rig.
10. **R10 Keyless reads through the shim.** `get_status` / `get_transcript` / `create_collection`
    reads with a `ct_` token: the MCP client presents `Authorization: Bearer ct_…`; the shim must
    forward a `ct_` bearer as `Authorization: Bearer` (not `X-API-Key`) so the x402 read route
    matches and api-service sees the token (R13 bearer-only). Recommend: the shim detects the `ct_`
    prefix and forwards accordingly (P1, since it is needed as soon as `get_status` exists).

## 6. T4-P1 plan: tools (branch `feat/t4-tools` off `main` @ `f46bc5c`)

### 6.1 Changes (all under `mcp-shim/`)

1. `src/tools.ts`: add seven `ToolDefinition`s after the existing six (shared zod shapes for the
   ingest input mirror `IngestSourceInput`):
   - `quote` → `POST /quote` (scope read, readOnly true): `url?`, `urls?`, `channel_url?`,
     `channel_urls?`, `max_videos_per_channel?` (1–200), `quality?` (`standard|whisper`),
     `language?`, `collection_id?`. Description: free; prices default $0.10/min standard, $0.25/min
     whisper, 1-minute minimum per video; `quote_id` valid 15 minutes; pass it to `transcribe` or
     `add_sources` to be charged exactly this price.
   - `transcribe` → `POST /transcribe` (write, readOnly false): the quote fields plus `title?`,
     `quote_id?`, `idempotency_key?`. Description: charged; creates a collection and starts an
     ingest job; returns `job_id`, `collection_id`, `collection_token` (shown once: store it); poll
     with `get_status` until `completed|partial|failed`; `completed` means queryable; keyless (x402)
     callers: one channel-like source, ≤ 3 videos, paid in USDC per the returned requirements
     (P2 wording lands in P2; P1 says "API key required").
   - `create_collection` → `POST /collections` (write): `title`, `idempotency_key?`.
   - `add_sources` → `POST /collections/{id}/sources` (write): `collection_id` + the quote fields +
     `quote_id?`, `idempotency_key?`. Description: charged like `transcribe`; videos already in the
     collection are free.
   - `get_status` → `GET /jobs/{id}` (read, readOnly): `job_id`. Description: free; poll every
     10–30 s; terminal statuses; `videos.completed/failed`, `credited_usd` on partial.
   - `get_transcript` → `GET /videos/{yt}/transcript` (read, readOnly): `youtube_id` (11 chars,
     `^[A-Za-z0-9_-]{11}$`), `collection_id?` (required with an API key), `format?` (`json|text`).
     Description: free; 404 when not completed in the collection or pre-cache.
   - `query_collection` → `POST /collections/{id}/query` (query, readOnly): `collection_id`,
     `query` (1–4000), `session_id?`, `idempotency_key?`. Description: $0.05 flat per call by
     default, no token multiplier; answer + citations.
   Every description names the `/v1` operation it maps to (as the six do) and states "prices are
   the service defaults; `quote` returns the exact price".
2. `src/v1Client.ts`: `text/plain` responses (transcript `format=text`) already fall through as raw
   text; no change except exposing the `Accept` for text when `format=text` (send `Accept:
   text/plain, application/json`). The `ct_` bearer (R10): `V1Request.apiKey` becomes
   `credential: {kind: 'api_key'|'collection_token', value}`; `X-API-Key` for keys, `Authorization:
   Bearer` for `ct_`; `httpServer.ts` classifies by the `ct_` prefix. Nothing is logged.
3. `src/mcpServer.ts`: no structural change; `instructions` gains one sentence on the paid tools and
   polling.
4. `tests/toolCalls.test.ts` (extend) or `tests/t4Tools.test.ts` (new): for each new tool, a call
   through the harness asserts method, path, query/body forwarded, the credential header used
   (`X-API-Key` vs `Bearer ct_`), and a scripted `/v1` response mapped to content/structuredContent;
   one test asserts every description contains its price line and `get_status` contains the polling
   line; one test asserts `tools/list` returns 13 tools with `readOnlyHint` right.
5. `README.md`: tool table updated; the price defaults named as defaults.

### 6.2 Done

mcp-shim lint 0/0, jest 0 failed (10 + new), build 0; `npx @modelcontextprotocol/inspector --cli
http://localhost:8080/mcp --method tools/list` against the compose stack lists 13 tools (builder,
output in the handoff note); root suite untouched (`git diff --stat main -- . ':!mcp-shim'` empty);
committed on the branch; handed to review with the head sha. Report figures not verified.

### 6.3 Out of scope for P1

No `_meta`, no headers beyond today's, no x402 wording beyond "API key required" (P2 rewrites those
sentences), no route or overlay change, no `/v1` code.

## 7. Lead rulings R1–R10 (2026-10-18 17:40Z)

All ten planner recommendations in §5 are **accepted as written**, with two amendments:

- **R5 amendment:** the post-deploy mainnet live check (one keyless `query_collection` at $0.05 on Base)
  is run by the lead from the throwaway buyer `0xeDba…8fcC` (0.90 USDC left from the T3 proof), not the
  owner's wallet. The compose Sepolia test stands as the rig's verify; shell-exported `X402_*` only,
  never in compose files or `.env`.
- **R9 amendment:** `io.llmexpert/transcription` is the working name; the DNS TXT record and the choice
  between that name and the GitHub-namespaced fallback are the owner's call at P4 time. The rig prepares
  `server.json` and nothing is published or verified against DNS by the rig. Bazaar MCP entry deferred
  as recommended.

Accepted exposure noted under R3 (any pod in `10.42.0.0/24` may assert a forwarded address, bounded by
the NetworkPolicies). R4 numbers (1200/min keyed, 60/min keyless per client) stand; revisit after the
first week of real MCP traffic. P1 handed to build-builder on these rulings.

## 8. T4-P2 plan: paid MCP (planner draft, 2026-10-18 17:55Z; branch `feat/t4-paid-mcp` on the P1 handoff head)

Rulings applied: R1 (translate, never pay), R2 (wire shape), R3 (forward `X-Forwarded-For`
verbatim), R5 (compose Sepolia run), R6 (`scripts/x402/mcp-buyer.ts`), R7 (versions). No `/v1`
code, no routes, no overlay. Facts: `@x402/core/http` exports
`encodePaymentSignatureHeader` / `decodePaymentRequiredHeader` / `decodePaymentResponseHeader`
(`dist/cjs/http/index.d.ts:51`); `@x402/mcp@2.28.0` depends on `@x402/core ~2.28.0`,
`@modelcontextprotocol/sdk ^1.12.1` (dedupes with 1.29.0) and `zod`; SDK 1.29.0 sets
`extra._meta = request.params._meta` (`shared/protocol.js:321`).

### 8.1 Changes

1. **Deps** (`mcp-shim/package.json`): `@x402/core` `2.28.0` and `@x402/mcp` `2.28.0`, exact. From
   `@x402/mcp` import only the two key constants (`MCP_PAYMENT_META_KEY` = `x402/payment`,
   `MCP_PAYMENT_RESPONSE_META_KEY` = `x402/payment-response`); if the package index does not export
   them under those names, define them locally and pin both strings in a test with the spec URL in
   the comment. Nothing else from `@x402/mcp` (no `createPaymentWrapper`, no facilitator).
2. **`ToolDefinition.payable: boolean`** (`tools.ts`): true only for `transcribe` and
   `query_collection` (T3 R11). All others false.
3. **`httpServer.ts`**: read the inbound `X-Forwarded-For` (first header value, verbatim, no
   parsing) and pass it to `buildMcpServer` as `forwardedFor`; the shim never composes an address
   itself. Requests without `Authorization` still build the server (already so).
4. **`mcpServer.ts`**: the handler becomes `(args, extra)`. `payment = extra._meta?.[MCP_PAYMENT_META_KEY]`.
   - payment present on a non-payable tool → `isError` text "`<tool>` is not payable by x402; present
     an API key" and **no `/v1` call**;
   - payment present but not an object with `x402Version === 2` → `isError` "`_meta['x402/payment']`
     is not an x402 v2 PaymentPayload", no `/v1` call;
   - otherwise `paymentSignature = encodePaymentSignatureHeader(payment)` on the mapped request.
   The request body is the same serialisation as the unpaid call (the handler re-serialises the
   validated `args` object; the paid retry carries identical `arguments`, so the R14 body hash
   matches). `forwardedFor` and the credential are passed on every call as today.
5. **`v1Client.ts`**: `V1Request.paymentSignature?` → header `PAYMENT-SIGNATURE`;
   `V1Request.forwardedFor?` → header `X-Forwarded-For`; `V1Response.paymentHeaders: {required?:
   string; response?: string}` read with `res.headers.get('payment-required')` /
   `('payment-response')`. Neither value is ever logged.
6. **`result.ts`**:
   - `isPaymentRequired(res)` = `status === 402 && isJson && body.x402Version === 2 &&
     Array.isArray(body.accepts)` → `{ isError: true, structuredContent: body, content: [{type:
     'text', text: JSON.stringify(body)}] }` (spec: both REQUIRED, text = stringified structured).
     The body is the source (T3 R6: header and body identical); when the header is present and
     decodes to a different `accepts`, keep the body and count a one-line warning (no payloads).
     With a `PAYMENT-RESPONSE` header (refused settle) add
     `_meta[MCP_PAYMENT_RESPONSE_META_KEY] = decodePaymentResponseHeader(header)`.
   - 2xx with `PAYMENT-RESPONSE` → today's `ok()` plus the decoded receipt in `_meta`.
   - every other non-2xx (keyed 402 spend cap / ingest 402 with a quote, 400 R14, 401, 403, 404,
     409 replay, 429, 502 unknown, 503) → today's `fail()` plus `structuredContent = body` when it
     is an object, so `payment_id`, `tx_hash`, nonce, `pay_to`, `amount_atomic`, `payment_status`
     survive; **never** `accepts` in these (asserted), never `_meta` except the refused-settle case.
   - transport errors unchanged (`isError`, no `accepts`), so a 60 s abort cannot trigger a re-pay.
7. **Descriptions** (`transcribe`, `query_collection`): replace the P1 "API key required" sentence
   with: without an API key the tool is payable in USDC via x402; the first call returns a
   payment-required result (`isError` with the requirements in `structuredContent`); an x402-aware
   MCP client signs and retries the same call with `_meta['x402/payment']`; the receipt returns in
   the result's `_meta['x402/payment-response']`; never pay again on a 409 or 502 result; keyless
   `transcribe` is one channel-like source and at most 3 videos.
8. **Tests** (harness; the stub `V1Response` gains `paymentHeaders`; the raw SDK `Client` sends
   `_meta` via `callTool({name, arguments, _meta})`):
   - unpaid keyless `transcribe` → stub 402 PaymentRequired body → result `isError`,
     `structuredContent` deep-equals the body, `content[0].text === JSON.stringify(body)`, no `_meta`,
     no `X-API-Key`, no `PAYMENT-SIGNATURE` sent;
   - paid retry with a canned v2 `PaymentPayload` in `_meta` → the `/v1` call carries
     `PAYMENT-SIGNATURE === encodePaymentSignatureHeader(payload)` and a body byte-identical to the
     unpaid call's; stub 202 + `PAYMENT-RESPONSE` → `_meta['x402/payment-response']` equals the
     decoded receipt, `structuredContent` is the job;
   - refused settle: stub 402 PaymentRequired + `PAYMENT-RESPONSE success:false` → PaymentRequired
     shape plus the receipt in `_meta`;
   - 409 / 502 / 503 problem bodies → `isError`, `structuredContent` = body, no `accepts`, no `_meta`;
   - keyed 402 (spend cap) → unchanged `fail()` shape, no `_meta`;
   - payment on `get_status` → `isError`, `calls.length === 0`; malformed payment → same;
   - `X-Forwarded-For` forwarded verbatim when present, absent otherwise;
   - a `console` spy proves no payment, signature or receipt string is printed on any path;
   - optional (not required for done): `wrapMCPClientWithPayment` from `@x402/mcp` with a stub
     `x402Client` whose scheme returns the canned payload, proving the auto-retry path end to end.
9. **`scripts/x402/mcp-buyer.ts`** (rag-widget root, R6; root devDeps `@x402/mcp` `2.28.0`,
   `@modelcontextprotocol/sdk` `^1.29.0`): `X402_BUYER_KEY=… npx ts-node scripts/x402/mcp-buyer.ts
   --mcp <url> --tool query_collection --args '{"collection_id":"…","query":"…"}'` and `--tool
   transcribe --args '{"url":"…"}' [--poll]`; `createx402MCPClient` + `ExactEvmScheme` over
   `StreamableHTTPClientTransport`; cap from `X402_BUYER_MAX_USD` (default `$1`, same validation as
   `buyer.ts`); `--poll` reconnects with `Authorization: Bearer <collection_token>` and calls
   `get_status` until terminal, then `get_transcript`. Same redaction rules as `buyer.ts` (key never
   printed; token once on a labelled line; signature never). Pure parts unit-tested in
   `tests/unit/scripts/x402McpBuyer.test.ts` (args, redaction, the `_meta` key used).
10. **Compose Sepolia run** (R5): `docker compose up` with the api-service container given
    `X402_ENABLED=true X402_NETWORK=eip155:84532 X402_PAY_TO=<public receive address>
    X402_PUBLIC_ORIGIN=http://localhost:8080` and the default x402.org facilitator, exported in the
    builder's shell only; the throwaway buyer key from the shell. Run `mcp-buyer.ts` against
    `http://localhost:8080/mcp` for a `query_collection` on a collection the buyer paid for (first a
    `transcribe` of one short video, `--poll`). Handoff note: statuses, `paymentMade`, tx hash,
    `payment_status` on a deliberate replay, and the inbound `X-Forwarded-For` chain the shim saw
    (§3f confirm), with every secret redacted. If Sepolia USDC or the facilitator is unavailable,
    say so; the harness tests remain the required bar.
11. **Docs**: `mcp-shim/README.md` paid-MCP section; rag-widget `CLAUDE.md` MCP shim section gains
    one paragraph (keys, shapes, never-pay-twice, `X-Forwarded-For` forwarding).

### 8.2 Done

mcp-shim lint 0/0, jest 0 failed with the §8.1 item 8 tests, build 0; root suite at the T1 bar
(the buyer test is new, nothing else changes); the compose run reported per item 10 or its blocker
named; `git diff --stat` outside `mcp-shim/`, `scripts/x402/`, `tests/unit/scripts/`, `package.json`,
`package-lock.json`, `CLAUDE.md` is empty; committed; handed to review with the head sha.

### 8.3 Out of scope / escalate

No route or overlay change (P3). No `/v1` code: if the paid retry's body does not match the R14
cache (different `quote_id` on the retry) or the 402 body is not the `PaymentRequired` object, stop
and escalate to the lead rather than patching api-service. The MCP-type Bazaar entry stays deferred
(R9); the HTTP `extensions.bazaar` passes through untouched inside `structuredContent`.

### 8.4 Lead clearance of the P2 plan (2026-10-18 17:58Z)

§8 is **cleared** with one amendment to item 10. The funded buyer key is held by the lead only (the
rig never runs with a funded key, `buyer.ts` header). So:

- **Builder's bar for item 10:** the compose Sepolia stack brought up as written, and `mcp-buyer.ts`
  run with a **fresh unfunded** throwaway key. Required evidence: the keyless `transcribe` returns the
  PaymentRequired result (`isError`, `accepts[0].network eip155:84532`), the client signs and the paid
  retry comes back as the refused-settle shape (402 + `_meta['x402/payment-response'] success:false`,
  insufficient balance), the `/v1` call carried `PAYMENT-SIGNATURE` and a body identical to the unpaid
  call, and the `X-Forwarded-For` chain the shim saw (§3f). No funds needed; nothing settles.
- **Lead's independent check at close:** the same compose run with the funded throwaway buyer
  (settled `transcribe` + `query_collection` on Sepolia, replay `payment_status`), recorded in the
  phase-close section. If the lead's compose run cannot be brought up on the lead's machine, the
  post-deploy mainnet $0.05 check (R5) is the settled-path evidence instead, and §8 says so.

Everything else in §8.1–8.3 stands. Queue P2 on the P1 handoff head when P1 clears review.

## 9. T4-P1 closed (lead, 2026-10-18 18:05Z)

`feat/t4-tools` @ `d9c3cbc` (code `bd9a72f`, one commit on `main` @ `f46bc5c`; review docs on top).
Seven new tools (`transcribe`, `create_collection`, `add_sources`, `quote`, `get_status`,
`get_transcript`, `query_collection`) beside the six M4 tools = 13; `ct_` bearer forwarded as
`Authorization: Bearer` (R10); descriptions carry default prices and polling guidance; `mcp-shim/` only,
root diff empty. Reviewer: fresh isolated install, jest 27/0, lint 0/0, build 0, compiled-consumer probe
of all seven mappings against a local upstream stub, `ct_` client reaches upstream with bearer only.
Lead's independent run (throwaway worktree at `bd9a72f`): jest 4 suites / 27 passed / 0 failed, lint
exit 0, build exit 0; no changes outside `mcp-shim/`. **Closed.**

Not verified yet (post-deploy, T4 deploy checklist): keyed `tools/call` against the live api-service and
a `ct_` read through the live `v1-x402-read` route. P2 proceeds on `d9c3cbc`.

## 10. T4-P3 plan: edge (planner draft; branch `feat/t4-edge` on the P2 handoff head)

Rulings applied: R3 (forwarded chain, existing CIDR), R4 (keyed 1200/min, keyless 60/min per
client), R8 (edge test extension in the root suite). Facts read at `f46bc5c`: `apply-config.sh`
applies route ids `routes/v1-api`, `routes/mcp-shim`, `routes/v1-x402-pay`, `routes/v1-x402-read`,
`routes/well-known-x402` (lines 103-108) and `--dry-run <dir>` renders them;
`tests/unit/kubernetes/x402Edge.test.ts` pins `mcp-shim.json` by sha (line 26), asserts no
`__INGRESS_CIDR__` in it (line 102), "exactly five routes" (line 114-116) and the dry-run file set
(line 123); `kubernetes/base/kustomization.yaml` lists the route files for the `apisix-config`
ConfigMap (lines 22-31). APISIX `vars` ops: `~~` regex (case-sensitive), `~*` case-insensitive,
`!` negation, as already used by the x402 routes.

### 10.1 Changes

1. **`routes/mcp-shim.json` becomes the keyless catch-all** (route id `routes/mcp-shim` unchanged, so
   etcd is updated in place and no stale route survives): same `uris`/`methods`/`cors`/`request-id`/
   `prometheus`/upstream; add `real-ip` `{source: http_x_forwarded_for, trusted_addresses:
   [__INGRESS_CIDR__], recursive: true}` (identical to the x402 routes); `limit-count` **60/min**
   on `remote_addr` (post real-ip), same redis policy and JSON-RPC `rejected_msg`; no `vars`
   (anything without a valid bearer, including CORS preflights and non-Bearer schemes, lands here).
   `desc` ≤ 256 chars.
2. **New `routes/mcp-shim-keyed.json`** (id `routes/mcp-shim-keyed`): a copy with `priority: 10`,
   `vars: [["http_authorization", "~*", "^bearer\\s+\\S"]]`, `limit-count` **1200/min** on
   `remote_addr` with `real-ip`; everything else identical. A `ct_` bearer is "keyed" here (per-IP
   backstop only; the token's own limits apply downstream on `v1-x402-read`).
3. **`apply-config.sh`**: add `apply "routes/mcp-shim-keyed" "$(route_file mcp-shim-keyed.json)"`
   after `routes/mcp-shim` (six routes; the dry-run renders six files). **`kubernetes/base/
   kustomization.yaml`**: add `apisix/routes/mcp-shim-keyed.json` to the `apisix-config`
   ConfigMap (the only `kubernetes/base` file outside `apisix/` touched; it is the route's
   delivery path, not a new resource).
4. **`tests/unit/kubernetes/x402Edge.test.ts`** (R8): replace the `mcp-shim.json` sha pin with
   structural assertions (keyless: no `vars`, `real-ip` present, 60/min, `rejected_msg` JSON-RPC;
   keyed: `priority 10`, the bearer `vars`, 1200/min, `real-ip`); the placeholder count for
   `mcp-shim*.json` becomes exactly one `__INGRESS_CIDR__` each and zero `__GATEWAY_SECRET__`
   (the shim routes never inject the gateway secret); "exactly six routes" with the new id in
   order; dry-run file set gains `mcp-shim-keyed.json`; the ConfigMap render (line ~210) lists
   both shim route files; keyed and keyless shim routes are disjoint (the `vars` regex is the only
   difference, like the pay/read test at line 80). `v1-api.json` stays byte-for-byte pinned.
5. **Compose**: `docker/edge/nginx.conf` already forwards `X-Forwarded-For` on `/mcp`; no change.
   `APISIX_TRUSTED_INGRESS_CIDR` default `172.16.0.0/12` covers the edge container; no change.
6. **Docs**: `CLAUDE.md` MCP shim "Routing" paragraph (two routes, per-client real-ip, limits,
   `apply-config.sh` applies six); `mcp-shim/README.md` one line.

### 10.2 Verification (builder, compose)

`apply-config.sh --dry-run <dir>` renders six files with the CIDR substituted in both shim routes.
With the stack up: 61 keyless `tools/list` POSTs to `edge:8080/mcp` within a minute → the 61st is
429 with the JSON-RPC body; a keyed `tools/list` (any bearer) in the same minute still 200 (separate
bucket); a keyless `transcribe` call still reaches the shim and returns the PaymentRequired result
through the full path (edge → apisix → shim → apisix → api-service). Paste the apisix access-log
line showing the resolved client address for one keyless request.

### 10.3 Done

Root suite at the T1 bar with the updated edge test (no other root change); mcp-shim untouched
(`git diff --stat -- mcp-shim` empty); diff confined to `kubernetes/base/apisix/routes/`,
`kubernetes/base/apisix/apply-config.sh`, `kubernetes/base/kustomization.yaml`,
`tests/unit/kubernetes/x402Edge.test.ts`, `CLAUDE.md`, `mcp-shim/README.md`; committed; handed to
review with the head sha.

### 10.4 Deploy inputs (lead's checklist)

Routes only: re-apply the overlay (ConfigMap `apisix-config` changes), `kubectl -n rag-widget delete
job apisix-configure --ignore-not-found`, re-apply; **no** gateway pod restart (static `config.yaml`
unchanged) and no api-service or shim image. Live check: `tools/list` keyless and keyed through
`https://llmexpert.io/mcp`; 61 keyless calls → 429 from the 61st; the keyed call unaffected.

### 10.5 Lead clearance of the P3 plan (2026-10-18 18:10Z)

§10 **cleared as written**. Notes for the record: keeping route id `routes/mcp-shim` as the keyless
catch-all is the right way to avoid a stale etcd route; the keyed route's bearer regex is the only
difference between the two, so the disjointness test mirrors the pay/read one; the `kustomization.yaml`
touch is the route's delivery path and is in scope. Deploy per §10.4 is routes-only (no gateway restart,
no images). Queue P3 on the P2 handoff head when P2 clears review.

## 12. T4-P4 plan: discovery (planner draft; branch `feat/t4-discovery` on the P3 handoff head)

Rulings applied: R9 as amended in §7 (the rig prepares `server.json`, publishes nothing, verifies
nothing against DNS; the name `io.llmexpert/transcription` is tentative and the owner decides name
and DNS at P4 time; the MCP-type Bazaar entry is deferred). Facts: the registry schema
`https://static.modelcontextprotocol.io/schemas/2025-12-11/server.schema.json` is served (HTTP 200,
GitHub Pages); `SERVER_VERSION` is `0.1.0` in `mcp-shim/src/mcpServer.ts:16` and `package.json`;
§3g erratum: the official publisher is the GitHub-released `mcp-publisher` binary, not the npm
package of that name.

### 12.1 Changes

1. **`mcp-shim/registry/server.json`**: `$schema` = the 2025-12-11 schema URL; `name:
   "io.llmexpert/transcription"` (tentative, with a comment line in the README, not in the JSON,
   naming the GitHub-namespaced fallback); `title: "LLMExpert transcription"`; a one-sentence
   `description` (YouTube transcription + collection Q&A over MCP; API key or x402 USDC payments);
   `version` = the shim version; `websiteUrl: "https://llmexpert.io"`; `remotes: [{type:
   "streamable-http", url: "https://llmexpert.io/mcp", headers: [{name: "Authorization",
   description: "Bearer <llmexpert /v1 API key> or a ct_ collection token. Optional: transcribe and
   query_collection accept x402 USDC payments without a key.", isRequired: false, isSecret: true}]}]`.
   No `packages`, no values for secret headers, nothing else the schema does not define.
2. **`mcp-shim/registry/server.schema.json`**: the 2025-12-11 schema vendored verbatim with a
   `README.md` line giving the source URL, retrieval date and sha256 (so the test is offline and
   the drift is visible). `ajv` (+ `ajv-formats` for `uri`) as mcp-shim **devDependencies**.
3. **Version bump**: `mcp-shim/package.json` and `SERVER_VERSION` → `0.2.0` (T4 surface: 13
   tools, paid MCP). `server.json.version` must equal `SERVER_VERSION`.
4. **Tests** (`mcp-shim/tests/registry.test.ts`): `server.json` validates against the vendored
   schema; `version === SERVER_VERSION`; `remotes[0].url === 'https://llmexpert.io/mcp'` and
   `type === 'streamable-http'`; every `isSecret` header has no `value`; the `name` matches the
   registry grammar (`^[a-z0-9.-]+/[a-z0-9._-]+$`-style per the schema's own pattern, taken from
   the vendored file, not hand-written). `initialize` through the harness reports `0.2.0`.
5. **`mcp-shim/README.md` "Listing" section** (owner-executed; the rig does none of it): install
   the official `mcp-publisher` from the modelcontextprotocol/registry releases (never the npm
   package `mcp-publisher`); `cd mcp-shim/registry`; `mcp-publisher login dns --domain llmexpert.io`
   (prints the apex TXT record `v=MCPv1; k=ed25519; p=…` to add at the registrar; the private key it
   generates stays with the owner) **or** `mcp-publisher login github` for the
   `io.github.<owner>/…` fallback (then rename `name` to match); `mcp-publisher publish`. Note the
   registry's limits: one remote URL per server name; the remote must be publicly reachable (it
   is, through `/mcp`); no paid/x402 field exists, so the description carries that fact.
6. **Bazaar paragraph** in the same README section: the HTTP resources (`/v1/transcribe`,
   `/v1/collections/{id}/query`) are catalogued automatically by the CDP facilitator after a
   settled mainnet payment carrying `extensions.bazaar` (T3), checked read-only with the CDP
   discovery listing (`GET …/x402/discovery/resources`, cited in `T3_BASELINE.md` §2); a distinct
   MCP-type entry for the shim's tools is **not** part of T4 (R9) because the facilitator's
   attribution for a settle that arrives through `/v1` is unconfirmed (§3g); if wanted later it is
   a `/v1` ruling.
7. **No change** to `/.well-known/x402`, routes, overlay or `/v1`.

### 12.2 Done

mcp-shim lint 0/0, jest 0 failed with `registry.test.ts`, build 0; diff confined to `mcp-shim/`
(`registry/`, `package.json`, `package-lock.json`, `src/mcpServer.ts` version, `README.md`); no
network in tests; nothing published, no DNS record created, no account used; committed; handed to
review with the head sha.

### 12.3 Deploy and after

Ships with the next shim image (only `serverInfo.version` changes at runtime). Owner's listing act
happens after the shim with P2/P3 is live and the lead's Inspector check against
`https://llmexpert.io/mcp` passes (§3d), on the owner's chat approval (hard stop).

### 12.4 Lead clearance of the P4 plan (2026-10-18 18:14Z)

§12 **cleared as written**. The vendored schema with recorded sha keeps the test offline and drift
visible; `0.2.0` is the right version for the T4 surface; the README's listing section is owner-executed
and the rig publishes nothing (hard stop in `CLAUDE.local.md`). The §3g erratum (npm `mcp-publisher` is
unrelated; use the modelcontextprotocol/registry release binary) must stay in the README verbatim.
Owner decisions deferred to listing time: name (`io.llmexpert/transcription` with an apex TXT record,
or the GitHub-namespaced fallback) and whether to list at all. Queue P4 on the P3 handoff head when P3
clears review.

### 8.5 §8.4 amended on the builder's evidence (2026-10-18 18:20Z)

An unfunded key is refused by the facilitator at **verify**, so `/v1` answers a fresh 402 with no
`PAYMENT-RESPONSE` (T3 §25c check 8 showed the same), and the correct MCP result is a fresh
PaymentRequired with **no** `_meta` receipt. §8.4's "refused-settle shape" is not reachable without
funds; that translation is harness-tested (§8.1 item 8) and that is the accepted evidence. The compose
keyless `transcribe` needs `YOUTUBE_API_KEY` from `.env`, which the lead does not read, so the lead's
funded compose run is withdrawn; the settled-path evidence for paid MCP is the post-deploy mainnet
check (R5): one keyless `query_collection` at $0.05 and, if the owner wants the full path, one keyless
`transcribe` at $0.10 from the throwaway buyer.

## 11. T4-P2 closed (lead, 2026-10-18 18:25Z)

`feat/t4-paid-mcp` @ `aef494f` (code `1dfdc3d` = P2 `054d6d0` + two reworks on P1's `d9c3cbc`).
Paid MCP per R1–R7: `_meta['x402/payment']` → `PAYMENT-SIGNATURE`, 402 PaymentRequired → `isError` +
`structuredContent`, receipts in `_meta['x402/payment-response']`, 409/502/503 problem bodies never
carry `accepts`, `X-Forwarded-For` forwarded verbatim, `payable` only on `transcribe` and
`query_collection`; `scripts/x402/mcp-buyer.ts` added; `@x402/core`/`@x402/mcp` 2.28.0 exact.

Reworks (both reviewer-found, redaction bar): 1) `247716b` buyer failure lines through the scoped
redactor (both scripts; the T3 `buyer.ts` had the same outer-catch pattern); 2) `1dfdc3d` the encoded
`PAYMENT-SIGNATURE` header form is redacted too, and earlier signatures are kept across payment
callbacks. Reviewer: 3/3 leak controls pass, root 1829/13/0, lint 0/1168, shim 44/0, build 0, clean
installs, production lock unchanged. Lead's independent run (throwaway worktree at `1dfdc3d`): root
jest 1829 passed / 13 skipped / 0 failed, lint 0 errors / 1168 warnings; shim jest 44/0, lint 0,
build 0. Builder's compose evidence per §8.5 (verify-refusal PaymentRequired without receipt;
`query_collection` 402 path live; `transcribe` 402 path harness-only). **Closed.**

Settled-path evidence is post-deploy on mainnet (R5/§8.5). P3 proceeds on `aef494f`.

## 13. T4-P3 closed (lead, 2026-10-18 18:40Z)

`feat/t4-edge` @ `370e6ce` (code `4e9d4f8`, one commit on P2's `aef494f`). `routes/mcp-shim.json` is
the keyless catch-all (real-ip on `10.42.0.0/24`, 60/min per client); new `routes/mcp-shim-keyed.json`
(priority 10, bearer `vars`, real-ip, 1200/min); `apply-config.sh` applies six routes; kustomization
ConfigMap entry; `x402Edge.test.ts` structural assertions (R8). Builder compose: 61st keyless → 429,
keyed bucket separate, full-path PaymentRequired, real-ip resolves the client on both hops. Reviewer:
root 1834/13/0, lint 0/1168, build 0, 7/7 independent rate/bearer/IP controls.

Lead's independent runs (throwaway worktree at `4e9d4f8`): dry-run render with placeholders set gives
six files and both shim routes carry the ruled fields (verified by reading the rendered JSON). Root
jest: **first run 3 failed / 1831 passed** (the suite names were not captured by the lead's filter;
`x402Edge.test.ts` passed in that run); second and third runs 1834 passed / 13 skipped / 0 failed with
full output saved (`p3-jest3.log`, no FAIL lines). Lint 0 errors / 1168 warnings. The first-run
failures are recorded as a failure, not dismissed: they were not in the kubernetes suite, did not
recur in two clean runs, and match the load-sensitive pattern seen at T3 §25 when suites run
concurrently on this machine. **Closed** on the reviewer's clean run plus two clean lead runs; the
lead will capture suite names on any future first-run failure.

Finding carried to the plan's open items: APISIX `limit-count` wraps `rejected_msg` in
`{"error_msg": …}` (all routes, since M4). P4 proceeds on `370e6ce`.

## 14. T4-P4 closed; T4 code complete (lead, 2026-10-18 18:45Z)

`feat/t4-discovery` @ `4f9cd70` (P4 `c29397a` + README rework `609ef7a` + gitignore guard `4f9cd70`,
on P3's `370e6ce`; `mcp-shim/` only). `mcp-shim/registry/server.json` (`io.llmexpert/transcription`,
tentative; `0.2.0`; `streamable-http` remote `https://llmexpert.io/mcp`; optional secret
`Authorization` header; 84-char description under the schema's 100 cap) validates offline against the
vendored 2025-12-11 schema (reviewer: byte-equal to upstream by sha). Rework 1 (reviewer-found, docs
only): the DNS login needs an owner-generated key and apex TXT record first (publisher CLI source:
no key generation), and each remote URL belongs to one server name. Reviewer: shim 50/0, lint 0/0,
build 0, registry controls 6/6; no login/DNS/publish by anyone. Lead's independent run (throwaway
worktree at `4f9cd70`): shim jest 6 suites / 50 passed / 0 failed, lint 0, build 0; diff outside
`mcp-shim/` empty; head differs from the reviewed `609ef7a` only by `mcp-shim/.gitignore`; README
carries the §3g erratum ("Never `npx mcp-publisher`"). **Closed.**

**T4 code complete:** `feat/t4-discovery` @ `4f9cd70` contains P1–P4 (13 tools, paid MCP, keyed/keyless
routes, registry manifest). Deploy per `T4_DEPLOY_CHECKLIST.md` on the owner's word. Owner decisions
after deploy: list in the registry or not; name/DNS.

## 15. T4 deployed (lead, 2026-10-18 22:50Z)

Run per `T4_DEPLOY_CHECKLIST.md` on the owner's "deploy" (chat). The owner added in the same turn:
"there is dashboard reskin work that needs to be deployed as well" — the reskin rode along in the
api-service image (§15.3).

### 15.1 What shipped

| item | source | live |
|---|---|---|
| mcp-shim | `feat/t4-discovery` @ `a53e4f2` (code `4f9cd70`), built in a throwaway worktree | `llmexpert.local/mcp-shim:latest` index `1f50b403…`, running image `sha256:5aed6ade…`, pod `mcp-shim-7fcfcc74fc-wxxnl` |
| APISIX routes | same branch, `kubectl apply -k kubernetes/overlays/k3s` | only the `apisix-config` ConfigMap differed (`kubectl diff -k`); configure Job applied six routes (`v1-api`, `mcp-shim`, `mcp-shim-keyed`, `v1-x402-pay`, `v1-x402-read`, `well-known-x402`); **no gateway restart** (apisix-gateway pod age 23h before and after) |
| api-service (§27 follow-up + reskin) | `feat/dashboard-reskin` @ `5b9d6c8` = `main` `f46bc5c` + 5 reskin commits + lead ingress commit | running image `sha256:e3ef71f2…`, pod `api-service-f58d49477-pzpff`; init `run-migrations`: "Migrations complete." (none new) |
| Ingress | `rag-widget-ingress` | two paths added: `/fonts` (Prefix) and `/llmexpert-brain.svg` (Exact) → api-service; applied as a rendered single-object diff (the rest of the overlay from that branch would have reverted the T4 routes) |

Rollback tags on the node before anything moved: `mcp-shim:pre-t4` (= the M4 image
`sha256:01393ac3…`), `api-service:pre-t4` (= the T3 image, `sha256:b4201e86…` index / `8c48cfb2…` running).

### 15.2 Live checks

| # | check | result |
|---|---|---|
| 1 | keyless `initialize` + `tools/list` | **pass** — `serverInfo.version 0.2.0`, 13 tools (`query_channel … query_collection`) |
| 2 | keyed `quote` (fresh key `t4-live` on the fixture user, deactivated after; plaintext deleted) | **pass** — result with `quote_id`, price 0.10 |
| 3 | keyless `transcribe` → PaymentRequired | **pass** — `isError`, no `_meta`, `accepts[0]`: `eip155:8453`, 100000 atomic, USDC `0x8335…2913`, pay-to `0xE833…6B30` |
| 4a | paid `transcribe --poll` from the throwaway buyer (mainnet, $0.10) | **pass** — `x402/payment-response` `success:true`, tx `0xe9271350a545f9b64838da234389ad4a197c352cae96727c67c9b91fe4e88a04` (block 52786737, USDC Transfer 100000 buyer → pay-to, verified by `eth_getTransactionReceipt` on `mainnet.base.org`); job `75b4c854` completed; collection `d7a35b6c`; transcript read back |
| 4b | paid `query_collection` ($0.05) | **pass** — tx `0x8d784f83cc4baf82e3a6b6d18c830d082533939d596bd05c50c82a48f9ce9c87` (block 52786750, Transfer 50000); answer + citations returned |
| 4c | replay of the paid query payload (recorded through a local proxy, re-POSTed verbatim) | **pass** — `isError` result, text "HTTP 409 Conflict. This payment authorization was already presented", `structuredContent.payment_status: settled`, `payment_id a3491382…`, no `accepts`, no `_meta`; no second Transfer |
| 4d | balances (USDC `balanceOf`) | buyer 0.90 → **0.75**; pay-to 1.10 → **1.25** (+0.15 exactly) |
| 5 | `ct_` reads through the shim | **pass** — the `--poll` leg reconnected with the collection token as bearer: `get_status` 200, `get_transcript` 200 (proxy record: `authz=present`, keyless route) |
| 6 | rate limit, 61 keyless `tools/list` in one minute | **pass** — 60 × 200, request 61 → 429 (body wrapped in `error_msg`, known); keyed `tools/list` in the same minute 200 |
| 7 | keyed MCP unchanged | **pass** — `list_channels` 200 (data), `get_usage` 200 (period, ingest block) |
| 8 | logs | **pass with a caveat** — shim and api-service logs (15 min): 0 hits for signatures, `ct_` tokens or `llm_live_` secrets. The shim writes **no per-request access log** (only its startup line), so "X-Forwarded-For seen by the shim" was verified at the gateway instead: 22 `/mcp` access-log lines carry the lead's public address `47.222.199.62` as the client (real-ip resolved), not the ingress pod IP; check 6 is the functional proof the limit keys on that address |
| 9 | reconcile CLI in the image | **pass** — `node dist/scripts/x402-reconcile-credit.js` prints usage (exit 2); dry-run `--payment a3491382…` resolved the live DB row (settled, nonce, tx, window) and refused: "status is settled; only an unknown or a stale verified payment is reconciled" (exit 1). This closes T3 §25c #10 as far as a real row allows; the `unknown`/stale branch is still unexercised (no such row exists) |
| post-rollout | keyless `transcribe` after the api-service restart | PaymentRequired on `eip155:8453`; `/.well-known/x402` 200 |

### 15.3 Dashboard reskin ride-along (owner instruction, outside T4 scope)

`feat/dashboard-reskin` (owner's worktree `rag-widget-reskin/`, 5 commits `d5de6e4..10910bb`, 34 files,
`src/components`, `src/views`, `public/`), 0 behind `main`. Lead verification in that worktree: lint
0 errors / 1168 warnings (baseline), jest 116 suites / 1820 passed / 0 failed / 13 skipped. Gap found
before shipping: the branch self-hosts Geist/PT Mono under `/fonts/` and uses `/llmexpert-brain.svg`,
both under the ingress `/` catch-all → frontend (404 at the edge). Lead commit `5b9d6c8` adds the two
paths to both ingress files (`kubernetes/ingress.yml`, `kubernetes/overlays/production/ingress-prod.yaml`,
CRLF preserved); applied live. Live after rollout: `/fonts/geist-latin-400-normal.woff2` 200 `font/woff2`,
`/llmexpert-brain.svg` 200, `/css/main.css` 200, `/dashboard` 200 with the font preload and favicon
markers. Rendered dashboard checked by the owner in a browser 2026-10-18: "everything looks good there".

Build note: the first api-service build from the owner's worktree failed at `COPY . .` ("cannot replace
to directory /app/node_modules with file") because that worktree's `node_modules` is a symlink to the
shared tree; `k3s-push-image.sh` then re-imported the unchanged T3 image and restarted api-service once
(same digest `8c48cfb2…`, no effect). Rebuilt from a throwaway worktree at `5b9d6c8` and pushed.

### 15.4 Open after this deploy

- Merge/push on the owner's "push": `feat/t4-discovery` → `main`; `feat/dashboard-reskin` (incl.
  `5b9d6c8`) → `main`; platform docs.
- Owner decisions: registry listing (README "Listing"), name/DNS. Rig publishes nothing.
- Artifacts left: mainnet collection `d7a35b6c` / job `75b4c854` on the shadow user `x402+8453.0xedba…`;
  key `t4-live` (inactive) on the fixture user.
- Shim has no access log: if per-request client-address evidence is wanted at the shim, that is a
  small P-follow-up (not planned).

**Pushed (owner "push", 22:58Z):** rag-widget `main` `f46bc5c` → `a53e4f2` (T4, fast-forward) → `9669699` (merge of `feat/dashboard-reskin` @ `5b9d6c8`, 36 files, clean); branches pushed too. Platform docs `main` = this commit's parent `996c82c` and this one. **T4 complete.**

## 16. Listed in the official MCP Registry (owner-approved, lead-executed, 2026-10-18 23:17Z)

Owner approval in chat ("ok lets do the mcp registry"), name `io.llmexpert/transcription` via DNS.
Pre-check (read-only): no `llmexpert` entry and no other server using `https://llmexpert.io/mcp`.
Steps: `mcp-publisher` 1.8.1 (Homebrew); Ed25519 key generated with Homebrew OpenSSL 3 into
`~/.config/llmexpert/mcp-registry-ed25519.pem` (mode 600, outside every repo; the private key was
never printed or logged); the owner added the apex TXT `v=MCPv1; k=ed25519; p=tOafjwqo…QfBc=` at
Namecheap (authoritative after 40 s, public resolvers immediately after); `mcp-publisher login dns`
(key read from the file into a shell variable, output redacted) → "Successfully logged in";
`mcp-publisher publish` from `mcp-shim/registry` → "Server io.llmexpert/transcription version 0.2.0".
Verified read-only: `GET /v0.1/servers?search=llmexpert` returns the entry, status `active`,
`publishedAt 2026-10-18T23:17:17Z`, `isLatest true`, the manifest byte-equal in content. Repo
untouched (`git status` clean); the publisher's session token lives in `~/.config/mcp-publisher`.
Next version bumps: edit `version` in `server.json` and `SERVER_VERSION` together (test enforces),
then the owner re-runs login + publish. Key rotation: new key → replace the apex TXT → login.
