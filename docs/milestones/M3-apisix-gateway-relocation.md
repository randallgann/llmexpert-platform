# Milestone 3: Relocate `/v1` edge enforcement to self-hosted APISIX

> Hand this file to a coding AI session with access to the `llmexpert-platform`
> repo. Depends on [M1](./M1-v1-read-query.md) + [M2](./M2-v1-write-redis-pregate.md).
> See [`README.md`](./README.md). This is an **infrastructure-heavy** milestone
> (Kubernetes + gateway config) — pace it accordingly.

Milestones 1–2 built the `/v1` API and enforced key-auth, action scopes,
rate-limiting, and the Redis spend pre-gate as **Express middleware inside the
`rag-widget` API service**. This milestone **relocates those coarse edge concerns to
a self-hosted APISIX gateway** (B2), in front of the API service — without deleting
the app logic, which becomes the auth source of truth via a forward-auth endpoint.

## Read these first (conform to them)
- `ARCHITECTURE_DIAGRAMS.md` → "Open Decisions & Gaps": **B2** (APISIX self-hosted,
  data plane in-cluster + etcd config store), **B4** (enforcement split: gateway =
  coarse, app = fine-grained channel authz), **B5** (Redis pre-gate), and the
  "Kubernetes Deployment Architecture", "API Gateway", and "Deployment Options"
  diagrams (they show APISIX + etcd + Redis + the `/v1` routing).
- `openapi/openapi-v1.yaml` — the contract does not change; error codes
  (`401/402/403/429`) must still be produced (now some at the gateway).
- `rag-widget/CLAUDE.md` and the existing `rag-widget/kubernetes/*` manifests
  (e.g. `ingress.yml`) — MATCH the repo's k8s conventions and ops patterns.

## Goal
A `/v1` request enters NGINX ingress → **APISIX** → `api-service`. APISIX
authenticates the key (via a forward-auth call to the app), enforces the action
scope + rate limit + spend pre-gate at the edge, and rejects early; on success it
forwards the request with **trusted principal headers**. The API service stops
re-authenticating and only enforces fine-grained **channel** authorization. The
trust boundary is secured so principal headers cannot be spoofed by hitting the app
directly.

## Key design decision (do NOT use APISIX built-in key-auth)
Our API keys are **dynamic, in Postgres, with per-key channel scoping** — APISIX
consumers/`key-auth` can't model that. Use APISIX **`forward-auth`**: APISIX calls a
lightweight internal endpoint in the API service that reuses the M1/M2 logic
(deterministic key lookup, active/expiry, action-scope check, Redis spend pre-gate)
and returns `200` + principal headers or `401/402/429`. This keeps the app as the
single source of truth and reuses existing code rather than porting it to Lua. (A
custom Lua/ext plugin or result caching is a later optimization, not this milestone.)

## In scope
1. **Cluster components** (manifests matching repo conventions; Helm values are fine
   if consistent), plus local `docker-compose`:
   - **APISIX** data-plane Deployment (+ HPA), `apisix-gateway-svc`.
   - **etcd** StatefulSet (+ svc) as APISIX's config store.
   - **Redis** Deployment/StatefulSet (+ svc) — the cluster gains Redis here (M2 used
     it only in local dev). The spend/rate counters from M2 now live here.
   - Secrets via k8s `Secret` (no secrets in manifests).

2. **Routing**: NGINX ingress routes `/v1` (and reserve `/mcp` for M4) to
   `apisix-gateway-svc`; APISIX routes to `api-service`. Session/dashboard `/api`
   traffic keeps going straight to `api-service` (unchanged).

3. **APISIX config (declarative, version-controlled — not hand-edited etcd):**
   route(s) for `/v1/*` with plugins: `forward-auth` → the app auth endpoint,
   `limit-count` (Redis policy) for `rate_limit_per_minute` → `429`, `proxy-rewrite`
   as needed, `cors`, `request-id` (propagate a correlation id), and
   `prometheus`/access logs.

4. **Forward-auth endpoint** in the API service (internal-only, e.g.
   `GET /internal/v1/authenticate`): reuse the M1 key service + M2 spend pre-gate.
   Returns `200` with principal response headers (`X-LLM-Owner`, `X-LLM-Scopes`,
   `X-LLM-Channels` or an `all` marker, `X-LLM-Key-Id`) or `401` (bad key) / `402`
   (over budget / wallet debt) / `429` (rate — if not handled by `limit-count`).

5. **App trust mode**: a config flag (e.g. `V1_TRUST_GATEWAY_AUTH`). When on, `/v1`
   controllers **trust the APISIX-injected principal headers** and skip re-auth,
   still enforcing fine-grained channel authorization via `authorizeChannelAccess`.
   When off, the M1/M2 in-process middleware runs (dev / no-gateway). Additive and
   reversible — do not delete the M1/M2 path.

6. **Trust boundary (critical)**: the app must accept principal headers ONLY from
   APISIX. Enforce with BOTH a shared secret header injected by APISIX (verified by
   the app) AND a Kubernetes `NetworkPolicy` restricting `/v1` upstream traffic to
   the APISIX pods. A direct-to-app `/v1` request with spoofed headers must be
   rejected.

7. **Observability**: APISIX access logs + Prometheus metrics; propagate a
   correlation/request id from the gateway through to the app (aligns with the
   telemetry work in `CHATCOPILOT_TELEMETRY.md`).

## Out of scope (do NOT build)
The MCP shim (M4 — just reserve the `/mcp` ingress path); Auth0 M2M / OIDC (Phase 2
— note APISIX `openid-connect` is where it will later plug in alongside forward-auth);
changes to the `/v1` request/response contract or the write pipeline; SDK/CLI;
developer portal; APISIX Enterprise/Konnect.

## Acceptance criteria
- A `/v1` request through APISIX is authenticated, action-scope-checked,
  rate-limited, and spend-gated **at the edge**, then reaches `api-service` with
  trusted principal headers; the app enforces channel authz and does NOT re-auth.
- Invalid key → `401`, over-rate → `429`, over-budget → `402` — produced at/least
  before the app's business logic runs.
- **Direct-to-app `/v1`** (bypassing APISIX) with forged principal headers is
  rejected (shared-secret + NetworkPolicy verified by test).
- APISIX config is declarative and version-controlled (etcd is populated from it,
  not hand-edited); k8s manifests apply cleanly; local `docker-compose` brings up
  ingress → APISIX → app → Redis → etcd end-to-end.
- Standalone no-gateway mode still works (`V1_TRUST_GATEWAY_AUTH=off` runs the M1/M2
  middleware); `npm run build` / `lint` / `test` pass for the app changes.

## Suggested order
etcd + APISIX + Redis manifests (and docker-compose) → ingress routing to APISIX →
app forward-auth endpoint (reuse M1/M2) → APISIX route + forward-auth + limit-count
config → app trust-mode flag + principal-header handling → trust boundary
(shared secret + NetworkPolicy) → correlation id + Prometheus → end-to-end test
through the gateway + the bypass-rejection test. Commit in logical increments.
