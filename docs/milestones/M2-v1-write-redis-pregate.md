# Milestone 2: `/v1` write + ingestion, and the Redis spend/rate pre-gate

> Hand this file to a coding AI session with access to the `llmexpert-platform`
> repo. Depends on [M1](./M1-v1-read-query.md). See [`README.md`](./README.md).

You are continuing the programmatic `/v1` API in the `rag-widget` project (Express +
TypeScript + Sequelize + PostgreSQL) in the `llmexpert-platform` monorepo. Milestone 1
shipped the read + query slice: the `programmatic_api_keys` model, deterministic key
auth middleware, the shared `authorizeChannelAccess(principal, channelId, action)`
helper, the `/v1` router, RFC 9457 errors + cursor pagination, `POST /v1/query` with
post-consume cost governance, and a `Source` read-mapping over the existing
video/content tables. Build on those — do not duplicate them.

## Read these first (conform to them)
- `openapi/openapi-v1.yaml` — the contract. The write endpoints, `202` semantics,
  `Idempotency-Key`, and error shapes MUST match it.
- `ARCHITECTURE_DIAGRAMS.md` → "Open Decisions & Gaps": B5 (two-phase cost
  governance — the Redis pre-gate), B4 (authz), DM1 (video-only now; document/website
  reserved → `501`), and the "Cost Governance" section.
- `rag-widget/CLAUDE.md` — conventions AND the existing async pipelines: video
  transcription via Pub/Sub (`video-processing-requests` → transcriptor →
  progress/results), documents in-process. REUSE the video pipeline; do not
  reimplement ingestion.

## Goal
Complete the `/v1` write surface (create channel, add video source → existing
ingestion pipeline) with real idempotency and async status, and move rate-limiting +
spend enforcement to a **Redis-backed pre-gate** so it's correct under concurrent
agent traffic. Enforcement still lives in the API service (no external gateway yet).

## In scope
1. **Redis dependency**: add a client (e.g. `ioredis`), a local dev service
   (docker-compose), config/env, graceful degradation if Redis is down (fail-open on
   rate-limit? fail-closed on spend? — document the choice; recommend fail-CLOSED on
   spend, fail-open on rate-limit with a logged warning).

2. **Redis spend/rate pre-gate (B5 two-phase)** as `/v1` middleware, applied to BOTH
   `POST /v1/query` and the new write endpoints:
   - **Rate limit**: per-key fixed/sliding window from `rate_limit_per_minute` →
     `429` + `Retry-After`.
   - **Spend pre-check**: track the key's period token consumption in Redis; reject
     `402` when over `token_budget_period` or when the tenant wallet is exhausted /
     `payment_required`, BEFORE running the query/LLM call.
   - **Reconcile**: after the existing post-consume
     (`tokenTrackingService.consumeTokensWithMultiplier(..., apiKeyId)`), update the
     Redis counter. Postgres remains the source of truth; reconcile Redis from
     Postgres on cold key / periodically. Keep the `SELECT … FOR UPDATE` lock.

3. **Idempotency (real, not just accepted)**: for write endpoints, persist
   `(key_id, Idempotency-Key) → response` in Redis with a TTL; a replay returns the
   original result without re-executing.

4. **Write endpoints** (conform to `openapi-v1.yaml`; all require the `write` scope
   via `authorizeChannelAccess`):
   - `POST /v1/channels` — create a channel owned by the key's owner.
   - `POST /v1/channels/{channelId}/sources` — **video only** for now: validate the
     discriminated `CreateSourceRequest`, create the `Source` (status `queued`),
     publish to the existing `video-processing-requests` Pub/Sub topic, return `202`
     with the `Source`. `type: document|website` → `501` (reserved).
   - Ensure the async pipeline's progress/results update the `Source` status
     (`queued`→`ingesting`→`indexing`→`ready`/`error`), surfaced by the existing
     `GET /v1/sources/{sourceId}` from M1.

5. **Tests**: write happy path (`202` + source becomes queryable after processing,
   mock the pipeline); idempotent replay returns the same result without a second
   publish; a `read`-only key → `403` on write; rate-limit → `429`; over-budget
   pre-gate → `402` (and confirms NO LLM/pipeline call happened); Redis-down behavior
   matches the documented fail policy.

## Out of scope (do NOT build)
APISIX / etcd / any k8s or gateway config (Redis is used directly by the app; the
gateway relocation is Milestone 3); the MCP shim; Auth0 M2M/device-code;
`document`/`website` ingestion; SDK/CLI; developer portal.

## Acceptance criteria
- Write endpoints match `openapi-v1.yaml` (paths, `202`, discriminated request,
  error shapes); `document`/`website` return `501`.
- The spend pre-gate rejects over-budget requests **before** any LLM/pipeline work
  (proven by test); rate-limit returns `429` + `Retry-After`; Postgres stays the
  cost source of truth and Redis reconciles.
- Idempotency replays return the original response with no duplicate side effect.
- Video ingestion reuses the existing Pub/Sub pipeline; source status transitions
  are reflected through `GET /v1/sources/{id}`.
- Migration (if any) syncs `init.sql`; `npm run build`, `npm run lint`, `npm test`
  pass.

## Suggested order
Redis client + config → rate-limit middleware → spend pre-gate + reconcile → wire
both onto the M1 query route → idempotency store → `POST /v1/channels` →
`POST /v1/channels/{id}/sources` + pipeline wiring + status → tests. Commit in
logical increments.
