# Programmatic `/v1` API — Implementation Milestones

Sequenced implementation plan for the programmatic API layer whose design is
captured in [`../../ARCHITECTURE_DIAGRAMS.md`](../../ARCHITECTURE_DIAGRAMS.md)
("Programmatic Layer — Decisions & Implementation Status", blockers B1–B6) and
the contract in [`../../openapi/openapi-v1.yaml`](../../openapi/openapi-v1.yaml).

Each milestone is written as a **self-contained prompt** to hand to a coding AI
session (point it at this repo so it can read the referenced docs). They are
scoped to be ambitious but reachable in a single focused session, and ordered so
each builds on the last.

**Status: M1–M4 complete.** All four milestones are implemented, merged to
`rag-widget` `main`, deployed to the Vultr cluster, and live-validated end-to-end
at `https://llmexpert.io/v1` and `/mcp`.

| # | Milestone | Scope | Status |
|---|-----------|-------|--------|
| M1 | [`v1` read + query](./M1-v1-read-query.md) | API-key auth, channel-scoped authz, read endpoints, `POST /v1/query`, DB-based cost governance | ✅ implemented · merged to `main` · deployed to Vultr (live-validated 2026-07-03) |
| M2 | [`v1` write + Redis pre-gate](./M2-v1-write-redis-pregate.md) | create channel, add video source (existing pipeline), idempotency, Redis-backed rate-limit + spend pre-gate | ✅ implemented · merged to `main` · deployed to Vultr (live-validated 2026-07-03) |
| M3 | [APISIX + etcd gateway relocation](./M3-apisix-gateway-relocation.md) | front the API service with self-hosted APISIX + etcd + Redis; move key-auth/scope/rate-limit/spend checks from Express middleware to the gateway (via forward-auth) | ✅ implemented · merged to `main` · deployed to Vultr (compose e2e + live smoke validated 2026-07-04) |
| M4 | [MCP shim](./M4-mcp-shim.md) | thin stateless JSON-RPC→REST shim exposing the `/v1` tools | ✅ implemented · merged to `main` · deployed to Vultr (live-validated 2026-07-05) |

**Next initiative — Transcription API (T0–T4):** paid "transcribe & query any YouTube
video/channel" via API keys, MCP and x402. Plan + live status:
[`TRANSCRIPTION_API_PLAN.md`](./TRANSCRIPTION_API_PLAN.md).

**Design principle carried across milestones:** Phase-1 enforcement lives as
Express middleware inside the `rag-widget` API service (self-contained, no
gateway). M3 relocated that *logic* to APISIX — it didn't reinvent it. The
in-process middleware path is retained behind `V1_TRUST_GATEWAY_AUTH=false` for
no-gateway/dev use.

## Delivered across M1–M4

- **`/v1` REST surface** — read (channels, sources, usage), `POST /v1/query`,
  and write (create channel, add video source) with RFC 9457 errors,
  `Idempotency-Key`, cursor pagination.
- **Programmatic API keys** — `programmatic_api_keys` + `api_key_channels` +
  audit table; deterministic lookup; action scopes (`query`/`read`/`write`) +
  channel allowlist; enforcement split (gateway coarse, app channel-authz fine).
- **APISIX + etcd gateway** — forward-auth against the app, declarative
  version-controlled routes, trust boundary (shared secret + NetworkPolicy),
  Prometheus + correlated `X-Request-Id`.
- **Cost governance** — token-engine capture with per-key `api_key_id`
  attribution + Redis two-phase pre-gate (`402`/`429` at the edge); live
  `GET /v1/usage`.
- **MCP shim** — stateless Streamable-HTTP server, six tools 1:1 over `/v1`,
  key forwarded back through the gateway.

## Not yet addressed (candidates for the next milestone — clean start)

- **Auth0 M2M / OIDC** (B3 Phase 2) — the gateway accepts API keys only today.
- **`document` / `website` source ingestion** (DM1) — the endpoints exist but
  return `501` (reserved).
- **Self-serve key lifecycle** — issuance (show-once), rotation, revocation UI /
  endpoints (G6); keys are provisioned directly for now.
- **Usage → billing rollup** — API-tier metering into Stripe (G2).
- **Official SDKs + CLI** and a **developer portal** (G8/G9).
- **Managed edge** — Cloud LB + Cloud Armor / WAF in front for public launch (G7).
- **Ops note:** video ingestion is cluster-wide broken (transcriptor's YouTube
  cookies expired — yt-dlp "Sign in to confirm you're not a bot"); the `/v1`
  add-source path itself is validated, but ingestion completes only once cookies
  are refreshed.

All implementation happens in the `rag-widget` child repo (cloned separately;
gitignored here), against the contract and decisions in this parent repo.

- `../BACKLOG.md`: owner-requested items outside the current initiative (B1 proxy chain -> `PROXY_CHAIN_PLAN.md`, B2 GitHub Project, B3 Google login domain).
