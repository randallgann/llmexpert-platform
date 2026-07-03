# Milestone 1: Ship the `/v1` programmatic API — read + query slice

> Hand this file to a coding AI session with access to the `llmexpert-platform`
> repo. See [`README.md`](./README.md) for how the milestones sequence.

You are working in the `rag-widget` project (Express + TypeScript + Sequelize +
PostgreSQL) inside the `llmexpert-platform` monorepo. Implement the first slice of
a new programmatic API that lets users call the product with a channel-scoped API
key instead of a browser session.

## Read these first (they are the contract — conform to them)
- `openapi/openapi-v1.yaml` — the `/v1` REST contract. Endpoint paths, request/
  response schemas, status codes, and error shape MUST match this.
- `ARCHITECTURE_DIAGRAMS.md` → "Open Decisions & Gaps" section — the resolved
  decisions B1–B6. Especially B3 (API keys, no Auth0 yet), B4 (authorization
  model), B5 (cost governance), and DM1 (generic `Source`, video-only for now).
- `rag-widget/CLAUDE.md` — follow its conventions: Sequelize models in
  `src/db/models`, versioned SQL migrations in `database/migrations/NNN_*.sql`
  kept in sync with `database/init.sql`, relative imports, the `logger`, the
  error-handler middleware, MVC layout.

## Goal
A user logged into the dashboard can mint a programmatic API key scoped to
specific channels + actions, then use that key against `/v1` to query their
channels and read their channels/sources/usage — with token-based cost governance
enforced. All enforcement lives as Express middleware in the API service for now
(no external gateway).

## In scope
1. **Data model** (new migration + `init.sql` sync):
   - `programmatic_api_keys` — owner `user_id` FK, indexed `key_id` (public, for
     deterministic lookup), `secret_hash`, `key_prefix` (display), `scopes` (array
     of `query|read|write`), `all_channels` boolean, `token_budget_period` (int,
     native tokens — the B5 spend cap), `rate_limit_per_minute`, `is_active`,
     `expires_at`, `last_used_at`.
   - `api_key_channels` — join (`api_key_id`, `channel_id`) for the least-privilege
     channel allowlist.
   - `programmatic_api_key_audit` — (`api_key_id`, `action` issue|rotate|revoke|use,
     `ip`, `created_at`).
   - Add a nullable `api_key_id` column to `token_transactions` for per-key cost
     attribution.
   Do NOT overload the existing widget-locked `api_keys` table — this is a new,
   separate concept (see B4).

2. **Key service** (`src/services/...`): generate keys as
   `llm_live_<key_id>_<secret>` (return the full secret ONCE on creation, store only
   the hash), verify via **deterministic lookup by indexed `key_id` then hash
   compare** — NOT the O(n) bcrypt-scan the widget `apiKeyAuth` uses. Support
   create, list (masked), revoke, and `recordUsage`/audit.

3. **Dashboard key-management endpoints** (reuse the existing Auth0-JWT user auth,
   e.g. under `/api/keys`): create (show-once), list, revoke — scoped to the
   authenticated user and their channels.

4. **`/v1` API-key auth middleware**: read `X-API-Key`, deterministic lookup,
   reject inactive/expired, attach a principal `{ ownerUserId, scopes,
   allowedChannelIds | all_channels, keyId }` to the request.

5. **Shared authorization helper** `authorizeChannelAccess(principal, channelId,
   action)`: enforces owner-ownership AND channel allowlist AND action scope. Use
   it in every `/v1` controller. (Centralize — don't sprinkle `where:{userId}`.)

6. **`/v1` router + controllers** (mounted at `/v1`, separate from `/api`),
   matching `openapi-v1.yaml`:
   - `POST /v1/query` (scope `query`) — reuse the EXISTING RAG query pathway the
     dashboard/widget already uses (find it; do not reimplement retrieval). Return
     `answer`, `citations` (with type-specific `locator`), `usage`.
   - `GET /v1/channels` (scope `read`, cursor pagination)
   - `GET /v1/channels/{channelId}` (read)
   - `GET /v1/channels/{channelId}/sources` (read, `?type` filter, pagination) —
     video sources for now; `document`/`website` are reserved.
   - `GET /v1/sources/{sourceId}` (read)
   - `GET /v1/usage` (read) — tokens consumed, `token_budget_period`, tokens
     remaining, wallet remaining, derived USD, `status` (active|payment_required).

7. **Cost governance (B5)** on `POST /v1/query`: pre-check (reject `402` if the key
   is over `token_budget_period` or the tenant wallet is exhausted /
   `payment_required`), run the query, then post-consume via the EXISTING
   `tokenTrackingService.consumeTokensWithMultiplier(...)` passing `api_key_id`.
   Add a `SELECT … FOR UPDATE` row lock on the user read in `consumeTokens` to make
   it race-safe.

8. **API robustness (G4)**: RFC 9457 `application/problem+json` errors for
   `400/401/402/403/404/429`; accept an `Idempotency-Key` header; cursor
   pagination `{ data, pagination: { next_cursor, has_more } }`.

9. **Tests**: unit (key gen/verify/deterministic-lookup, `authorizeChannelAccess`,
   cost pre-check) + integration (each endpoint happy path; a key denied a channel
   it doesn't own → 403/404; a `read`-only key calling query → 403; over-budget →
   402).

## Out of scope (do NOT build)
APISIX / etcd / Redis (enforcement is Express middleware for now); the MCP shim;
write/ingestion endpoints (`POST /v1/channels/{id}/sources`); Auth0 M2M/device-code;
SDK/CLI; developer portal; `document`/`website` source ingestion.

## Acceptance criteria
- Endpoints match `openapi-v1.yaml` (paths, schemas, status codes, error shape).
- Keys stored hashed only; issued once; lookup is deterministic (no full-table scan).
- A key reaches ONLY channels its owner owns AND that are in its allowlist (proven
  by test); action scopes enforced.
- `POST /v1/query` meters tokens through the existing engine with `api_key_id`
  attribution; over-budget and wallet-debt both return `402`.
- Migration applies cleanly and `init.sql` is kept in sync; `npm run build`,
  `npm run lint`, and `npm test` all pass.

## Suggested order
Migration+models → key service → dashboard key CRUD → `/v1` auth middleware +
`authorizeChannelAccess` → read endpoints → `POST /v1/query` + cost governance →
error/pagination polish → tests. Commit in logical increments.
