# Programmatic `/v1` API — Implementation Milestones

Sequenced implementation plan for the programmatic API layer whose design is
captured in [`../../ARCHITECTURE_DIAGRAMS.md`](../../ARCHITECTURE_DIAGRAMS.md)
("Open Decisions & Gaps", blockers B1–B6) and the contract in
[`../../openapi/openapi-v1.yaml`](../../openapi/openapi-v1.yaml).

Each milestone is written as a **self-contained prompt** to hand to a coding AI
session (point it at this repo so it can read the referenced docs). They are
scoped to be ambitious but reachable in a single focused session, and ordered so
each builds on the last.

| # | Milestone | Scope | Status |
|---|-----------|-------|--------|
| M1 | [`v1` read + query](./M1-v1-read-query.md) | API-key auth, channel-scoped authz, read endpoints, `POST /v1/query`, DB-based cost governance | drafted |
| M2 | [`v1` write + Redis pre-gate](./M2-v1-write-redis-pregate.md) | create channel, add video source (existing pipeline), idempotency, Redis-backed rate-limit + spend pre-gate | drafted |
| M3 | APISIX + etcd gateway relocation | front the API service with self-hosted APISIX; move key-auth/scope/rate-limit/spend checks from Express middleware to the gateway | not yet drafted |
| M4 | MCP shim | thin stateless JSON-RPC→REST shim exposing the `/v1` tools | not yet drafted |

**Design principle carried across milestones:** Phase-1 enforcement lives as
Express middleware inside the `rag-widget` API service (self-contained, no
gateway). M3 relocates that *logic* to APISIX — it doesn't reinvent it. Auth0
M2M/device-code (B3 Phase 2) and `document`/`website` source ingestion (DM1) are
out of scope for M1–M4 and tracked separately.

All implementation happens in the `rag-widget` child repo (cloned separately;
gitignored here), against the contract and decisions in this parent repo.
