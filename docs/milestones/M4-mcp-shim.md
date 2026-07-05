# Milestone 4: Thin, stateless MCP shim over `/v1`

> Hand this file to a coding AI session with access to the `llmexpert-platform`
> repo. Depends on [M1](./M1-v1-read-query.md)–[M3](./M3-apisix-gateway-relocation.md).
> See [`README.md`](./README.md).

Expose the `/v1` API to AI agents over the **Model Context Protocol (MCP)** with a
**thin, stateless shim** (B6). The shim maps a small set of MCP tools 1:1 onto `/v1`
endpoints, forwards the caller's API key, and holds **no auth or business logic** —
all enforcement (key validation, action scope, rate-limit, spend pre-gate, channel
authz) already happens in the `/v1` path built in M1–M3.

## Read these first (conform to them)
- `ARCHITECTURE_DIAGRAMS.md` → the **"MCP Shim — Thin JSON-RPC→REST"** section and
  **B6** in "Open Decisions & Gaps" (tools-only, stateless Streamable HTTP, reuse key
  auth, HPA-friendly, promote-to-full-server trigger).
- `openapi/openapi-v1.yaml` — the source of the tool input schemas and the endpoints
  each tool maps to. Keep tool schemas derived from / consistent with this contract.
- The **M3 gateway setup** (`rag-widget` branch `feat/v1-m3-apisix-gateway`: APISIX +
  compose) — MATCH how M3 wired routing, services, and deployment (compose/Vultr).

## Goal
An MCP client (e.g. Claude or a custom agent) connects to `/mcp`, lists tools, and
calls them with an API key; each tool call becomes a `/v1` request routed through the
gateway, so the existing enforcement applies unchanged. The shim is a plain stateless
service — horizontally scalable, no session affinity, no SSE.

## Key design decision (keep it thin)
The shim is **just another `/v1` client**. It:
- speaks MCP (JSON-RPC 2.0 over **stateless Streamable HTTP** — no server-managed
  session, no SSE);
- translates a `tools/call` into the corresponding `/v1` HTTP request;
- **forwards the caller's API key** and sends the request **to `/v1` through the
  gateway** (so M1–M3 auth/scope/rate-limit/spend/channel-authz run exactly once);
- returns the `/v1` result as MCP content, mapping `/v1` errors to MCP/JSON-RPC
  errors.

It must NOT: re-implement auth, call the API service directly (that would bypass the
gateway enforcement and the M3 trust boundary), hold a database/Redis connection, or
keep per-session state.

## In scope
1. **A new small service** (`mcp-shim/`) — recommend TypeScript/Node using the
   official MCP SDK's **stateless Streamable HTTP** server. No DB, no Redis, no
   business logic. Config: the `/v1` base URL (the gateway address) + timeouts.

2. **MCP protocol surface (tools only):**
   - `initialize` → advertise capabilities: `tools` only (no resources/prompts/
     sampling).
   - `tools/list` → the six tools below, each with an `inputSchema` derived from
     `openapi-v1.yaml`.
   - `tools/call` → map to the `/v1` request, forward the key, return content.
   - Stateless: no session id required; each request independent.

3. **Tools → `/v1` mapping** (require the same scopes as REST):
   - `query_channel` → `POST /v1/query` (`query`)
   - `list_channels` → `GET /v1/channels` (`read`)
   - `list_sources` → `GET /v1/channels/{id}/sources` (`read`)
   - `get_source` → `GET /v1/sources/{id}` (`read`)
   - `add_source` → `POST /v1/channels/{id}/sources` (`write`; `document`/`website`
     still return `501` from `/v1`, surfaced as a tool error)
   - `get_usage` → `GET /v1/usage` (`read`)

4. **Auth pass-through**: read the API key from the MCP request's `Authorization`
   header (define the exact scheme, e.g. `Bearer <key>`), and re-send it to `/v1` as
   `X-API-Key`. The shim never inspects or validates the key itself.

5. **Error mapping**: `/v1` `problem+json` responses (`401/402/403/404/429/501`) map
   to MCP tool errors / JSON-RPC errors with the message and status preserved, so the
   agent sees a meaningful failure (e.g. over-budget `402`, scope `403`).

6. **Routing & deployment** (match M3): NGINX ingress `/mcp` → APISIX → `mcp-shim`
   (new `mcp-shim-svc`); the shim calls `/v1` back through the gateway. The APISIX
   `/mcp` route should NOT double-apply per-key rate-limit/spend (enforcement happens
   on the downstream `/v1` call) — keep it to routing + coarse protection +
   correlation id. Provide k8s manifests and/or the docker-compose service consistent
   with M3, plus local compose wiring.

7. **Tests**: `initialize` + `tools/list` return the six tools; `query_channel` with
   a valid key returns an answer; a `read`-only key calling `add_source` surfaces the
   `/v1` `403`; over-budget surfaces `402`; `add_source` with `type: document`
   surfaces `501`; two concurrent requests succeed with no shared state (statelessness
   / no affinity).

## Out of scope (do NOT build)
MCP `resources` / `prompts` / `sampling` / subscriptions; stateful sessions or SSE;
MCP-native OAuth; Auth0 M2M/device-code; any new `/v1` endpoints or business logic;
SDK/CLI. If any of these become necessary, that is the "promote to a full stateful
MCP server" milestone — not this one.

## Acceptance criteria
- An MCP client can `initialize`, `tools/list` (six tools), and `tools/call` each
  tool; results match calling `/v1` directly.
- The shim forwards the key and routes through the gateway; it contains no auth,
  DB, Redis, or business logic (verified by inspection) — all enforcement decisions
  come from `/v1`.
- `/v1` errors (`401/402/403/404/429/501`) surface as meaningful MCP errors.
- The service is stateless: no session store, no affinity; concurrent requests across
  replicas succeed. `/mcp` does not double-charge rate-limit/spend.
- Deployment matches M3 (manifests and/or compose); local compose brings up
  ingress → APISIX → mcp-shim → `/v1`; `npm run build` / `lint` / `test` pass.

## Suggested order
Scaffold the stateless MCP Streamable-HTTP server → define the six tools + input
schemas from the OpenAPI → implement `tools/call` → `/v1` mapping with key
pass-through → error mapping → APISIX `/mcp` route + service + ingress (match M3) →
local compose wiring → tests (protocol + auth/scope/error surfacing + statelessness).
Commit in logical increments.
