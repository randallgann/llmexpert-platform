# T3 baseline and phase split — "x402 rail"

Written by plan-planner for intake-lead, 2026-10-17 (packet T3-P0, `qitem-20261017190447-e4ad02b2d1db34fb`,
plus the lead's 19:09Z addendum on the pineywoodsweb rail). Source of truth is
`TRANSCRIPTION_API_PLAN.md` section "T3: x402 rail" and the "Design summary" x402 identity bullets.
Planning only; no code was edited, no package was installed, no `.env` was opened.

---

## 1. Baseline — rag-widget `main`

| Item | Value |
|---|---|
| Repo | `/Users/rgann/source/llmexpert-platform/rag-widget` |
| Commit | `2496ba8` (`main` = `origin/main` = `release/t2` = `FETCH_HEAD` after a fetch; working tree clean) |
| Node / npm | `v22.23.3` / `10.9.9` |
| Date | 2026-10-17 |

```
$ npx jest --ci
Test Suites: 1 skipped, 93 passed, 93 of 94 total
Tests:       13 skipped, 1341 passed, 1354 total
Time:        13.074 s
exit 0
$ npm run lint
✖ 1168 problems (0 errors, 1168 warnings)
exit 0
```

**Recorded baseline: 0 failing / 13 skipped / 1341 passing; lint 0 errors / 1168 `no-explicit-any`
warnings.** Exactly what the packet expected; nothing moved. Delta from the T2 baseline: +13 suites,
+173 passing tests, all T2. The T2 load-sensitive file (`userApiKeyController.test.ts`) did not time out
on this run; the T2 rule stands (rerun alone and report both if it does). Skipped suites unchanged.
Bar for every T3 phase: 0 failures, 0 lint errors, ≤1168 warnings, `npm run build` clean.

Dependencies relevant to T3 that rag-widget does **not** have today: no `viem`, no `ethers`, no
`@coinbase/cdp-sdk`, no `x402*`/`@x402/*`, no `jose` (checked `package.json`). `ioredis`, `bullmq`
and the Redis-backed `/v1` middlewares exist (T1/T2).

---

## 2. Research findings — x402 libraries, protocol v2, facilitator (with sources)

Research by a read-only subagent (web fetch of the npm registry, the x402 repo specs and the CDP
docs, 2026-10-17); nothing installed or executed. Each bullet names the source it was read from.

**2a. Packages.** The current line is **v2, all at 2.28.0 (published 2026-09-29)**: `@x402/core`
(deps zod), `@x402/evm` (core, viem, zod), `@x402/express` (core, extensions; peer express ^4||^5),
`@x402/fetch` (core); weekly releases through Aug–Sep 2026; repo now `github.com/x402-foundation/x402`
(the `coinbase/x402` URL still resolves to the same tree; the x402 Foundation launched under the Linux
Foundation in April 2026 per the CDP FAQ). The legacy v1 packages `x402`, `x402-express`, `x402-fetch`
are at 1.2.0 (last published 2026-04-16); their READMEs say "Deprecated (v1) … will only receive
security patches. Please migrate to v2". Coinbase's helper `@coinbase/x402` 2.1.0 exports
`createFacilitatorConfig(apiKeyId?, apiKeySecret?)`; the CDP docs now steer to
`createCdpFacilitatorClient()` from `@coinbase/cdp-sdk/x402` (`@coinbase/cdp-sdk` 1.59.0, 2026-10-16).
Sources: `registry.npmjs.org/@x402%2F{core,evm,express,fetch}`, `registry.npmjs.org/x402-express`,
`raw.githubusercontent.com/x402-foundation/x402/main/typescript/packages/legacy/x402-express/README.md`,
`registry.npmjs.org/@coinbase%2Fx402`, `registry.npmjs.org/@coinbase%2Fcdp-sdk`,
`docs.cdp.coinbase.com/x402/support/faq.md`, `docs.cdp.coinbase.com/x402/seller/production-configuration.md`.

**2b. v2 wire format.** Headers: `PAYMENT-REQUIRED` (server→client, base64 JSON `PaymentRequired`),
`PAYMENT-SIGNATURE` (client→server, base64 `PaymentPayload`), `PAYMENT-RESPONSE` (server→client,
base64 `SettlementResponse`). "All x402 protocol information is communicated through headers"; the 402
body is the server's choice (SDK default `{}`). v1 used a JSON 402 body plus `X-PAYMENT` /
`X-PAYMENT-RESPONSE`. `PaymentRequired = { x402Version: 2, error?, resource: { url (required), description?, mimeType?, serviceName? (≤32 ASCII), tags? (≤5), iconUrl? }, accepts: PaymentRequirements[], extensions? }`;
`PaymentRequirements = { scheme, network (CAIP-2, e.g. eip155:8453), amount (atomic, string; v1 called it maxAmountRequired), asset, payTo, maxTimeoutSeconds, extra? }`
where for USDC `extra.name`/`extra.version` are the EIP-712 domain and are required, and `extra` has
reserved keys `assetTransferMethod`, `paymentFlow`. `PaymentPayload = { x402Version, resource?, accepted (the chosen requirements echoed), payload: { signature, authorization { from, to, value, validAfter, validBefore, nonce } }, extensions? }`.
`SettleResponse = { success, errorReason?, payer?, transaction (required; "" if nothing broadcast), network, amount?, extensions? }`.
HTTP: 402 payment required / verification or settlement failed, 400 malformed, 500 server error.
Sources: `…/x402/main/specs/transports-v2/http.md`, `…/specs/transports-v1/http.md`,
`…/docs/guides/migration-v1-to-v2.mdx`, `…/specs/x402-specification-v2.md`.

**2c. Dynamic pricing — yes, natively in `@x402/express` v2.** `PaymentOption.price: Price | DynamicPrice`
with `DynamicPrice = (context: HTTPRequestContext) => Price | Promise<Price>`; the `ExpressAdapter`
exposes `getBody()` (requires `express.json()`), `getQueryParams()`, `getHeader()`;
`docs/sdk-features.md` lists `dynamicPrice ✅`. Consequences that matter to T3: (i) the price function
runs on **both** the unpaid and the paid request, and on the paid one the rebuilt requirements are
matched field-for-field against `payload.accepted` (`findMatchingRequirements`: "all server-declared
requirements must match"), so the quote must be deterministic for the same body or be looked up by
`quote_id`; (ii) the middleware's order is **verify → run the handler → settle**, buffering the
response; if the handler returns ≥400 it does not settle, and **if settle fails after the handler ran it
returns 402 with `PAYMENT-RESPONSE { success: false }` — the work was done but unpaid.** That order
contradicts T3's locked rule "settle fails → nothing created" for transcribe (the job and the debit are
side effects of the handler). (iii) `onProtectedRequest(hook)` can `grantAccess` (bypass payment, e.g.
when an API key is present) or `abort`. Lower-level API for our own orchestration:
`new x402ResourceServer(facilitatorClient).register(network, new ExactEvmScheme())`, `initialize()`,
`buildPaymentRequirements(ResourceConfig{ scheme, payTo, price, network, maxTimeoutSeconds?, extra? })`,
`createPaymentRequiredResponse(requirements, resourceInfo, error?, extensions?)`,
`verifyPayment(paymentPayload, requirements, …)`, `settlePayment(paymentPayload, requirements, …)`,
`findMatchingRequirements(accepts, payload)`; header codecs `encodePaymentRequiredHeader`,
`decodePaymentSignatureHeader`, `encodePaymentResponseHeader` from `@x402/core/http`.
Sources: `…/typescript/packages/core/src/http/x402HTTPResourceServer.ts`,
`…/typescript/packages/http/express/src/adapter.ts`, `…/typescript/packages/http/express/src/index.ts`,
`…/docs/sdk-features.md`, `…/typescript/packages/core/src/server/x402ResourceServer.ts`,
`…/typescript/packages/core/src/server/index.ts`, `…/typescript/packages/core/src/http/index.ts`.

**2d. Facilitator contract and CDP.** `POST /verify` and `POST /settle` take
`{ x402Version, paymentPayload, paymentRequirements }`; verify → `{ isValid, invalidReason?, payer?, … }`
(read-only); settle → `SettleResponse`; `GET /supported` → `{ kinds: [{ x402Version, scheme, network, extra? }], extensions, signers }`.
Error codes include `insufficient_funds`, `invalid_exact_evm_payload_authorization_valid_before`,
`…_value_mismatch`, `…_recipient_mismatch`, `invalid_network`, `settlement_pending`. **CDP:** base
`https://api.cdp.coinbase.com` + `/platform/v2/x402` (`/verify`, `/settle`, `/supported`), OpenAPI
`security: apiKeyAuth`; an unauthenticated `GET …/supported` answered `Unauthorized` during the
research. Auth = CDP API key id/secret → JWT per request via `@coinbase/cdp-sdk/auth generateJwt`
(plus a `Correlation-Context` header); env `CDP_API_KEY_ID`/`CDP_API_KEY_SECRET`. Supports
`eip155:8453` and `eip155:84532` (exact, upto, batch-settlement) and others; first 1,000
settlements/month free, then $0.001; verification free; KYT/OFAC on every payment. **Sepolia without a
key:** the public `https://x402.org/facilitator` (no auth) lists `eip155:84532` exact/upto/batch
(live `/supported` fetched) and is "testnet only, not for mainnet". **Unconfirmed:** whether CDP serves
Sepolia keyless; plan for a key. Client wiring: `HTTPFacilitatorClient({ url, timeoutMs (default 90 s), createAuthHeaders: async () => ({ verify: {…}, settle: {…}, supported: {…} }) })`
(keyed by path; a flat object throws), or `createCdpFacilitatorClient()`. `exact` on EVM = EIP-3009
`transferWithAuthorization` (`assetTransferMethod: "eip3009"` default; Permit2 fallback). USDC: Base
`0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913` (EIP-712 "USD Coin" v2, 6 dp); Base Sepolia
`0x036CbD53842c5426634e7929541eC2318f3dCF7e` ("USDC" v2) — matching pineywoodsweb's on-chain-verified
table (F11). Sources: `…/specs/x402-specification-v2.md`,
`docs.cdp.coinbase.com/api-reference/v2/rest-api/x402-facilitator/x402-facilitator.md`,
`…/verify-payment.md`, `docs.cdp.coinbase.com/x402/seller/facilitator`, `x402.org/facilitator/supported`,
`…/docs/core-concepts/network-and-token-support.mdx`,
`…/typescript/packages/core/src/http/httpFacilitatorClient.ts`, `…/specs/schemes/exact/scheme_exact_evm.md`,
`…/typescript/packages/mechanisms/evm/src/defaultAssets.ts`.

**2e. Discovery.** The `bazaar` extension travels **inside the 402** (`extensions.bazaar = { info, schema }`:
`info.input { type: "http", method, bodyType, body example, queryParams, headers }`, `info.output`,
JSON Schema 2020-12), plus `resource.serviceName/tags/iconUrl`; the client echoes it in
`PaymentPayload.extensions`; **the facilitator catalogs the resource after a settled payment** and serves
`GET /discovery/resources` and `/discovery/search`. Helper `declareDiscoveryExtension(...)` from
`@x402/extensions/bazaar`. **`/.well-known/x402` is not an x402 convention** (0 hits in the repo); it
appears only in an individual IETF draft (`draft-hawkins-x402-dns-discovery-03`, Aug 2026, expires Feb
2027, mainly for facilitators). Sources: `…/specs/extensions/bazaar.md`,
`docs.cdp.coinbase.com/x402/seller/get-discovered.md`, `ftp.kaist.ac.kr/ietf/draft-hawkins-x402-dns-discovery-03.html`.

**2f. Nonce, timeouts, settle after verify.** Replay: the EIP-3009 32-byte random nonce is consumed
on chain; re-settling the same payload must fail; an optional `payment-identifier` extension carries a
client idempotency id. `maxTimeoutSeconds`: the client sets `validBefore = now + maxTimeoutSeconds`
(`validAfter = 0`) and the facilitator rejects if `validBefore < now + 6 s`, so it bounds the time
between signing and settlement. `settlement_pending` (CDP answers HTTP 500 **with a tx hash**) is
non-terminal: the SDK retries exactly once with the identical payload; a second pending is handed back
to reconcile on chain ("do not create another payment … can charge the buyer twice"); a facilitator
timeout on settle (default 90 s) is likewise indeterminate. Sources: `…/specs/schemes/exact/scheme_exact.md`,
`…/typescript/packages/extensions/src/payment-identifier/README.md`,
`…/typescript/packages/mechanisms/evm/src/exact/client/eip3009.ts`,
`…/typescript/packages/mechanisms/evm/src/exact/facilitator/eip3009.ts`,
`docs.cdp.coinbase.com/x402/seller/settlement-pending.md`, `…/docs/core-concepts/facilitator.md`.

---

## 3. What the code says vs. the plan text (F1…)

- **F1 — Migration number is 018.** `database/migrations/` ends at `017_transcript_cache.sql` (T2). The
  plan's "Migration 017" for T3 is stale text (the packet already corrects it).
- **F2 — `ingest_jobs.x402_payment_id` already exists** (015: `x402_payment_id UUID`, "no FK until T3
  creates the payments table"; the model has `x402PaymentId: string | null`). 018 adds the FK only.
- **F3 — `users.user_kind` does not exist** (checked `User.ts` and the `users` table in `init.sql`;
  `product_surface` does). 018 adds it. Two constraints bite the shadow user: `email` is
  `NOT NULL UNIQUE` and `auth0_id` is `NOT NULL UNIQUE`, so the synthetic email must be unique per
  address (`x402+<lowercase addr>@x402.invalid`), and `auth0_id = 'x402|eip155:<chainId>:<addr>'` is the
  natural key the plan names. **`trial_tokens_remaining` defaults to 10000** at the column level and in
  the model; the plan says a payer "has no trial", so creation must pass `trialTokensRemaining: 0`
  explicitly (and 018 should not touch the default: real users keep it).
- **F4 — The money path is key-shaped in four places**, which a synthesized principal must satisfy or
  bypass (the plan's "reuse `quote()`/`accept()`; do not fork the accounting" is right, these are the
  seams):
  1. `ProgrammaticPrincipal.keyId: string` is required (`src/types/programmaticApi.ts`) and used in 16
     places in `ingestJobService`, mainly the quote cache key `v1:quote:<keyId>:<quoteId>` and
     `debitUsd(..., apiKeyId, ...)`. `debitUsd` already accepts `apiKeyId: string | null`.
  2. `checkIngestBudget(principal, price)` reads the owner's wallet and, when
     `principal.tokenBudgetPeriod !== null`, the key's period budget; with `tokenBudgetPeriod = null`
     the key half is skipped.
  3. `createCollectionRow` inserts `ApiKeyChannel { apiKeyId: principal.keyId }` inside the collection
     transaction; `recordUsageQuietly(principal.keyId, ip)` calls
     `programmaticApiKeyService.recordUsage`, which updates a `programmatic_api_keys` row.
  4. `accept()` debits the owner wallet via `debitUsd` and throws `InsufficientTokensError` → 402 when
     the wallet cannot cover the price. A fresh shadow wallet holds 0, so the x402 flow must **credit the
     shadow wallet with the settled amount first** and then let `accept()` debit it. That keeps one
     accounting path (the plan's intent) and makes the "job creation fails after settle → credit stays in
     the shadow wallet" rule fall out naturally (the debit never happens, or is refunded by
     `onVideoTerminal` as today).
  Consequence: a synthesized principal needs `keyId` = a sentinel that no `programmatic_api_keys` row
  has, `tokenBudgetPeriod: null`, `allChannels: true` for the shadow owner (ownership is by `userId`,
  not allowlist), and the two key-only writes (`ApiKeyChannel`, `recordUsage`) must be skipped when the
  principal is an x402 one. Proposed: `ProgrammaticPrincipal.authMode?: 'api_key' | 'x402'` (absent =
  api_key) and `keyId: 'x402'` plus `publicKeyId: 'x402'` for the rail; `ApiKeyChannel.create` and
  `recordUsageQuietly` become no-ops for `authMode === 'x402'`. Ruling R1.
- **F5 — `token_transactions.transaction_type` CHECK** (016) allows `purchase, consumption, refund,
  trial_grant, adjustment, adjustment_shortfall, subscription_grant, subscription_renewal, ingest`. A
  settled payment credit needs its own type (`x402_credit`) so `/v1/usage` and the dashboard can tell it
  from a Stripe purchase; 018 drops/re-adds the CHECK (the 016 pattern, deviation 1 in T1). `addTokens`
  exists but hard-codes `transactionType: 'purchase'` and takes a Stripe charge id; a small
  `creditUsd(userId, usdMicros, description, x402PaymentId, transaction)` beside `debitUsd` (same
  `usdMicrosToTokens` rounding, same row-lock) is the clean seam. Ruling R2 (credit in tokens via the
  same conversion the debit uses, so credit − debit = 0 for a settled job).
- **F6 — `/v1` edge today.** APISIX `routes/v1-api.json` matches `["/v1", "/v1/*"]` for GET/POST/OPTIONS,
  has **no `priority` and no `vars`**, runs `forward-auth` on every request, `proxy-rewrite` sets
  `X-Gateway-Secret` and strips eight `X-LLM-*`/rate headers, `limit-count` is keyed on
  `http_x_api_key` (600/min, Redis), and CORS allows `X-API-Key,Content-Type,Idempotency-Key,X-Request-Id`
  and exposes `X-RateLimit-Remaining,Retry-After,X-Request-Id,X-Idempotency-Replayed`. There is no
  `real-ip` plugin and `config.yaml` has no plugin list (defaults); the access log uses `$remote_addr`,
  which behind ingress-nginx is the ingress pod's IP. **For the plan's per-IP limit the new route needs
  `key_type: var`, `key: http_x_forwarded_for` (or the `real-ip` plugin with
  `trusted_addresses` = the cluster CIDR), ruling R3.** `apply-config.sh` applies exactly two routes by
  name and substitutes one placeholder (`__GATEWAY_SECRET__`); the new route gets a third `apply` line
  and uses the same placeholder. The `apisix-secret` has `admin-key` and `gateway-secret` only.
  Route matching: APISIX picks the higher `priority` among routes whose `uris`/`methods`/`vars` match,
  so `v1-x402.json` = same `uris` restricted to the x402-eligible paths, `priority: 10`,
  `vars: [["http_x_api_key", "!", "~~", ".+"]]` (no `X-API-Key` header), no `forward-auth`. A request
  with a key falls through to the existing route unchanged.
- **F7 — In-process side of the edge.** `v1Routes` does `router.use(requestId); router.use(v1EdgeAuth); router.use(v1EdgeRateLimiter);`
  then per-route `v1Idempotency`/`v1EdgeSpendPreGate`. In trust mode `v1EdgeAuth` = `v1GatewayPrincipal`:
  it requires the gateway secret **and** the eight principal headers, else 401. So the x402 middleware
  (`x402Payment`) must be mounted **before** `v1EdgeAuth`, must itself verify the gateway secret and
  `X-LLM-Auth-Mode: x402`, and when it sets `req.principal` the auth middleware must pass through
  (`if (req.principal) return next()` at the top of `v1EdgeAuth`, both modes). `v1EdgeRateLimiter` and
  `v1EdgeSpendPreGate` already `next()` in trust mode; in dev (no gateway) the x402 middleware is simply
  inactive (no secret), which matches the plan ("only active with a valid gateway secret plus the
  x402 auth-mode header").
- **F8 — `collection_token` deferral notes to resolve (packet asked for the list):**
  rag-widget `src/api/controllers/v1/v1CollectionController.ts:253` ("No collection_token in T1 (ruling
  1; added in T3)" on `transcribe`), `src/api/controllers/v1/v1TranscriptController.ts:13`
  ("Ownership-gated through collection_id (T3 adds collection_token)"), and the lead's
  `openapi/openapi-v1.yaml:590-591` (`transcribe` response: "`collection_token` … is **added in T3**")
  and `:650` (transcript endpoint: "T3 adds a `collection_token` alternative"). No code path reads a
  token today; `IngestJob.ts:41` only notes the missing FK (F2).
- **F9 — Sweep pattern.** `demoCleanupJob` (hourly `setInterval`, `Widget.findAll({ isDemo, expiresAt < now })`
  → `cleanupExpiredWidget`) and T2's `staleVideoSweep` (same singleton shape, batch cap, `NODE_ENV=test`
  no-op, per-item guarded writes) are the same pattern; the newer one is the better template. Retention
  needs a **last-access column on `channels`** (`last_accessed_at TIMESTAMPTZ NULL`, touched by the x402
  read paths: status, list, transcript, query); the `channels` table has none today (`expires_at` exists
  on `widgets`, not channels). 018 adds it, nullable, so existing channels are unaffected and the sweep
  only ever selects `kind='collection' AND user_kind='x402_payer'` (never a keyed user's data).
  Deletion reuses `channelService.deleteChannel(channelId, userId)`, which already drops the Qdrant
  collection via the resolver and destroys the row. Note the hard stop "renaming a Qdrant collection or
  re-ingesting": the sweep *drops* unclaimed, expired payer collections, which the plan prescribes;
  ruling R4 to confirm the sweep is the one place the rig writes a Qdrant delete, and that a `ct_` read
  counts as access.
- **F10 — Discovery surfaces.** No `/.well-known` route exists in `app.ts`, the APISIX routes, or
  `ingress-prod.yaml` (paths listed: `/api`, `/v1`, `/mcp`, dashboard pages, assets, `/` catch-all →
  landing page), so `/.well-known/x402` would need an ingress path in both ingress files → APISIX → a
  tiny unauthenticated route → an Express handler. §2e shows the x402 ecosystem's discovery is the
  **Bazaar extension inside the 402**, cataloged by the facilitator after a settlement (CDP serves
  `/discovery/*`); `/.well-known/x402` is only an individual IETF draft. Ruling R9: keep the well-known
  file as a cheap static description (the plan names it) or drop it and ship Bazaar only.
- **F11 — Existing pineywoodsweb rail (the lead's addendum).** Read-only review of
  `~/source/pineywoodsweb.com`: `cortex/stack/x402-agent-rail.md` (design note, verified facts),
  `apps/web/lib/x402.ts` (564 lines), `piney/scripts/x402-test-client.mjs` (87), 
  `apps/web/scripts/x402-facilitator-probe.ts` (93). No `.env` opened. What it is:
  - **x402 v1**, hand-rolled: `X402_VERSION = 1`; 402 body `{ x402Version: 1, error, accepts: [PaymentRequirements] }`
    and the same JSON base64 in a `PAYMENT-REQUIRED` header; reads the payment from `X-PAYMENT`, and
    also `PAYMENT-SIGNATURE` and `PAYMENT` ("x402 v2 renames headers, which is why three request
    header names are accepted"); answers with `X-PAYMENT-RESPONSE`.
  - `PaymentRequirements = { scheme: 'exact', network, maxAmountRequired (atomic USDC, 6 dp), resource, description, mimeType, payTo, maxTimeoutSeconds: 300, asset (USDC contract), outputSchema?, extra: { name, version } }`
    where `extra` is the **token's EIP-712 domain**: Base mainnet USDC `0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913`
    is `"USD Coin"` v2, Base Sepolia USDC `0x036CbD53842c5426634e7929541eC2318f3dCF7e` is `"USDC"` v2;
    proven on chain against `DOMAIN_SEPARATOR()` and by `eth_call` (a wrong name reverts
    `FiatTokenV2: invalid signature`).
  - Facilitator: `POST <url>/verify` and `/settle` with `{ x402Version: 1, paymentPayload, paymentRequirements }`;
    `GET /supported`. Auth: a fresh JWT per call from `@coinbase/cdp-sdk/auth` `generateJwt` (pinned
    1.57.1; bound to method/host/path, 120 s), or a static bearer, or none; misconfiguration → 503 before
    any call. Verified facilitator facts (cited from the note): **CDP answers an invalid payment with HTTP
    400 and an explicit `isValid: false` body** (x402.org uses 200); **CDP refuses a self-send with 400
    `self_send_not_allowed` before checking the signature**; the public `https://x402.org/facilitator`
    has **no Base mainnet** (`/supported` lists none; mainnet verify says "No facilitator registered"),
    so mainnet = CDP `https://api.cdp.coinbase.com/platform/v2/x402` with a key, Sepolia = x402.org
    without one. Live proof: Sepolia settlements 2026-09-25/10-07 and a $1 mainnet settlement 2026-10-05.
  - Settle has three outcomes (`settled` / `refused` → 402 "No money moved" / `unknown` → **502**, never
    402, because a 402 makes an x402 client sign a new nonce = a second charge). Verify and settle
    diagnostics are redacted to a short machine code; a failure taxonomy logs one JSON line per failure
    with the nonce but never the payload, signature, header or JWT. `nonceOf(payload)` reads
    `payload.authorization.nonce`.
  - The buyer client: viem `signTypedData` over `TransferWithAuthorization { from, to, value, validAfter, validBefore, nonce }`
    under the requirement's `extra` domain, `nonce = 32 random bytes`, resend with `X-PAYMENT` (base64
    `{ x402Version, scheme, network, payload: { signature, authorization } }`).
  - Deps: `viem 2.56.9`, `@coinbase/cdp-sdk 1.57.1`. No `@x402/*`. It is Next.js route code, framework-
    agnostic at the library level (plain `fetch`, `Buffer`, env reads).
  **Comparison — ruling R5 (three options, not two):**
  | | (a) Copy `x402.ts` (v1, hand-rolled) | (b) `@x402/core` + `@x402/evm` v2, our orchestration | (c) `@x402/express` v2 middleware |
  |---|---|---|---|
  | Proven against CDP with a body-dependent price | yes, live incl. mainnet | the same facilitator, v2 contract (§2d); not yet exercised by us | same |
  | Protocol on the wire | **v1** (`X-PAYMENT`, body `accepts`, `maxAmountRequired`); reads v2 header names but parses the v1 payload | **v2** (`PAYMENT-*`, `amount`, `accepted`) — what `@x402/fetch` 2.x clients send | v2 |
  | Who can pay us | v1 clients only (deprecated line, security patches only since 2026-04) | current agents and SDKs | current agents and SDKs |
  | Order of operations | ours (settle before the job) | ours | **verify → handler → settle**: contradicts "settle fails → nothing created" (§2c ii) |
  | Per-request price | trivial | trivial (build requirements per call, `quote_id` in `extra`) | native `DynamicPrice`, but the price must be re-derivable on the paid request |
  | Failure handling / redaction / unknown-settle 502 | written, production-tested | port pineywoodsweb's classification around the package's verify/settle results | partly inside the package (402 on settle failure after work) |
  | Code to own | ~560 lines + client + probe | ~200 lines of glue + the ported classification/redaction | least glue, but the order problem |
  Planner's recommendation: **(b)** — `@x402/core` 2.28.0 + `@x402/evm` (`ExactEvmScheme`) with an
  `HTTPFacilitatorClient` whose `createAuthHeaders` signs a CDP JWT per call (the pineywoodsweb pattern,
  via `@coinbase/cdp-sdk/auth generateJwt`, or `createCdpFacilitatorClient()`), orchestrated by our own
  `x402Payment` middleware so that **settle precedes any side effect**, exactly as the plan's locked rules
  require. Port from pineywoodsweb, not the wire code but what it learned: the network/domain table as
  test fixtures (and the probe's on-chain `DOMAIN_SEPARATOR()` check), the three settle outcomes
  (`settled` / `refused` → 402 / `unknown` → **502**, because a 402 makes an x402 client sign a new nonce),
  the redaction and failure taxonomy (one JSON line, nonce only, never payload/signature/JWT), and the CDP
  quirks (400 with explicit `isValid:false`; `self_send_not_allowed`). Reasons: v1 is a deprecated line
  and current agents send v2, which (a) cannot parse; (c) cannot satisfy the settle-first rule for
  transcribe. The plan text already named this fallback ("use `@x402/core` + `@x402/evm` …; use
  `@x402/express` if v2 supports per-request pricing" — it does, but the ordering, not pricing, rules it
  out). The live-check **client** is `@x402/fetch` 2.x with an `@x402/evm` signer over a viem account
  (plan wording), modelled on pineywoodsweb's script for the step-by-step trace. **Not supporting v1
  clients** (no `X-PAYMENT` parsing) is part of R5 unless the lead wants both.
- **F12 — Owner-side needs (packet item 4), with the lead's `T3_WALLET_SETUP.md` as the source:**
  (A) `X402_PAY_TO`, a receive-only Base address, public, k3s overlay plain env — the pineywoodsweb
  Coinbase-custodied address works on both networks; (B) a **second** CDP Secret API key for llmexpert
  → k8s Secret `x402-secret` in namespace `rag-widget` (`cdp-api-key-id`, `cdp-api-key-secret`), never in
  the repo or a packet; (C) a Sepolia test buyer key + test USDC from `faucet.circle.com` (pineywoodsweb's
  `X402_TEST_KEY` wallet `0x94d3…f718` is reusable, never funded with real money), in the owner's shell
  only; (D) a mainnet buyer wallet with ~$2 USDC for the single $1 proof, last; (E) facilitator URLs:
  `https://x402.org/facilitator` (Sepolia, no key) and `https://api.cdp.coinbase.com/platform/v2/x402`
  (mainnet, CDP key). Neither wallet needs ETH (the facilitator pays gas on EIP-3009). Add: the probe
  (`x402-facilitator-probe.ts` port) should be run by the lead before the first live check, with the
  values in the shell only.

Two findings amend plan text rather than contradict a decision: the plan's "use `@x402/express` if v2
supports per-request pricing" — it does, but its verify→handler→settle order cannot honour "settle fails →
nothing created", so `@x402/core` is the path (F11/R5); and `x402_payments.status` gains `'unknown'`
(R8) because CDP's `settlement_pending` is a real, documented state. F4/F5/F6/F9/F10/F11 need rulings (§5).

---

## 4. Phase split

Four phases, one repo, one branch each off `main` `2496ba8`, stacked as in T2 (each on the previous
handoff head; rework merged forward). The packet's suggested split holds; the one adjustment is that
the **shadow-wallet credit seam (`creditUsd`) and the `authMode` principal flag move into P1** because
P2's 402-only path still needs the principal shape and P3 cannot start the settle path without the
credit; both are small and schema-adjacent.

| Phase | Branch | Ships | Plan verify items | Rulings |
|---|---|---|---|---|
| **P1** | `feat/t3-schema-tokens` | migration 018 (+down, init.sql mirror, `validate-migration-018.sh`): `x402_payments`, `collection_tokens`, `users.user_kind`, `channels.last_accessed_at`, FK `ingest_jobs.x402_payment_id`, `x402_credit` transaction type; models; `ProgrammaticPrincipal.authMode`; `tokenTrackingService.creditUsd`; `collectionTokenService` (mint `ct_…`, store sha256, verify, revoke); the **deferred token branches**: `transcribe` response gains `collection_token` for every rail (T1 note), `GET /v1/videos/{id}/transcript` accepts `collection_token` instead of ownership (T2 note), plus `GET /v1/jobs/{id}` and `GET /v1/collections/{id}` by token; `payerIdentity.ensurePayerUser` | unit: token mint/verify/revoke, credit rounding, both deferred branches | R1, R2 |
| **P2** | `feat/t3-x402-402-path` | `@x402/core` + `@x402/evm` (R5) behind `src/services/x402/x402Protocol.ts` (resource server, requirements builder, header codecs, the ported settle-outcome classification + redaction), `facilitatorClient.ts` (`HTTPFacilitatorClient` + CDP JWT per call or `createCdpFacilitatorClient`; x402.org on Sepolia), `x402Ledger.ts` (rows in `verified|settled|failed|credited|unknown`); `x402Payment` middleware mounted before `v1EdgeAuth`, active only with gateway secret + `X-LLM-Auth-Mode: x402`; **no-signature path only**: quote → 402 with `PAYMENT-REQUIRED` + JSON body (`quote_id`/`quote_expires_at` in `extra`, `payTo`, network from `X402_NETWORK`, 120 s); with-signature path returns 501 problem "settle path lands in P3" behind `X402_ENABLED`; probe script (`scripts/x402/facilitator-probe.ts`: on-chain domain check, `/supported`, unpaid verify) | unit: header encoding, amount/quote binding, 402 shapes for transcribe/query/transcript | R5, R6 |
| **P3** | `feat/t3-x402-settle-path` | with-signature path: amount + `quote_id` binding → `/verify` → `ensurePayerUser` → pre-validation → `/settle` → ledger `settled` → `creditUsd` → collection + `accept()` with the synthesized principal → `ct_` → `PAYMENT-RESPONSE`; nonce = idempotency key (ledger `UNIQUE(nonce)` + replay returns the original answer); settle refused → 402 nothing created; settle unknown → 502 nothing created, row `failed` with the facts; job creation fails after settle → job failed + credit stays (`credited`); paid query and paid transcript; retention sweep (`x402RetentionSweep`, 30 days after `last_accessed_at`) | unit: nonce replay, settle-fail → no job, job-fail → credit, sweep; the plan's live Sepolia sequence is P4's deliverable | R4, R7 |
| **P4** | `feat/t3-edge-discovery` | `kubernetes/base/apisix/routes/v1-x402.json` + `apply-config.sh` line; overlay config (`X402_*` ConfigMap, `x402-secret` reference, `V1_TRUST_GATEWAY_AUTH` unchanged); Bazaar `extensions.bazaar` on the 402 (the real discovery path, §2e) and a small `/.well-known/x402` JSON (optional/unofficial per §2e — ingress ×2 + route + Express handler; R9 may drop it); `scripts/x402/test-client.ts` (`@x402/fetch` + `@x402/evm` signer over a viem account) for the live check; OpenAPI change list for the lead | live: Sepolia transcribe → poll with `ct_` → paid query → transcript, ledger rows, USDC at `payTo`; then one mainnet tx | R3, R9 |

Deploy: one `release/t3` after P4, migration 018 by the init container, APISIX route via the
`apisix-configure` Job (delete + re-apply, per `rag-widget/CLAUDE.md`), secrets by the owner first.
Done criteria per phase as T1/T2 (tests, lint, build, migration both orders for P1, review artifacts
under `docs/review/t3-pN/`, committed, never pushed).

---

## 5. Rulings needed

- **R1 (P1):** synthesized principal shape — `authMode: 'x402'`, `keyId = publicKeyId = 'x402'`
  (sentinel, no row), `ownerUserId` = shadow user, `scopes ['read','write','query']`, `allChannels: true`,
  `tokenBudgetPeriod: null`, `rateLimitPerMinute` = the route's per-IP limit; `ApiKeyChannel.create` and
  `recordUsage` skipped for `authMode === 'x402'`; quote cache key uses `'x402:<payerAddress>'` in place
  of the key id so a quote is bound to the payer. Alternative: a real `programmatic_api_keys` row per
  shadow user (heavier, pollutes the keys table).
- **R2 (P1):** `creditUsd` credits `usdMicrosToTokens(amount)` tokens to `token_balance` as
  `transaction_type='x402_credit'` with `x402_payment_id`, inside the settle transaction, so the ledger
  row, the credit and (in P3) the debit are one unit; `/v1/usage` for a payer principal reads the same
  rows. Credits never leave the shadow wallet (no on-chain refunds, as locked).
- **R3 (P4):** real client IP for the per-IP `limit-count`: `key: http_x_forwarded_for` (first hop set by
  ingress-nginx) vs enabling APISIX `real-ip` with `trusted_addresses` for the ingress; the planner
  recommends `real-ip` + `remote_addr`, since `X-Forwarded-For` is client-controllable unless trimmed.
- **R4 (P3):** retention sweep = the one Qdrant-delete the rig writes; selects only
  `channels.kind='collection'` owned by `user_kind='x402_payer'` with `last_accessed_at < now − 30 d`;
  every `ct_` read and paid query touches `last_accessed_at`; deletes via `channelService.deleteChannel`.
  `X402_RETENTION_DAYS` default 30.
- **R5 (P2):** option (b) `@x402/core` + `@x402/evm` v2 with our orchestration (recommended, F11
  table), vs (a) vendored pineywoodsweb v1, vs (c) `@x402/express`. Includes: v2 only on the wire (no
  v1 `X-PAYMENT` clients), and the pinned versions (`@x402/core`, `@x402/evm`, `@x402/fetch` 2.28.0,
  `@coinbase/cdp-sdk` 1.59.0 or the exact version the builder resolves; record in the handoff).
- **R6 (P2):** 402 wire shape — v2: `PAYMENT-REQUIRED` header (base64 `PaymentRequired` with
  `resource.url` = the exact request URL, `accepts[0]` = exact/USDC/`X402_NETWORK`, `extra` = the USDC
  domain + `quote_id` + `quote_expires_at`), **and** the same JSON as the response body (problem+json
  stays for every other error); request header `PAYMENT-SIGNATURE`; response `PAYMENT-RESPONSE`.
  CORS allows `PAYMENT-SIGNATURE`, exposes `PAYMENT-REQUIRED,PAYMENT-RESPONSE` (the plan's list).
- **R7 (P3):** `maxTimeoutSeconds`: with settle-first the window only has to cover verify + settle
  (seconds), so the plan's **120 s** is right (pineywoodsweb needed 300 because it settled after the
  job). The quote TTL (`INGEST_QUOTE_TTL_SECONDS`, see `limits()`) must be ≥ 120 s + skew; the 402's
  `extra` carries `quote_expires_at` so a client can re-quote instead of signing against a stale price.
- **R8 (P1 schema, P3 behaviour):** `settlement_pending` / timeout is a fourth terminal-for-now state.
  Add `'unknown'` to the `x402_payments.status` CHECK (plan lists verified|settled|failed|credited):
  the row keeps `tx_hash` when one was returned, the client gets **502** with the facts (never 402),
  nothing is created, and reconciliation is a lead checklist item (look up the tx / the nonce's
  `AuthorizationUsed`; if it settled, `creditUsd` the shadow wallet by hand through a small admin
  script in P3). The SDK's single automatic retry on `settlement_pending` is used.
- **R9 (P4):** ship `/.well-known/x402` (plan text; unofficial per §2e; costs two ingress entries and a
  route) or Bazaar metadata only. Planner: Bazaar is required either way; the well-known file is cheap
  and harmless, keep it unless the lead prefers fewer ingress edits.

---

## 6. Phase-1 plan: `feat/t3-schema-tokens`

### Objective

Everything T3 needs in the schema and the two token branches T1/T2 deferred, with no x402 wire code:
a keyed caller sees `collection_token` on `transcribe` and can read by token; a payer user can exist;
a settled amount can be credited. No behaviour change for existing callers except the new response
field. Done = tests green at the §1 bar, 018 validated both orders, committed.

### Assumptions

- Branch off `main` `2496ba8`. Never commit to `main`, never push.
- R1/R2 as recommended unless the lead rules otherwise before the builder reaches them (the packet
  says which step each blocks).
- `ct_` tokens: `ct_` + 32 random bytes base64url (43 chars); only `sha256(token)` is stored; one
  token per collection per mint, several may be live; revocation is `revoked_at`. A token grants
  `read` on exactly its collection: status (`GET /v1/jobs/{id}` for jobs of that collection),
  `GET /v1/collections/{id}`, `GET /v1/collections/{id}/sources`, and the transcript endpoint with
  `collection_id` = that collection. It never grants `query` or `write` (paid query is x402 or key).
- The shadow user is created by `payerIdentity.ensurePayerUser(network, address)` in P1 (pure DB), used
  in P3.

### Files to touch

- **`database/migrations/018_x402.sql`** (+ `.down.sql`, `init.sql` mirror after the 017 block,
  `scripts/validate-migration-018.sh` cloned from 017's, baseline = `main:init.sql` must have
  `transcript_cache` and must not have `x402_payments`):
  ```sql
  ALTER TABLE users ADD COLUMN IF NOT EXISTS user_kind VARCHAR(16) NOT NULL DEFAULT 'person'
      CONSTRAINT users_user_kind_check CHECK (user_kind IN ('person','x402_payer'));
  CREATE INDEX IF NOT EXISTS idx_users_user_kind ON users(user_kind);
  ALTER TABLE channels ADD COLUMN IF NOT EXISTS last_accessed_at TIMESTAMPTZ;
  CREATE INDEX IF NOT EXISTS idx_channels_kind_last_accessed ON channels(kind, last_accessed_at);
  CREATE TABLE IF NOT EXISTS x402_payments (
      id UUID PRIMARY KEY DEFAULT <same default as ingest_jobs.id>,
      payer_user_id UUID NOT NULL REFERENCES users(id) ON DELETE RESTRICT,
      network VARCHAR(32) NOT NULL,            -- 'eip155:8453' | 'eip155:84532'
      payer_address VARCHAR(42) NOT NULL,
      asset VARCHAR(42) NOT NULL,
      amount_atomic NUMERIC(38,0) NOT NULL,
      pay_to VARCHAR(42) NOT NULL,
      resource TEXT NOT NULL,
      quote_id VARCHAR(64),
      ingest_job_id UUID REFERENCES ingest_jobs(id) ON DELETE SET NULL,
      scheme VARCHAR(16) NOT NULL DEFAULT 'exact',
      status VARCHAR(16) NOT NULL CONSTRAINT x402_payments_status_check CHECK (status IN ('verified','settled','failed','credited','unknown')),  -- 'unknown' per R8
      tx_hash VARCHAR(66) UNIQUE,
      nonce VARCHAR(66) NOT NULL,
      raw_requirements JSONB NOT NULL,
      error TEXT,
      created_at/updated_at/settled_at TIMESTAMPTZ,
      CONSTRAINT x402_payments_nonce_unique UNIQUE (network, nonce)
  );
  CREATE INDEX IF NOT EXISTS idx_x402_payments_payer ON x402_payments(payer_user_id, created_at);
  -- FK deferred from 015
  DO $$ … ADD CONSTRAINT fk_ingest_jobs_x402_payment FOREIGN KEY (x402_payment_id) REFERENCES x402_payments(id) ON DELETE SET NULL … $$;
  CREATE TABLE IF NOT EXISTS collection_tokens (
      id UUID PRIMARY KEY DEFAULT …,
      collection_id UUID NOT NULL REFERENCES channels(id) ON DELETE CASCADE,
      token_hash CHAR(64) NOT NULL UNIQUE,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      last_used_at TIMESTAMPTZ,
      revoked_at TIMESTAMPTZ
  );
  CREATE INDEX IF NOT EXISTS idx_collection_tokens_collection ON collection_tokens(collection_id);
  -- token_transactions: add 'x402_credit' (016 pattern: drop + re-add the named CHECK)
  ```
  Down: drop in reverse, restore the 016 CHECK list, drop the two columns (`last_accessed_at` and
  `user_kind` — the down must refuse if any `x402_payer` row exists, as 015's down refuses on
  `origin='collection'`; say so in the header). Script assertions: the CHECKs, the nonce UNIQUE, the
  FK from 015, the users default stays `'person'` for an existing row, down/up round-trip.
- **Models:** `X402Payment.ts`, `CollectionToken.ts`; `User.ts` gains `userKind`; `Channel.ts` gains
  `lastAccessedAt`; `IngestJob.ts` association to `X402Payment`; `app.ts` models record gains both
  (KC-16 note).
- **`src/types/programmaticApi.ts`:** `authMode?: 'api_key' | 'x402'` on `ProgrammaticPrincipal`
  (optional; absent = api_key so no existing code changes).
- **`tokenTrackingService.creditUsd(userId, usdMicros, description, x402PaymentId, transaction)`** beside
  `debitUsd`: row lock, `tokens = usdMicrosToTokens(usdMicros)`, `token_balance += tokens`,
  `token_transactions` row `type='x402_credit'`, returns `{ tokens }`; idempotent on
  `(x402_payment_id, type)` like `debitUsd` is on `(ingest_job_id, type)`.
- **`src/services/x402/payerIdentity.ts`:** `ensurePayerUser(network, address)` →
  `User.findOrCreate({ where: { auth0Id: \`x402|${network}:${addr}\` }, defaults: { email: \`x402+${addr}@x402.invalid\`, name: \`x402 ${short}\`, role: 'user', isActive: true, userKind: 'x402_payer', trialTokensRemaining: 0 } })`
  (address lower-cased, validated `^0x[0-9a-f]{40}$`), returns the user. Pure DB; unit-tested with
  the model mocked.
- **`src/services/x402/collectionTokenService.ts`:** `mint(collectionId, transaction?)` → plaintext
  (returned once) + row; `verify(token)` → `{ collectionId } | null` (hash lookup, not revoked, touches
  `last_used_at` and the collection's `last_accessed_at`); `revoke(id)`. Hash = sha256 hex.
- **Token branches (the T1/T2 deferrals):**
  - `transcribe` (`v1CollectionController.ts`): after `accept()` succeeds and the job belongs to the
    new collection, `mint(collection.id)` and add `collection_token` to the 202 body (`mapJob` gains an
    optional field; `createCollection` gets the same). For the idempotent-replay branch, no new token
    (the original response carried it; the replay returns the job without a token, documented).
  - A `collectionTokenAuth` helper in `authorization.ts`: `principalFromCollectionToken(token)` builds
    a **token principal** `{ authMode: 'x402', keyId: 'ct', publicKeyId: 'ct', ownerUserId: collection.userId, scopes: ['read'], allChannels: false, allowedChannelIds: [collectionId], rateLimitPerMinute: …, tokenBudgetPeriod: null }`.
    `v1EdgeAuth` (both modes): if `Authorization: Bearer ct_…` or `?collection_token=` is present and
    there is no API key / gateway principal, resolve it; 401 if invalid. Scope `read` only, so every
    write/query route 403s as today via `requireScope`.
  - `v1TranscriptController`: accept `collection_token` (query or bearer) in place of ownership — the
    helper above makes the existing `authorizeCollectionAccess(principal, collection_id, 'read')` pass
    for exactly that collection, so the controller change is one line (resolve `collection_id` from the
    token when omitted).
  - `getJob`: today `ingestJobService.getJob` checks `job.userId === principal.ownerUserId`; the token
    principal's `ownerUserId` is the collection owner, so jobs of that collection resolve; add the
    `job.channelId ∈ allowedChannelIds` check when `!allChannels` so a token cannot read the owner's
    other jobs.
- **`isSpendingRoute` / `requiredScopeFor`:** unchanged (reads).
- **OpenAPI (lead's list, P1 part):** `transcribe`/`createCollection` 202 gain `collection_token`
  (string, returned once); a `collectionToken` security scheme (bearer `ct_…`) on the four read
  operations; remove the two "added in T3" notes.

### Tests

1. Migration script both orders + the assertions above.
2. `collectionTokenService`: mint format, hash stored not plaintext, verify/revoke, `last_used_at`.
3. `payerIdentity`: creation defaults (`userKind`, `trialTokensRemaining: 0`, synthetic email unique
   per address), idempotent on the same address, rejects a malformed address.
4. `tokenTrackingService.creditUsd`: rounding equals the debit's, idempotent, row lock used.
5. Token principal: `v1EdgeAuth` resolves a valid token in both modes, 401 on invalid/revoked, read-only
   (POST → 403), `getJob` cross-collection 404, transcript endpoint 200 by token, 404 for another
   collection's video.
6. `transcribe` returns `collection_token` once; replay does not.
7. Existing `v1CollectionController.test.ts`, `v1TranscribeFlow.test.ts`, `v1ForwardAuthController.test.ts`,
   `authorization.test.ts` green with assertions unchanged; guardrails green.

### Done criteria / not verified

As §4. Not verified in P1: anything on chain or against a facilitator (none is called). Review
artifacts `docs/review/t3-p1/`.

### Stop-and-escalate triggers

- `ingest_jobs.id` default differs from `gen_random_uuid()` and no equivalent exists.
- A token principal would need `authorizeChannelAccess` semantics changed beyond `allowedChannelIds`.
- Anything requiring a `programmatic_api_keys` row for the token or payer principal (R1 alternative).

## 7. Lead rulings on §5; P1 cleared (2026-10-17, intake-lead)

- **R1 accepted:** sentinel principal (`authMode: 'x402'`, `keyId 'x402'`, no keys-table row), allowlist
  and `recordUsage` skipped for x402, quote cache keyed by `x402:<payerAddress>`.
- **R2 accepted:** `creditUsd` → `token_balance`, `transaction_type='x402_credit'` with
  `x402_payment_id`, inside the settle transaction. Credits never leave the shadow wallet.
- **R3 accepted as recommended:** APISIX `real-ip` with the ingress-nginx address in
  `trusted_addresses`, `limit-count` keyed on `remote_addr`. The builder records the actual ingress
  pod/service CIDR used so the deploy checklist can verify it.
- **R4 accepted:** the retention sweep is the one Qdrant delete the rig writes, only for
  `kind='collection'` owned by `user_kind='x402_payer'` and `last_accessed_at` older than
  `X402_RETENTION_DAYS` (30), through `channelService.deleteChannel`. Reads and paid queries touch
  `last_accessed_at`. Reviewer: a test that a keyed user's collection is never selected.
- **R5 accepted: option (b)** `@x402/core` + `@x402/evm` v2 with our orchestration, v2 only on the
  wire. Port from pineywoodsweb (F11), not import: the settle-outcome classification
  (`settled` / `refused` → 402 / `unknown` → 502), the redaction rules (never log payload, signature,
  header, JWT), the USDC domain table as a test fixture, and the facilitator facts as assertions
  (CDP 400 on invalid with explicit body, self-send refused). The live-check buyer is `@x402/fetch`
  2.28.0, not the v1 client. Pin the versions the builder resolves and record them in the handoff.
- **R6 accepted** (header + identical JSON body on 402; problem+json for every other error).
- **R7 accepted:** `maxTimeoutSeconds` 120; `INGEST_QUOTE_TTL_SECONDS` is already 900 ≥ 120 + skew;
  `extra.quote_expires_at` on the 402.
- **R8 accepted:** `'unknown'` in the status CHECK, 502 with facts (never 402), nothing created, one
  SDK retry on `settlement_pending`; reconciliation = deploy-checklist item plus the P3 admin credit
  script (`scripts/x402-reconcile-credit.ts`, dry-run by default).
- **R9 accepted:** keep `/.well-known/x402` alongside Bazaar.
- **Naming alignment (lead):** the k8s Secret is **`x402-cdp`** with keys `CDP_API_KEY_ID` and
  `CDP_API_KEY_SECRET` (the owner's setup guide `T3_WALLET_SETUP.md` already says so); P4's overlay
  references that name, not `x402-secret`. Public config stays in the ConfigMap: `X402_ENABLED`,
  `X402_NETWORK` (`eip155:84532` dev / `eip155:8453` prod), `X402_PAY_TO`, `X402_FACILITATOR_URL`,
  `X402_RETENTION_DAYS`.

**P1 cleared.** Planner hands `feat/t3-schema-tokens` (§6) to the builder off `main` `2496ba8`;
P2–P4 are planned in full once each prior phase is handed to review, queued on the handoff head
as in T2.

---

## 8. Phase-2 plan: `feat/t3-x402-402-path` (drafted 2026-10-17 against the P1 head-to-be; hand off on the P1 handoff head once intake-lead clears it)

### Objective

The x402 protocol layer and the **unpaid half** of the rail: an agent that calls an x402-eligible `/v1`
endpoint without an API key gets a correct v2 402 whose price is the same quote a keyed caller would
pay. No money moves in P2 (a signed request is answered 501 behind the flag), nothing is created, and
the middleware is inert everywhere the APISIX x402 route (P4) is not in front of it. P2 also lands the
facilitator client, the outcome classification and redaction rules ported from pineywoodsweb as tests,
the ledger module, and the readiness probe, so P3 is orchestration only.

### Assumptions

- Branch off the P1 handoff head (`feat/t3-schema-tokens`); P1 rework merged forward. Never `main`,
  never push.
- R5/R6/R7 as ruled: `@x402/core` + `@x402/evm` 2.28.0 (pin exact; record what resolves),
  `@coinbase/cdp-sdk` for `generateJwt` (pin exact), **no** `@x402/express`, v2 only on the wire,
  `maxTimeoutSeconds` 120, `extra.quote_id` + `extra.quote_expires_at`.
- **USDC atomic units = USD micros.** USDC has 6 decimals, so `price_usd_micros` from the T1 pricing
  core *is* the `amount` string, with no conversion (assert in a test; this is why the plan can say
  "x402 charges the same quote").
- `express.json()` is global (`app.ts:284`), so the middleware can read the body for the quote.
- `resource.url` must be the exact URL the agent hit (pineywoodsweb trap: behind a proxy `req.url` is
  the pod address). Build it as `X402_PUBLIC_ORIGIN` (ConfigMap, e.g. `https://llmexpert.io`) +
  `req.originalUrl`; never from client headers.
- **Deviation D1 to R1 (quote cache key).** R1 keys x402 quotes by `x402:<payerAddress>`, but at 402
  time there is no signature and so no payer. P2 keys x402 quotes by the sentinel `keyId 'x402'` only
  (`v1:quote:x402:<quoteId>`; `quoteId` is 24 random bytes, unguessable) with `entry.userId = null`,
  and P3 binds the payment to the quote by `accepted.extra.quote_id` + `amount` (both inside what the
  buyer signed) plus the nonce. `readQuote` relaxes its `entry.userId === principal.ownerUserId` check
  only when `principal.authMode === 'x402'` and `entry.userId === null`. Ruling R10.
- **Paid transcript (R11).** The plan's T3 text prices transcribe and query only; the transcript
  endpoint is a free read by ownership or `ct_` token (T2/P1). P2 therefore makes only
  `POST /v1/transcribe` and `POST /v1/collections/{id}/query` x402-eligible; any other `/v1` path in x402
  mode without a `ct_` token gets 401 problem "This endpoint needs an API key or a collection token".
  If the lead wants a paid transcript read, it needs a price in `pricingService` first (owner decision).

### Files to touch

- **`package.json`:** add `@x402/core`, `@x402/evm`, `@coinbase/cdp-sdk` (exact versions). Run
  `npm ci`-equivalent locally; `package-lock.json` committed. No `viem` direct dep (comes with
  `@x402/evm`); if the builder needs `viem` for the probe, add it as a devDependency.
- **New `src/config/x402.ts`:** `x402Config()` reads `X402_ENABLED` (`'true'`), `X402_NETWORK`
  (`eip155:84532` default; allowed `eip155:8453`), `X402_PAY_TO` (`^0x[0-9a-fA-F]{40}$`),
  `X402_FACILITATOR_URL` (default by network: `https://x402.org/facilitator` for 84532,
  `https://api.cdp.coinbase.com/platform/v2/x402` for 8453; trailing slash stripped),
  `X402_PUBLIC_ORIGIN`, `X402_MAX_TIMEOUT_SECONDS` (120), `CDP_API_KEY_ID`/`CDP_API_KEY_SECRET` (read,
  never logged, never echoed). `x402Problem(): { code, text } | null` like pineywoodsweb's
  `facilitatorProblem`: `no-pay-to`, `no-facilitator-url`, `auth-misconfigured` (one of the two CDP
  vars), `bad-network`; any problem → the middleware answers **503** problem+json
  `x402 is not configured: <fixed text>` before any outbound call and logs `x402-not-configured` once
  per cause. Network table (test fixture + runtime): `eip155:8453` USDC
  `0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913` "USD Coin"/"2"; `eip155:84532` USDC
  `0x036CbD53842c5426634e7929541eC2318f3dCF7e` "USDC"/"2".
- **New `src/services/x402/x402Protocol.ts`:** one `x402ResourceServer` (lazy singleton) registered with
  `new ExactEvmScheme()` for the configured network and `initialize()`d once;
  `buildRequirements({ resourceUrl, priceUsdMicros, description, quoteId, quoteExpiresAt })` →
  `buildPaymentRequirements({ scheme: 'exact', network, payTo, price: { amount: String(priceUsdMicros), asset }, maxTimeoutSeconds, extra: { name, version, quote_id?, quote_expires_at? } })`
  — if the scheme fills `extra.name/version` itself from its default asset table, assert they equal
  the fixture; if it does not, set them. `paymentRequired({ requirements, resourceUrl, description, error })`
  → `{ status: 402, header: encodePaymentRequiredHeader(body), body }` where `body` is the
  `PaymentRequired` object (`x402Version: 2`, `resource: { url, description, mimeType: 'application/json' }`,
  `accepts: [requirements]`, `error`). `decodeSignature(headerValue)` → `PaymentPayload | null`
  (`decodePaymentSignatureHeader`, any throw → null). `findMatching(accepts, payload)` re-exported for
  P3. `verify(payload, requirements)` / `settle(payload, requirements)` thin wrappers over the resource
  server that return the raw SDK results **plus** the classification from `x402Outcomes` (below).
- **New `src/services/x402/facilitatorClient.ts`:** `HTTPFacilitatorClient({ url, timeoutMs: 30000, createAuthHeaders })`
  where `createAuthHeaders` returns `{ verify: {...}, settle: {...}, supported: {...} }` (keyed by path,
  the SDK requires it): with CDP keys, a fresh `generateJwt({ apiKeyId, apiKeySecret, requestMethod, requestHost, requestPath, expiresIn: 120 })`
  per call per path (never cached, never reused between verify and settle); without, empty objects
  (x402.org). Signing failure → thrown `FacilitatorAuthError` before any network call (maps to
  verify "auth-failed" / settle "refused"). `supported()` for the probe.
- **New `src/services/x402/x402Outcomes.ts`** (the pineywoodsweb port, as pure functions + tests):
  - `classifyVerify(sdkResult | thrown, httpStatus?)` → `{ answer: 'valid'|'invalid'|'malformed'|'rejected'|'unreachable'|'auth-failed', reason, payer?, reasonKind?: 'self-send'|'signature'|'funds'|'recipient'|'amount'|'authorization'|'other', concern? }`;
    an explicit `isValid:false` + non-empty `invalidReason` on 2xx **or on 400/402/422** is `invalid`
    (the CDP fact); 401/403/404/429/5xx stay `rejected`.
  - `classifySettle(sdkResult | thrown, httpStatus?)` → `settled` (2xx `success: true`), `refused`
    (2xx `success: false` with no transaction, or 4xx not 408 with no transaction), else **`unknown`**
    (5xx, 408, thrown/timeout, any body naming a `transaction`, `settlement_pending`, non-JSON/odd
    shapes) with `{ transaction?, network? }`.
  - Redaction: `safeCode(value, sensitive)` admits only `/^[A-Za-z0-9_.:-]{1,80}$/` codes that contain
    none of the sensitive values (signature, authorization fields other than the nonce, the JWT and its
    parts, the bearer key); everything else becomes fixed text ("error detail withheld", "unreadable
    response", "facilitator unreachable"). `nonceOf(payload)`.
  - `logPaymentFailure({ event: 'x402-not-configured'|'x402-verify-failed'|'x402-settle-failed'|'x402-settle-unknown', cause: 'facilitator'|'buyer'|'config'|'unclear', category, network, resource, payer?, pay_to, amount_atomic, authorization_nonce, http_status, reason })`
    — one JSON line through `logger`, takes no free text, never the payload/signature/header/JWT.
- **New `src/services/x402/x402Ledger.ts`:** `X402Payment` row helpers for P3, written now with tests:
  `findByNonce(network, nonce)`, `recordVerified({ payerUserId, network, payerAddress, asset, amountAtomic, payTo, resource, quoteId, nonce, rawRequirements }, t)`,
  `markSettled(id, txHash, t)`, `markFailed(id, error, t)`, `markUnknown(id, { txHash?, error }, t)`,
  `markCredited(id, t)`; every transition is a conditional `UPDATE … WHERE status = <expected>`
  returning whether it won (the T2 R8 discipline).
- **New `src/api/middlewares/x402Payment.ts`:**
  1. Inert unless `x402Config().enabled && verifyGatewaySecret(req) && req.header('x-llm-auth-mode') === 'x402'`
     → `next()`. (Dev without the gateway: inert. Keyed traffic: the APISIX keyed route never sets the
     header: inert.)
  2. Config problem → 503 as above.
  3. Eligibility (R11): `POST /v1/transcribe` and `POST /v1/collections/:id/query` only; otherwise, if a
     `ct_` token is present let P1's token resolution handle it (`next()`), else 401 problem.
  4. Price: transcribe → `ingestJobService.quote(anonPrincipal, null, sourceInput(body))` where
     `anonPrincipal = { authMode: 'x402', keyId: 'x402', publicKeyId: 'x402', ownerUserId: '', scopes: ['write'], allChannels: true, allowedChannelIds: [], rateLimitPerMinute: 30, tokenBudgetPeriod: null }`
     (`sourceInput` exported from `v1CollectionController`); validation errors from `quote()` are the
     normal 400 problems; `quote.price_usd_micros === 0` (everything rejected or already present is
     impossible with `channel: null`, but zero-length input is) → 400. Collection query →
     `queryFee(loadPricingConfig())`; the collection must exist and be `kind='collection'` (404
     otherwise), ownership is checked in P3 after the payer is known.
  5. No `PAYMENT-SIGNATURE` header → build requirements (amount = micros, `extra.quote_id`/`quote_expires_at`
     for transcribe), `res.status(402).set('PAYMENT-REQUIRED', header).json(body)`. Not logged (price
     discovery).
  6. `PAYMENT-SIGNATURE` present → `decodeSignature`; `null` → 400 problem "PAYMENT-SIGNATURE is not a
     valid x402 payment"; valid → **501** problem "x402 settlement is not enabled on this deployment"
     (P3 replaces this branch). `req.x402 = { requirements, payload, quote }` typed on `Request` for P3.
- **`src/api/routes/v1Routes.ts`:** `router.use(x402Payment)` immediately **before** `router.use(v1EdgeAuth)`.
- **`src/api/middlewares/v1GatewayTrust.ts`:** `v1EdgeAuth` starts with `if (req.principal) return next();`
  (both modes) so a principal set upstream (P3's payer, P1's token) passes. One line, tested.
- **`src/services/ingest/ingestJobService.ts`:** `readQuote` D1 relaxation (one condition); `cacheQuote`
  stores `userId: principal.ownerUserId || null`.
- **New `scripts/x402/facilitator-probe.ts`** (ts-node, read-only, values from the shell only): step 0
  on-chain domain check (`viem` `readContract` `DOMAIN_SEPARATOR()` vs `hashTypedData` of the configured
  `{ name, version, chainId, verifyingContract }`; `--domain-only` needs no keys), `/supported` lists
  `exact` on `X402_NETWORK` for `x402Version: 2`, then an unpaid verify with a throwaway payer that is
  **never** `payTo` (CDP refuses a self-send before the signature) expecting an explicit invalid
  (`answer === 'invalid'`; HTTP 400 on CDP, 200 on x402.org, both pass); prints categories only, never a
  secret or raw body; exit 0/1. Listed on the lead's deploy checklist as a pre-flight.
- **`rag-widget/CLAUDE.md`:** a short "/v1 x402 rail" section (headers, flag, 503/402/501 meanings,
  the no-secrets rule).

### Tests (jest, offline; the SDK is used for codecs and types, the facilitator is mocked)

1. `x402Config`: table of env combinations → config or problem code; secrets never appear in
   `x402Problem().text`.
2. `x402Protocol`: `amount === String(price_usd_micros)` (6 dp identity); domain per network equals
   the fixture (both networks); `extra.quote_id`/`quote_expires_at` present for transcribe and absent for
   query; `PAYMENT-REQUIRED` header decodes (with the SDK's decoder) to the body; `decodeSignature`
   returns null on garbage and a payload on a fixture built with `@x402/evm`'s client helper over a
   throwaway viem account (unit, no network).
3. `x402Outcomes`: classification table including the pineywoodsweb facts as named cases: CDP 400 +
   explicit body → `invalid`; `self_send_not_allowed` → `reasonKind 'self-send'`; x402.org 200 `isValid:false`
   → `invalid`; 200 "No facilitator registered" → `concern 'no-facilitator'`; settle 2xx `success:false`
   → `refused`; 500 with `transaction` → `unknown`; `settlement_pending` → `unknown`; thrown timeout →
   `unknown`. Redaction: for a fixture payload + JWT, no sensitive substring survives `safeCode`, and
   `logPaymentFailure` output JSON contains none of them (string search over the whole line).
4. `facilitatorClient`: `createAuthHeaders` returns per-path objects; with CDP keys `generateJwt` (mocked)
   is called once per call with method/host/path bound and `expiresIn: 120`; without keys, empty
   headers; signing throw → `FacilitatorAuthError` and no fetch (mock fetch asserts zero calls).
5. `x402Ledger`: transitions win/lose on the conditional update (mocked model), `findByNonce`.
6. `x402Payment` middleware: inert (flag off / no secret / no header / keyed route); 503 on config
   problem with fixed text; transcribe 402 with the quote's micros and `extra.quote_id`; collection
   query 402 with the flat fee; unknown collection 404; ineligible path 401 without token and pass-through
   with `ct_`; malformed signature 400; valid signature 501 and `req.x402` populated; nothing logged on
   the plain 402.
7. `v1EdgeAuth` passthrough when `req.principal` is set (both modes); `v1GatewayAuth.test.ts` and
   `v1ForwardAuthController.test.ts` green with assertions unchanged.
8. `readQuote` D1: x402 entry readable by an x402 principal, not by a keyed principal; keyed entries
   unchanged.
9. Guardrails green; full suite at the §1 bar; `npm run build` clean (the probe compiles).

### Done criteria / not verified

As §4. Not verified in P2 and said so: no facilitator was called (mocked), no chain read; the probe is
exercised by the lead/owner before P3's live check. Review artifacts `docs/review/t3-p2/`. Handoff
records the exact package versions resolved.

### Stop-and-escalate triggers

- `@x402/evm`'s `ExactEvmScheme` cannot be driven without `@x402/express` (then the builder shows the
  minimal core-only call sequence that works, or escalates before writing a parallel implementation).
- `extra` rejects custom keys (`quote_id`) at the SDK or facilitator level (then `quote_id` moves into
  `resource.url` as a query parameter and the binding is on the URL; escalate first).
- Anything that would require settling in P2, or any outbound call in a test.

## 9. Lead rulings on the P2 plan; P2 cleared (2026-10-17, intake-lead)

- **R10 accepted (deviation D1 to R1):** at 402 time there is no payer, so x402 quotes are cached
  under the `x402` sentinel with `userId null` and an unguessable `quote_id`; `readQuote` relaxes the
  owner check only for `authMode === 'x402'`. Conditions: the quote id carries ≥128 bits of entropy
  (the existing `qt_` ids do); the binding at pay time is the signed amount == the quote's
  `price_usd_micros` **and** the presented `extra.quote_id` resolving to a live quote **and** the
  nonce unused; a quote is consumed on first successful settle (second presentation = replay → 409,
  nothing created). `quote_id` in `extra` is not signed by EIP-3009 (pineywoodsweb's resource note
  applies), which is fine because the buyer can only ever obtain the job the presented quote priced.
- **R11 accepted:** x402-eligible routes are `POST /v1/transcribe` and `POST /v1/collections/{id}/query`
  only. Transcript, status and list reads stay free under ownership or a `ct_` token (plan: "the token
  gives free reads"). No paid transcript in T3.
- 503 "not configured" before any outbound call, signed requests → 501 in P2, `v1EdgeAuth`
  passthrough when a principal is already set — accepted as written.

**P2 cleared**, to queue on the P1 handoff head.

---

## 10. Phase-3 plan: `feat/t3-x402-settle-path` (drafted 2026-10-17 against the P2 head-to-be; hand off on the P2 handoff head once intake-lead clears it)

### Objective

Money moves, in the locked order: bind → verify → identify the payer → cheap pre-validation → settle →
ledger → credit the shadow wallet → create the collection and job through the **existing** `accept()`
(or run the **existing** collection query) with a synthesized payer principal → mint `ct_` →
`PAYMENT-RESPONSE`. Settle refused → 402 and nothing created. Settle unknown → 502 with the facts and
nothing created (R8). Job creation fails after settle → the credit stays in the shadow wallet, the
payment is `credited`, the caller gets the facts. Replay of a nonce or a consumed quote → 409, nothing
created (R10). Plus the 30-day retention sweep (R4) and the reconciliation script (R8).

### Assumptions

- Branch off the P2 handoff head; P2 rework merged forward. Never `main`, never push.
- All P2 pieces exist as planned (`req.x402`, protocol wrappers, outcomes, ledger, `consumeQuote`).
- **F13 (found while drafting): two more key-shaped FKs.** `ingest_jobs.api_key_id` (015) and
  `token_transactions.api_key_id` (012) both `REFERENCES programmatic_api_keys(id)`, so the sentinel
  `keyId 'x402'` must **never** reach a column: `accept()` passes `apiKeyId: principal.authMode === 'x402' ? null : principal.keyId`
  to `IngestJob.create` and `debitUsd`; `chargeFlatFee` likewise; `recordSpendInRedis(principal.keyId, …)`
  is harmless (Redis only) but is skipped for x402 to keep the key spend counters clean. A test asserts
  no `'x402'` string is ever written to a model.
- The payer principal: `{ authMode: 'x402', keyId: 'x402', publicKeyId: 'x402', ownerUserId: payerUser.id, scopes: ['read','write','query'], allChannels: true, allowedChannelIds: [], rateLimitPerMinute: 30, tokenBudgetPeriod: null }`
  (R1). `checkIngestBudget` then checks only the owner wallet, which the credit has just funded.
- Payer identity = the address the **facilitator** recovered on verify (`payer`), cross-checked equal
  to `payload.payload.authorization.from`; never a header.
- Credits are tokens via `usdMicrosToTokens` (R2); the debit uses the same conversion, so a settled
  transcribe leaves the shadow wallet at exactly its pre-payment balance plus any per-video refunds
  (which then stay as credit the payer can spend on later queries — the plan's "credit to the shadow
  wallet (no on-chain refunds)").

### Flow (the middleware's signed branch, replacing P2's 501)

0. `req.x402.payload` decoded (P2). `nonce = nonceOf(payload)`; malformed/absent → 400.
1. **Replay guard:** `x402Ledger.findByNonce(network, nonce)` → row exists → **409** problem
   `This payment authorization was already presented` with extensions `{ payment_id, status, tx_hash?, job_id?, collection_id? }`
   (never a 402: a 402 would make the client sign a new nonce). Settled rows answer the same 409 (R10:
   "replay → 409, nothing created").
2. **Binding (R10):** `findMatching(accepts, payload)` must return the rebuilt requirements;
   `payload.accepted.amount === requirements.amount` (= the quote's `price_usd_micros` for transcribe,
   the flat fee for query); for transcribe `payload.accepted.extra.quote_id` must equal the quote the
   middleware re-read in this request and that quote must be live (`readQuote` non-null, not expired);
   `accepted.payTo` === `X402_PAY_TO`, `network` === configured. Any mismatch → 402 with a **fresh**
   `PAYMENT-REQUIRED` (new quote if the old one expired) and `error` text naming the field; logged
   `x402-verify-failed` cause buyer / `binding`.
3. **Verify:** `x402Protocol.verify(payload, requirements)` → `classifyVerify`: `invalid` → 402 with
   the redacted reason + fresh `PAYMENT-REQUIRED`, log buyer; `rejected`/`unreachable`/`auth-failed`/
   `malformed` → **503** problem `payment facilitator unavailable` (`Retry-After: 30`), log
   facilitator/config; nothing moved in any of these. `valid` → `payer` (address).
4. **Payer:** `ensurePayerUser(network, payer)` (P1) → `payerUser`; build the payer principal.
5. **Pre-validation (cheap, before settle):** transcribe: the quote's sources still expand to ≥1 video
   (already true by the quote cache; no new YouTube calls), title valid; query: the collection exists
   and `collection.userId === payerUser.id` (**payer == owner rule**) else 403 `This collection is not
   owned by the paying address` — before settle so a wrong-owner payment costs nothing; also the
   collection has ≥1 completed video else 409 `collection is not ready`.
6. **Settle:** `x402Protocol.settle(payload, requirements)` → `classifySettle`:
   - `refused` → ledger `recordVerified` + `markFailed` (one row, status `failed`, reason), 402 with
     `PAYMENT-RESPONSE { success: false, errorReason }` and a fresh `PAYMENT-REQUIRED`, log
     `x402-settle-failed`. Nothing created.
   - `unknown` → ledger row status `unknown` with `tx_hash` if named, **502** problem
     `settlement result unknown; do not pay again` with extensions `{ payment_id, tx_hash?, authorization_nonce, pay_to, amount_atomic, check: 'look up the transaction (or the nonce on the USDC contract) before paying again; presenting the same PAYMENT-SIGNATURE again is safe' }`
     (and on replay step 1 answers 409 with the same facts), log `x402-settle-unknown`. The SDK's single
     `settlement_pending` retry happens inside `settle()`. Nothing created.
   - `settled` → step 7.
7. **One transaction (`sequelize.transaction`):** `x402Ledger.recordVerified(...)` then `markSettled(id, tx)`
   (or a single insert with status `settled`; the builder picks, tests cover both transitions),
   `tokenTrackingService.creditUsd(payerUser.id, amountMicros, \`x402:${paymentId}\`, paymentId, t)`,
   commit. From here the payer owns the money as wallet credit whatever happens next.
8. **Side effect through the existing code:**
   - transcribe: `createCollectionRow(payerPrincipal, title)` (P1's x402 branch skips `ApiKeyChannel`),
     then `ingestJobService.accept(payerPrincipal, collection, { quote_id }, nonce)` with
     `idempotencyKey = nonce` (the plan's "nonce = idempotency key"; `ingest_jobs.idempotency_key` is
     unique per user, and the payer user is per address, so a replayed nonce that somehow passed step 1
     still resolves to the same job). `accept()` debits the just-credited wallet at the quote price
     (`apiKeyId null`, F13). On success: `IngestJob.update({ x402PaymentId })`, `consumeQuote(quote_id)`,
     `collectionTokenService.mint(collection.id)`, `x402Ledger.markCredited? no — stays settled`
     (status `settled` = money in, job exists; `credited` is reserved for "money kept as credit, no
     job"). On throw: `cleanupQuietly(collection)` (existing), ledger `markCredited(id)` with the error,
     **500** problem `payment settled but the job could not be created; the amount is credited to your
     wallet` with `{ payment_id, tx_hash, credited_usd }`, log `x402-job-failed`.
   - query: `v1QueryService.query({ principal: payerPrincipal, channel: collection, question, sessionId, billing: 'flat' })`
     (debits the flat fee from the credit, `apiKeyId null`); on throw after settle: same `credited` +
     500 shape (money kept; the next query can spend it).
9. **Response:** `PAYMENT-RESPONSE` = `encodePaymentResponseHeader(settleResult)`; transcribe **202**
   `mapJob(job)` + `collection_token` + `payment: { id, network, tx_hash, amount_atomic, payer }`; query
   **200** the existing result + `payment`. `touchAccess(collection)` (R4) on both.
10. `req.principal = payerPrincipal` is set only for the lifetime of this request; the controllers
    are not called by the middleware — the middleware does steps 0–9 and `res.end()`s. (Alternative:
    set `req.principal` and `next()` into the existing controller with a `req.x402.settled` flag; the
    builder picks whichever keeps the controllers untouched; the plan's preference is the first so
    `transcribe`/`queryCollection` stay key-only code paths.)

### Other files

- **`src/services/x402/x402RetentionSweep.ts`** (R4; `staleVideoSweep` pattern): every
  `X402_RETENTION_SWEEP_MINUTES` (60), select `channels` with `kind='collection'` **joined to users with
  `user_kind='x402_payer'`** and `last_accessed_at < now − X402_RETENTION_DAYS (30)` (null
  `last_accessed_at` → use `created_at`), batch 50, `channelService.deleteChannel(id, userId)` each
  (drops the Qdrant collection by the resolver, destroys the row; `collection_tokens` cascade), logs
  one line per deletion with ids only; no-op under `NODE_ENV=test`; registered in `app.ts` beside the
  other sweeps and stopped on shutdown. **Test (reviewer's ask): a keyed user's collection with an
  older `last_accessed_at` is never selected.** `touchAccess(channel)` helper updates
  `last_accessed_at` (throttled: skip if touched < 5 min ago) and is called from: P1's token verify,
  `getJob`/`getCollection`/`listChannelSources`/transcript endpoint when the principal is a token or
  x402 principal, and the paid query. Keyed users' collections are never touched (column stays null →
  never selected, by the join anyway).
- **`scripts/x402-reconcile-credit.ts`** (R8; ts-node, **dry-run by default**, `--apply` to write):
  args `--payment <id> --tx <hash>`; loads the `unknown` row, prints the facts, and with `--apply`
  runs step 7's transaction (`markSettled` from `unknown` + `creditUsd`) then `markCredited` — never
  creates a job (the human decides whether to re-run the request with the credit). The lead's deploy
  checklist carries "verify the tx on basescan before `--apply`".
- **`/v1/usage` for a payer principal:** out of scope (keyed only); note for T4.
- **`rag-widget/CLAUDE.md`:** the state machine (`verified → settled | failed | unknown`,
  `settled → (job) | credited`), the 409/402/502/503 meanings, "never 402 after settle".

### Tests (jest, offline; facilitator mocked at `x402Protocol.verify/settle`)

1. Replay: a known nonce → 409 before any facilitator call (assert zero verify calls), with the
   original job/collection ids when settled, with the unknown facts when unknown.
2. Binding table: amount mismatch, unknown quote, expired quote, wrong payTo, wrong network → 402 +
   fresh `PAYMENT-REQUIRED`, zero settle calls.
3. Verify outcomes → status codes; payer mismatch (`verify.payer !== authorization.from`) → 402.
4. Pre-validation: query on a collection owned by another user → 403 before settle; not-ready → 409.
5. Settle refused → 402, ledger `failed`, no user/collection/job rows created (assert model mocks).
6. Settle unknown → 502 with the facts, ledger `unknown` with tx when present, nothing created;
   `settlement_pending` path.
7. Settled transcribe: ledger `settled`, `creditUsd` once with the amount, `createCollectionRow` with
   an x402 principal (no `ApiKeyChannel`), `accept()` called with `idempotencyKey = nonce` and
   `apiKeyId null` reaching `IngestJob.create`/`debitUsd`, `consumeQuote` called, `ct_` minted, 202 body
   shape, `PAYMENT-RESPONSE` decodes to the settle result, `last_accessed_at` touched.
8. `accept()` throws after settle → `credited`, 500 with `credited_usd`, collection cleaned up, no
   second credit.
9. Settled query: owner rule, flat fee debited from the credit (`chargeFlatFee` with `apiKeyId null`),
   200 + payment, `recordSpendInRedis` not called for x402.
10. Sentinel never persisted: a property-style test over the mocked models asserts no create/update
    payload contains `'x402'` in an id column.
11. Retention sweep: selection (payer-owned + stale → deleted; keyed user's stale collection never
    selected; payer-owned fresh never selected), batch cap, `deleteChannel` called with the owner id,
    `NODE_ENV=test` no-op, `touchAccess` throttle.
12. Reconcile script: dry-run writes nothing; `--apply` moves `unknown → settled`, credits once,
    marks `credited`; refuses a non-`unknown` row.
13. Existing: `ingestJobService.test.ts`, `ingestCompletionFlow.test.ts`, `v1CollectionController.test.ts`,
    `v1TranscribeFlow.test.ts`, `v1QueryService.test.ts` green, assertions unchanged; guardrails green.

### Done criteria / not verified

As §4; review artifacts `docs/review/t3-p3/`. Not verified in P3: anything against a real facilitator
or chain (P4's live check on Sepolia is the first); `settlement_pending` only as a mocked shape.

### Stop-and-escalate triggers

- `accept()` cannot be called with `apiKeyId null` without changing a model constraint (then the
  FK fact in F13 was misread; stop).
- The SDK's settle result cannot be re-encoded into `PAYMENT-RESPONSE` without the HTTP middleware
  (then use `encodePaymentResponseHeader` from `@x402/core/http` directly; escalate only if that is
  not exported).
- Any temptation to answer 402 after a settle, or to retry settle beyond the SDK's one
  `settlement_pending` retry.

## 11. P3 cleared (2026-10-17, intake-lead)

Section 10 accepted as written: the locked order (replay guard → binding → verify → payer user →
pre-validation before settle → settle → one transaction for ledger + credit → accept/query →
`ct_`, consume quote, `PAYMENT-RESPONSE`), `unknown` → 502 with nothing created, post-settle failure →
ledger `credited` + 500 with `credited_usd`. **F13 confirmed:** the `x402` sentinel key id is never
persisted — `api_key_id` is NULL on `ingest_jobs` and `token_transactions` for payer principals, with a
test that asserts it at every persistence point. Reviewer: the money-path bar is the same as T1/T2
plus "no row created when settle refuses or is unknown" and "never two settles for one nonce".

**P3 cleared**, to queue on the P2 handoff head.

### 11a. P1 deviation D2 (builder, lead-approved 19:24Z)

Shadow-user identity is per (network, address): `auth0_id = x402|eip155:<chain>:<addr>` as planned,
and the synthetic email becomes `x402+<chainId>.<addr>@x402.invalid` so `users.email UNIQUE` holds
when one wallet pays on Sepolia and on mainnet against the same DB. Rationale: different chains are
different balances and must not share a shadow wallet.

---

## 12. Phase-4 plan: `feat/t3-edge-discovery` (drafted 2026-10-17 against the P3 head-to-be; hand off on the P3 handoff head once intake-lead clears it)

### Objective

Put the rail on the wire: the APISIX route that lets a keyless `/v1` request reach the x402 middleware
with the gateway secret and the auth-mode header, the overlay configuration (public values in the
ConfigMap, CDP key from the `x402-cdp` Secret), discovery (Bazaar extension on the 402 and the
`/.well-known/x402` file, R9), the `@x402/fetch` buyer script the lead runs for the live check, and the
inputs the lead's deploy checklist needs. No new business logic; the middleware already does the work.

### Assumptions

- Branch off the P3 handoff head; P3 rework merged forward. Never `main`, never push, **never
  `kubectl`**: manifest edits only; applying them is the human's deploy.
- R3 as ruled: APISIX `real-ip` plugin with the ingress-nginx source in `trusted_addresses`,
  `limit-count` keyed on `remote_addr`. The builder cannot read the cluster; it records the
  `trusted_addresses` value as a **placeholder the lead fills from the cluster** (`kubectl -n ingress-nginx get pods -o wide` / the pod CIDR), the same way `__GATEWAY_SECRET__` is substituted today.
- Naming (section 7): Secret **`x402-cdp`** with keys `CDP_API_KEY_ID`, `CDP_API_KEY_SECRET`; public
  config in the existing `gcp-config` ConfigMap (`kubernetes/overlays/production/gcp-config.yaml`,
  which the k3s overlay inherits via `resources: ../production`).
- The keyed route is unchanged (plan). The production ingress already sends `/v1` to
  `apisix-gateway-svc:9080`; no ingress change for `/v1`. `/.well-known/x402` needs one.

### Files to touch

**APISIX (`kubernetes/base/apisix/`)**

- New `routes/v1-x402.json`:
  - `name: "v1-x402"`, `desc` ≤256 chars, `uris: ["/v1/transcribe", "/v1/collections/*/query"]`
    (R11: the two eligible paths; `*` is APISIX's single-segment wildcard — verify against the
    APISIX version in `apisix.yml`; if `*` is only valid as a suffix, use `uris: ["/v1/transcribe", "/v1/collections/*"]`
    plus `vars` on the method and let the app 401 non-query paths), `methods: ["POST", "OPTIONS"]`,
    **`priority: 10`**, **`vars: [["http_x_api_key", "!", "~~", ".+"]]`** (no `X-API-Key` header; a
    keyed request falls through to `v1-programmatic-api` as today).
  - `plugins`: `real-ip { source: "http_x_forwarded_for", trusted_addresses: ["__INGRESS_CIDR__"], recursive: true }`;
    `proxy-rewrite { headers: { set: { "X-Gateway-Secret": "__GATEWAY_SECRET__", "X-LLM-Auth-Mode": "x402" }, remove: [the same eight X-LLM-*/rate headers as v1-api.json] } }`;
    **no `forward-auth`**; `limit-count { count: 30, time_window: 60, key_type: "var", key: "remote_addr", rejected_code: 429, rejected_msg: <problem+json like v1-api.json but "x402 rate-limit of 30 requests per minute per address exceeded">, policy: "redis", redis_host: "redis", redis_port: 6379, redis_timeout: 1000, allow_degradation: true }`;
    `cors { allow_origins: "*", allow_methods: "POST,OPTIONS", allow_headers: "Content-Type,PAYMENT-SIGNATURE,X-Request-Id,Idempotency-Key", expose_headers: "PAYMENT-REQUIRED,PAYMENT-RESPONSE,Retry-After,X-Request-Id", max_age: 3600 }`;
    `request-id` and `prometheus` as the other routes; upstream `api-service:3001` with the v1
    timeouts (settle can take tens of seconds: `read: 90`).
  - Also apply `real-ip` to `v1-api.json` and `mcp-shim.json`? **No** — out of T3 scope; note for the
    lead that `mcp-shim.json`'s per-IP `limit-count` on `remote_addr` has the same ingress-IP problem
    today (finding, not a change).
- `apply-config.sh`: a third `apply "routes/v1-x402" "$(route_file v1-x402.json)"` line and a second
  substitution `__INGRESS_CIDR__` ← `APISIX_TRUSTED_INGRESS_CIDR` (env on the configure Job, from the
  ConfigMap; validated as a CIDR list the way the secret is validated for sed-safety).
- `kubernetes/base/kustomization.yaml`: add `apisix/routes/v1-x402.json` to the `apisix-config`
  `configMapGenerator` files (the stable name keeps the Job spec unchanged; the lead re-runs the Job:
  `kubectl -n rag-widget delete job apisix-configure --ignore-not-found` then apply, per `rag-widget/CLAUDE.md`).
- `kubernetes/base/apisix.yml`: the configure Job gets `APISIX_TRUSTED_INGRESS_CIDR` from
  `gcp-config`.

**Overlay / config**

- `kubernetes/overlays/production/gcp-config.yaml` (inherited by k3s): `X402_ENABLED: "true"`,
  `X402_NETWORK: "eip155:84532"` (Sepolia first; the lead flips to `eip155:8453` for the mainnet proof
  as a checklist step), `X402_PAY_TO: "<owner's receive-only address>"` (placeholder the lead fills;
  public), `X402_FACILITATOR_URL: ""` (empty = default by network, §8), `X402_PUBLIC_ORIGIN: "https://llmexpert.io"`,
  `X402_MAX_TIMEOUT_SECONDS: "120"`, `X402_RETENTION_DAYS: "30"`, `APISIX_TRUSTED_INGRESS_CIDR: "<filled by the lead>"`.
- `kubernetes/overlays/production/kustomization.yaml` api-service env patch: the `X402_*` keys via
  `configMapKeyRef: gcp-config`, plus `CDP_API_KEY_ID` / `CDP_API_KEY_SECRET` via
  `secretKeyRef: { name: x402-cdp, key: … }` marked `optional: true` so a Sepolia-only deployment
  without the Secret still starts (the app's `x402Problem` reports `auth-misconfigured` only when one of
  the two is set).
- `kubernetes/x402-cdp-secret.example.yml` (like `apisix-secret.example.yml`): the two keys with
  `REPLACE_ME`; never a real value. `.gitignore` already ignores real secret files? (builder checks; if
  not, add `kubernetes/*-secret.yml`).
- NetworkPolicy: unchanged (api-service already accepts ingress from `apisix-gateway`; egress to
  `api.cdp.coinbase.com` / `x402.org` goes out the node like Replicate/YouTube — builder confirms no
  egress policy blocks 443; if one exists, add the rule and say so).

**Discovery**

- Bazaar (`§2e`): the 402 from the middleware gains `extensions.bazaar` built with
  `declareDiscoveryExtension` from `@x402/extensions/bazaar` (add the dependency, pinned): transcribe
  `info.input { type: "http", method: "POST", bodyType: "json", body: { url: "https://www.youtube.com/watch?v=…", quality: "standard" } }`,
  `info.output { type: "json", example: <mapJob shape with collection_token> }`; query
  `info.input { … body: { query: "…" } }`; `resource.serviceName: "llmexpert"` (≤32 ASCII),
  `tags: ["transcription","youtube","rag"]`, `description` per route. Included only on the plain 402
  (price discovery), not on failure 402s. The facilitator catalogs it after the first settlement; nothing
  else to publish.
- `/.well-known/x402` (R9): Express handler in `app.ts` **before** the SPA fallback, GET only, no auth,
  `Cache-Control: public, max-age=300`, body `{ version: 2, resources: [ { url: "<origin>/v1/transcribe", method: "POST", network, asset, payTo, description }, { url: "<origin>/v1/collections/{id}/query", … } ] }`
  or `{ version: 2, resources: [] }` when `x402Problem()` is non-null (never advertise a price we cannot
  take — pineywoodsweb's rule). Ingress path `/.well-known/x402` → `apisix-gateway-svc:9080` in
  **both** `kubernetes/ingress.yml` and `kubernetes/overlays/production/ingress-prod.yaml` (before the
  `/` catch-all), and a fourth APISIX route `well-known.json` (GET, no auth, `limit-count` per IP 60/min,
  CORS GET, upstream api-service) added to `apply-config.sh` and the generator. `/.well-known/402index-verify.txt`
  and other directories are **not** in scope (owner's choice later).

**Buyer script and probe**

- `scripts/x402/buyer.ts` (ts-node; devDependencies `@x402/fetch` 2.28.0, `viem`): `--origin`
  (default `https://llmexpert.io`), `--key` or `X402_BUYER_KEY` from the shell (never a file in the
  repo), `--url <youtube url>` (transcribe) or `--collection <id> --query "<q>"`; prints each step
  (402 requirements with amount/asset/network/`extra.quote_id`; the signed authorization's nonce prefix
  and `validBefore`; the second response status, `PAYMENT-RESPONSE` decoded, the body); never prints
  the key or the full signature. Uses `wrapFetchWithPayment` (or the 2.x equivalent) with an
  `@x402/evm` signer over `privateKeyToAccount`. A `--poll` flag polls `GET /v1/jobs/{id}` with
  `Authorization: Bearer <collection_token>` until terminal, then `GET /v1/videos/{ytId}/transcript?collection_id=…`
  by token. This is the lead's live-check tool; the rig never runs it with a funded key.
- The P2 probe stays; the checklist runs it first.

### Lead's deploy-checklist inputs (what P4 hands over, for `T3` deploy)

1. Owner creates Secret `x402-cdp` (`CDP_API_KEY_ID`, `CDP_API_KEY_SECRET`) in `rag-widget` **before**
   the mainnet step; Sepolia needs none (x402.org).
2. Fill `X402_PAY_TO` and `APISIX_TRUSTED_INGRESS_CIDR` in `gcp-config.yaml` from the cluster;
   `X402_NETWORK: eip155:84532` for the rehearsal.
3. Migration 018 runs in the init container with `release/t3`.
4. APISIX: `kubectl -n rag-widget delete job apisix-configure --ignore-not-found`, apply the overlay,
   wait for the Job; `kubectl -n rag-widget logs job/apisix-configure` shows four routes applied;
   `curl -s -X POST https://llmexpert.io/v1/transcribe -H 'Content-Type: application/json' -d '{"url":"…"}'`
   → 402 with `PAYMENT-REQUIRED` and the JSON body (no key); the same with a valid key → 202 (keyed
   route untouched); `GET /.well-known/x402` → 200.
5. Probe: `scripts/x402/facilitator-probe.ts` with the shell-only values; exit 0 (domain matches,
   `exact` on the network listed, unpaid verify explicitly invalid).
6. Live Sepolia (plan's verify list): buyer script transcribe → 202 with `collection_token` and
   `payment.tx_hash`; `x402_payments` row `settled`, `token_transactions` `x402_credit` then `ingest`
   net zero; poll by token to `completed`; paid query → 200 with `fee_usd` and a second `settled` row;
   transcript by token → 200; USDC at `payTo` on Sepolia; replay the same `PAYMENT-SIGNATURE` → 409;
   a payment with a wrong amount → 402 and no rows; another address querying that collection → 403
   and no settle; logs: no payload/signature/JWT in any line.
7. Rate limit: 31 keyless POSTs in a minute from one address → 429 from the gateway; keyed traffic
   unaffected.
8. Retention: not exercised live (30 days); unit-tested. Reconcile script: dry-run on a fake id shows
   the refusal path.
9. Mainnet proof, last: flip `X402_NETWORK` to `eip155:8453`, Secret present, probe again, one $1
   transcribe (owner's wallet), then flip back or leave per the owner.
10. Rollback: `apisix-configure` with the route file removed re-converges etcd (delete the route by
    name through the Admin API is also fine); `X402_ENABLED: "false"` makes the middleware inert
    without a route change; image rollback tag `api-service:pre-t3`.

### OpenAPI change list (for the lead; mirrors from code when P4 is handed to review)

1. **Security schemes:** add `x402Payment` (described as "HTTP 402 x402 v2: `PAYMENT-REQUIRED` /
   `PAYMENT-SIGNATURE` / `PAYMENT-RESPONSE` headers; payer identity is the verified payment") and
   `collectionToken` (bearer `ct_…`, read-only, one collection) beside `apiKey`.
2. **`POST /v1/transcribe` and `POST /v1/collections/{id}/query`:** security `[apiKey] | [x402Payment]`;
   new **402** response documented with the `PAYMENT-REQUIRED` header (base64 `PaymentRequired`) and the
   same JSON body (schema `X402PaymentRequired`: `x402Version`, `resource`, `accepts[]` with
   `scheme, network, amount, asset, payTo, maxTimeoutSeconds, extra { name, version, quote_id?, quote_expires_at? }`,
   `error`, `extensions?`); **409** (replay / consumed quote, problem+json with `payment_id`, `status`,
   `tx_hash`, `job_id`, `collection_id` extensions); **502** (settlement unknown, problem+json with the
   facts); **503** (facilitator unavailable / not configured, `Retry-After`); response header
   `PAYMENT-RESPONSE` on 202/200; response body gains `payment { id, network, tx_hash, amount_atomic, payer }`
   when paid by x402.
3. **`collection_token`** on the 202 of `transcribe` and `createCollection` (returned once; P1).
4. **Read endpoints by token** (`GET /v1/jobs/{id}`, `GET /v1/collections/{id}`, `GET /v1/collections/{id}/sources`,
   `GET /v1/videos/{youtubeId}/transcript`): security `[apiKey] | [collectionToken]`; transcript
   `collection_id` becomes optional when a token is presented; remove the two "added in T3" notes
   (`:590-591`, `:650`).
5. **`GET /.well-known/x402`** (outside the `/v1` servers block, or documented as a separate server):
   200 `{ version, resources[] }`.
6. **Problem types:** new `type` URIs for `payment-replayed`, `settlement-unknown`,
   `facilitator-unavailable`, `x402-not-configured`, `not-owner`.
7. `IngestJob` schema: `x402_payment_id` (nullable); `Usage` unchanged in T3.

### Tests

1. Route JSON: a unit test loads the four route files and asserts: `v1-x402` has `priority` > the keyed
   route's, the `vars` absence rule, no `forward-auth`, `proxy-rewrite` sets both headers and removes the
   eight, CORS lists exactly the three request / two response names, `limit-count` on `remote_addr` with
   `real-ip` present; `v1-api.json` and `mcp-shim.json` unchanged byte-for-byte from the P3 head
   (fixture copies); placeholders `__GATEWAY_SECRET__` and `__INGRESS_CIDR__` appear only where expected;
   `apply-config.sh` applies four routes.
2. `apply-config.sh` `--dry-run` (add a flag if absent) renders valid JSON for all four files with the
   placeholders substituted (run under `sh` in jest via `child_process`, no network).
3. Bazaar extension: present on the plain 402 (both routes), absent on failure 402s, validates against
   the extension's JSON schema (the package exports it), `serviceName` ≤ 32.
4. `/.well-known/x402`: 200 shape when configured, `resources: []` when not, cache header, 404 for
   other methods; SPA fallback still serves `/settings` etc. (regression).
5. Buyer script: compiles; a unit test over its request builder (no network) asserts the headers it
   sets and that the key never appears in its log formatter output.
6. Overlay: `kustomize build kubernetes/overlays/k3s` succeeds (if `kustomize`/`kubectl kustomize` is
   on the builder's machine; otherwise say so) and the rendered api-service env contains the `X402_*`
   keys and the optional `x402-cdp` refs; both ingress files contain `/.well-known/x402` before `/`.
7. Full suite at the §1 bar; guardrails green.

### Done criteria / not verified

Manifests committed, never applied. Not verified: anything on the cluster (route application, CIDR,
real client IP), the live Sepolia sequence, mainnet — all on the checklist above. Review artifacts
`docs/review/t3-p4/`. Handoff lists the two placeholders the lead must fill and the exact
`kubectl` sequence (copied from the checklist, for the lead's doc).

### Stop-and-escalate triggers

- APISIX's `vars` operator for "header absent" differs from `["http_x_api_key", "!", "~~", ".+"]` in
  the deployed version (check `apisix.yml`'s image tag against the APISIX docs for that version; if
  unsure, escalate with the exact version).
- `real-ip` is not bundled in the APISIX image in use.
- `@x402/extensions` pulls a dependency that conflicts with `@x402/core` 2.28.0.

## 13. P4 cleared; lead inputs (2026-10-17, intake-lead)

Section 12 accepted as written: route `v1-x402.json` (priority 10, POST only, `no X-API-Key` var,
real-ip + `limit-count` 30/min on `remote_addr`, proxy-rewrite sets the gateway secret and
`X-LLM-Auth-Mode: x402` and strips every client `X-LLM-*`, no forward-auth, CORS for the three payment
headers), ConfigMap `X402_*` public values, optional `x402-cdp` `secretKeyRef`s so a Sepolia-only
deploy starts without the CDP key, Bazaar on the plain 402, `/.well-known/x402`, the `@x402/fetch`
buyer script and the probe. Deploy-checklist inputs and the 7-item OpenAPI list noted; the lead
mirrors OpenAPI from the P4 code at handoff.

- **`APISIX_TRUSTED_INGRESS_CIDR`:** the lead sets it to the k3s node's pod CIDR (see the deploy
  checklist; `kubectl get node -o jsonpath='{.items[0].spec.podCIDR}'`). Rationale: ingress-nginx pod
  IPs change on restart; every workload in that CIDR is ours on this single-node cluster.
- **Sepolia first, mainnet last** — as planned; `X402_NETWORK` flips only after the Sepolia sequence
  passes and the owner says so.
- **Finding, recorded in the plan's open items, not a T3 change:** `mcp-shim.json`'s per-IP
  `limit-count` on `remote_addr` sees the ingress IP today, so it rate-limits all clients as one.

**P4 cleared**, to queue on the P3 handoff head. T3 planning complete.

## 14. Owner inputs (public values only)

- `X402_PAY_TO` = `0xE83376A42D248166Df738112D922fb4f9a656B30` (given by the owner 2026-10-17; valid
  EIP-55 checksum). Receive-only Base address; the same address receives on Base Sepolia.
- `x402-cdp` Secret: **created by the owner 2026-10-17 21:3xZ** in namespace `rag-widget` with keys `CDP_API_KEY_ID` and `CDP_API_KEY_SECRET` (lead verified the key names and non-empty lengths only).

## 15. P1 handed to review; rulings R12/R13 (2026-10-17 19:37Z)

Builder: `feat/t3-schema-tokens` @ `7a57dc1` (one commit off `2496ba8`, unpushed). jest 1441 / 0,
lint 0 / 1168, build clean, migration 018 validated both orders + rollback (56 PASS). Deviations
listed in `docs/review/t3-p1/00-builder-handoff.md` (D2 email; `token_transactions.x402_payment_id`
for R2; token route allowlist; idempotency store drops `collection_token`; `getJob` allowlist also
narrows scoped API keys — the last one is a behaviour change for keyed users: reviewer to confirm it
only removes access a scoped key never should have had).

- **R12 — `ct_` reads through APISIX (P4):** the keyed route's forward-auth 401s a key-less request,
  so `v1-x402.json` must also match the six token-read GET paths (`vars`: no `X-API-Key`), same
  real-ip + per-IP limit, no forward-auth. Planner amends the staged P4 packet.
- **R13 — token transport:** **drop `?collection_token=`**. A `ct_` is sent only as
  `Authorization: Bearer ct_…`. Query strings land in morgan, APISIX and ingress access logs; a
  bearer header does not. The P1 code that accepts the query form is removed in P1 rework (reviewer
  adds it as a finding), the OpenAPI `collectionToken` security scheme is `http bearer`, and
  the api-service logger never prints the `Authorization` header (reviewer checks morgan's format).

## 16. P1 closed (2026-10-17 19:42Z)

Reviewer cleared `feat/t3-schema-tokens` @ `9bf9daf` after the R13 rework (bearer-only `ct_`, query
form removed, negative tests in both modes). Evidence `docs/review/t3-p1/01-review-reviewer.md` +
re-review; independent 1441 / 0, lint 0 / 1168, build green, migration 018 56 PASS; the
`getJob` narrowing accepted under the B4 allowlist contract; F13 persistence test is P3 work (P1 must
not be used with a payer principal until P3). Lead's independent run in a throwaway worktree at
`9bf9daf`: 1441 passed / 0 failed, lint 0 / 1168, `tsc --noEmit` clean, zero query-string token
reads in `src/`. P2 in progress on top.

## 17. P2 handed to review; ruling R14 (2026-10-17 20:04Z)

Builder: `feat/t3-x402-402-path` @ `909b51a` on P1 `9bf9daf` (+ docs `5ba8182`), unpushed. jest 1567 / 0,
lint 0 / 1168, build clean, mutation checks 25/25, no outbound call in tests. Pinned `@x402/core`
2.28.0, `@x402/evm` 2.28.0, `@coinbase/cdp-sdk` **1.57.1** (what pineywoodsweb runs live, one release
behind; accepted), viem 2.57.7 dev. Unverified until the probe: facilitator acceptance of
`extra.quote_id`. Handoff `docs/review/t3-p2/00-builder-handoff.md`.

- **R14 (P4) — keyless quote abuse:** an unpaid 402 on `/v1/transcribe` runs a real quote including
  YouTube channel expansion for any caller the x402 route admits; today only the per-IP limit guards
  the Data API quota (the plan's risk list names this). P4 adds, for `authMode === 'x402'` only:
  `max_videos_per_channel` capped at 3 and at most one `channel_url` per request (reject above with
  400), and the quote cached by sha256 of the normalised request body for the quote TTL so a repeated
  402 does not re-expand. Keyed callers are unchanged. Planner folds this into the staged P4 packet.

### 17a. Ruling R15 — split the x402 route (P4)

Accepted the planner's proposal: `v1-x402.json` becomes two routes — a **pay** route (`POST /v1/transcribe`,
`POST /v1/collections/*/query`, 10/min per client address) and a **read** route (the six `ct_` token
GETs, 60/min). Both real-ip, no forward-auth, same header hygiene. R14's caps and quote cache still
apply on the pay route.

### 17b. Facilitator probe run by the lead (2026-10-17 20:06Z)

`scripts/x402/facilitator-probe.ts` at `909b51a`, Base Sepolia, `https://x402.org/facilitator`, no key,
pay-to from §14: USDC domain "USDC" v2 matches the on-chain `DOMAIN_SEPARATOR`; `exact` on
`eip155:84532` listed for x402 v2; unpaid verify answered HTTP 200 with an explicit invalid
(reason kind: signature), so the facilitator accepts requirements carrying `extra.quote_id` /
`quote_expires_at`. **PASS, exit 0.** P3's "quote_id as a resource.url parameter" fallback is not
needed. CDP (mainnet) probe waits on the owner's `x402-cdp` secret.

P2 review found two MUST-FIX defects at `909b51a` (reviewer): the SDK's `initialize()` prints a raw
facilitator body via `console.warn` before our sanitiser; and `TX_HASH` accepted 1–128 hex digits so a
malformed hash classified as `settled`. Rulings: sanitise at the client boundary; exactly 64 hex or
the outcome is `unknown` with the hash withheld. Rework packet to the builder.

### 17c. P2 rework round 1 at `7016825`; round 2 requested (20:10Z)

`7016825`: `/supported` errors sanitised before the SDK logs them; tx hash exactly `0x`+64 hex else
`unknown`; jest 1581 / 0. Reviewer then reproduced a residual leak: an unsolicited facilitator
extension-response header on verify/settle is printed verbatim by the SDK's `console.log`. Ruling:
MUST-FIX under the same no-raw-diagnostics invariant — filter/sanitise response headers inside our
client transport wrapper, no global console or fetch patch. Rework addendum to the builder.

### 17d. P2 rework round 2 at `d277689`; round 3 requested (20:15Z)

Header-blind transport closes the redaction gates (8/8), but the error our transport throws is the
`@x402/core/types` `SettleError`, not the server's bundled internal class, so the SDK's `instanceof`
check skips its one `settlement_pending` retry (R8). Reviewer reproduced pending→success and
pending-twice issuing one settle instead of two. Ruling: MUST-FIX, exactly one retry layer, transport
stays header-blind.

## 18. P2 closed (2026-10-17 20:20Z)

Reviewer cleared `feat/t3-x402-402-path` @ `5d2d67a` after three rework rounds (console.warn leak +
tx-hash strictness; extension-header leak; settlement_pending retry preserved by returning pending as a
result). All 11 reviewer gates pass; independent 1612 / 0, lint 0 / 1168, build green. Recorded
limitation: the HTTP status of a pending settle is not kept in the classification line (outcome stays
`unknown`, tx hash kept). Lead's independent run in a throwaway worktree at `5d2d67a`: 1612 passed /
0 failed, lint 0 / 1168, `tsc --noEmit` clean. P3 in progress on top.

## 19. P3 handed to review; rulings R16/R17 (2026-10-17 20:36Z)

Builder: `feat/t3-x402-settle-path` @ `008da00` on P2 `5d2d67a` (+ docs `7d47dda`), unpushed. jest
1689 / 0, lint 0 / 1168, build clean, mutation checks 26/26, 18 real-Postgres checks. Not verified:
real facilitator/chain, real Qdrant delete by the sweep (mocked). Handoff
`docs/review/t3-p3/00-builder-handoff.md`.

- **R16 accepted + extended:** the nonce is claimed as a `verified` ledger row before settle, so
  concurrent copies cannot double-settle. The reconcile script must handle **both** `unknown` rows and
  `verified` rows older than `maxTimeoutSeconds` + skew (a crash mid-settle): look up the nonce's
  `AuthorizationUsed` on chain; used → `creditUsd` and mark `settled`/`credited`; unused and the
  authorization window has passed → mark `failed` (nothing moved). Dry-run by default.
- **R17 accepted:** a post-settle ledger/credit failure answers 500 "do not pay again", row
  `unknown`, reconcile item.

### 19a. Clarifications for the P3 review (20:37Z)

- Transaction boundary: §10 is authoritative — ledger `settled` + `creditUsd` in one transaction;
  `accept()` / query in their own, failure there = R17. The lead's "one transaction" wording in the
  reviewer brief was loose; not a blocker.
- **R10 condition 4, MUST-FIX:** `consumeQuote` moves into the same atomic pre-settle step that claims
  the nonce (`verified` row) and its result is honoured: already consumed → 409 before any settle,
  nothing created. The handed-off code consumed after `accept()` and ignored a false result, so two
  nonces could settle one quote.
- R16 reconcile extension: a P3 rework item (same packet).

### 19b. R10 consequence (20:49Z)

Spend-before-settle (19a) stands. Addition: a definitive facilitator refusal (402, nothing moved)
restores the quote so the buyer can retry the same price with a new nonce; `unknown` keeps it spent
for reconcile. The nonce row stays claimed/failed, so the restore cannot reopen a double-settle window.

### 19c. R16 proof requirement (20:57Z)

Reviewer finding: the reconcile receipt reader matched only `AuthorizationUsed(payer, nonce)`; a payer
can spend that nonce on an authorization to another recipient. Ruling (MUST-FIX): reconcile credits only
when the same receipt carries a USDC `Transfer(from=payer, to=payTo, value=amount)` emitted by the
network's USDC contract; otherwise the row stays `unknown` with reason "nonce used elsewhere". The
`--tx` receipt check follows the same rule.

## 20. P3 closed (2026-10-17 21:01Z)

Reviewer cleared `feat/t3-x402-settle-path` @ `9320fd5` after three rework rounds (quote spent
atomically before settle + R16 stale-verified reconcile; refusal restores the quote; reconcile credits
only a receipt with the exact USDC Transfer). 1737 / 0, lint 0 / 1168, build 0; exact-transfer controls
and recovery repros 4/4; real Redis 20-way claim with one winner; sweep SQL verified against a real
Postgres. Lead's independent runs in a throwaway worktree at `9320fd5`: first full run 1735 passed / **2 failed**
(names not captured; the run happened while another full suite was executing on the same machine),
second full run 1737 passed / 0 failed; lint 0 / 1168, `tsc --noEmit` clean. Recorded as the known
load-sensitive timeouts (T2 §1, T3 §16), not a P3 failure; the reviewer's independent run was 1737 / 0.
P4 in progress on top.

## 21. P4 handed to review (2026-10-17 21:17Z)

Builder: `feat/t3-edge-discovery` @ `4d5e3e9` on P3 `9320fd5` (+ docs `e52c84d`), unpushed, nothing
applied. jest 1788 / 0, lint 0 / 1168, build clean, kustomize k3s render asserted, mutation checks
14/14; both §12 stop triggers cleared against a local `apache/apisix:3.13.0-debian` (real-ip bundled,
the no-`X-API-Key` vars rule works, 22/22 route checks). Placeholder for the lead at deploy:
`APISIX_TRUSTED_INGRESS_CIDR` = `10.42.0.0/24` (§13). Findings: APISIX 3.13 answers a limit-count
rejection as `{error_msg}` text/plain without `Retry-After` (same as the keyed route today; not
changed — recorded as an open item); `fast-uri` bumped within range to 3.1.8 (prod audit unchanged at 27).
Handoff `docs/review/t3-p4/00-builder-handoff.md` (kubectl sequence, OpenAPI list). Last T3 phase.

## 22. OpenAPI mirrored for T3 (lead, 2026-10-17 21:25Z, commit `13fef86` on `docs/t3-in-progress`)

From the P4 code at `4d5e3e9` (shapes read from `x402Protocol.ts`, `x402PaidRequest.ts`,
`x402Payment.ts`, `x402WellKnownController.ts`, `v1CollectionController.ts`, `problemDetails.ts`):
security schemes `X402Payment` (apiKey-in-header `PAYMENT-SIGNATURE`, documented 402 flow) and
`CollectionToken` (http bearer `ct_…`); `POST /transcribe` and `POST /collections/{id}/query` accept
`X402Payment`, document `PAYMENT-RESPONSE` + a `payment` block on 202/200, and the 402
(`PaymentRequiredKeyedOrX402`: problem+json for keyed callers, `X402PaymentRequired` + `PAYMENT-REQUIRED`
header for x402), 409 (`X402Replayed`), 502 (`X402SettlementUnknown`), 503 (`X402Unavailable`);
`collection_token` on the transcribe 202 and createCollection 201; `CollectionToken` on the six reads
(getChannel, listSources, getSource, getCollection, getJob, getVideoTranscript; transcript
`collection_id` optional with a token); `GET /.well-known/x402` with its own server; schemas
`X402PaymentRequired`, `X402PaymentRequirements`, `X402PaymentReceipt`, `WellKnownX402`; the T3 problem
slugs listed on `Problem`. Not mirrored: `IngestJob.x402_payment_id` (not emitted by `mapJob`). Parses;
16 paths, 45 schemas, no dangling refs; token/x402 placements verified programmatically.

## 23. P4 closed; T3 code complete (2026-10-17 21:25Z)

Reviewer cleared `feat/t3-edge-discovery` @ `b230b21` after one rework (unified-source R14 caps; buyer
token printed once). 1807 / 0, lint 0 / 1168, build 0; alias repros 2/2; reviewer's own local APISIX
3.13 run 22/22. Final head **`1236748`** = `b230b21` + review docs (verified docs-only). Lead's
independent run in a throwaway worktree at `b230b21`: 1807 passed / 0 failed, lint 0 / 1168,
`tsc --noEmit` clean; fast-forward from `main` `2496ba8` (15 commits: P1 `9bf9daf`, P2 `5d2d67a`,
P3 `9320fd5`, P4 `b230b21` + the interleaved review-doc commits). Five APISIX route files on the branch
(`v1-api`, `mcp-shim`, `v1-x402-pay`, `v1-x402-read`, `well-known`). `release/t3` = a branch at
`1236748`. Deploy checklist next (`T3_DEPLOY_CHECKLIST.md`), blocked on the owner's `x402-cdp` secret
only for the mainnet step; Sepolia can go first.

## 24. `release/t3` cut; T3 awaiting deploy (2026-10-17 21:27Z)

Builder created rag-widget `release/t3` at `1236748` (fast-forward of `main` `2496ba8`; the builder
counts 16 commits including the branch's own docs commit), clean, unpushed. Builder's run: 115 suites
/ 1 skipped, 1807 / 13 skipped / 0 failed; lint 0 / 1168; build exit 0 (3 webpack warnings, pre-existing).
Matches the lead's run at `b230b21`. Checklist `T3_DEPLOY_CHECKLIST.md`: Sepolia first (no secret
needed), mainnet last. Rig idle.

## 25. T3 deploy (Sepolia stage) by intake-lead on the owner's instruction — in progress (2026-10-17)

- `x402-cdp` Secret created by the owner (§14). Owner approved the transcriptor captions hotfix in chat;
  it ran through the full flow in minutes and is cleared at `fade929` (final `79143f9`, 128 pytest; lead's
  independent run 128 / 0) — deploy pending the owner's word.
- release/t3: lead committed the one placeholder (`APISIX_TRUSTED_INGRESS_CIDR 10.42.0.0/24`, commit
  `4a41e13` on `release/t3`); rollback tag `api-service:pre-t3`; image built and pushed 22:2xZ; migration
  **018 applied** by the init container; `kubectl diff -k` showed exactly five resources (api-service env,
  apisix-config, gcp-config, ingress, the configure Job) and the overlay was applied; the configure Job
  applied **five routes**; `/.well-known/x402` → 200 with both resources on `eip155:84532`; facilitator
  probe PASS against the deployed config.
- **Live finding → rework 1 (MUST-FIX):** unpaid `POST /v1/transcribe` through the gateway answers
  **502**: APISIX logs "upstream sent too big header" — the `PAYMENT-REQUIRED` header (base64 of the
  PaymentRequired with the Bazaar extension examples) exceeds nginx's 4 KiB default proxy buffer;
  ingress-nginx has the same default. Keyed route unaffected. Packet to the builder: decide (with a
  source) whether the header may omit `extensions`, and raise the buffers on both layers with tests.
  The builder's local APISIX used an echo upstream, so the real header size was never exercised.

### 25a. Ruling R18 — 402 header size (22:36Z)

Planner's research: v2 marks `extensions` optional, but the reference client reads only the header and
Bazaar cataloguing needs it there, so body-only Bazaar means no discovery. Ruling: shrink the Bazaar
payload in the header (no output example, minimal input schema, one `accepts` entry) with a unit
size-assert under 3 KiB — if it cannot fit, drop Bazaar for this release (well-known stays) — **and**
raise the response-header buffers on both layers: APISIX `nginx_config.http_server_configuration_snippet`
(`proxy_buffer_size 16k; proxy_buffers 4 16k; proxy_busy_buffers_size 32k`) and ingress-nginx
`proxy-buffer-size: 16k` on both ingress files, asserted by the edge test and proven on the local APISIX.

### 25b. Header fix deployed (22:46Z)

Rework 1 cleared at `c93a4bb` (release/t3 head `3385433` with review docs). Lead: rebuilt + pushed the
image, re-applied the overlay (diff: Job, ingress, apisix-config only), configure Job applied 5 routes,
gateway pod restarted for the static config, api-service rolled. **Unpaid `POST /v1/transcribe` → 402**
through the full path: `PAYMENT-REQUIRED` 1668 bytes, `x402Version 2`, `exact` on `eip155:84532`,
`amount 100000` (= the $0.10 quote), pay-to correct, `extra` with USDC domain + `quote_id` +
`quote_expires_at`, Bazaar present. Keyed route unaffected (401 without key).

### 25c. Sepolia live checks complete (2026-10-18 16:22–16:30Z)

Owner funded the throwaway buyer `0xeDba…8fcC` with 20 test USDC (Circle faucet). Buyer key in the
lead's scratchpad only (never in the repo, never printed). Results against `release/t3` @ `3385433`:

| # | check | result |
|---|---|---|
| 1 | unpaid 402 shape | pass (§25b) |
| 2 | paid transcribe (`buyer.ts --poll`, `dQw4w9WgXcQ`, 4 billed min) | **pass**: 402 → signed 0.40 USDC → 202 + `PAYMENT-RESPONSE success:true`, tx `0x42898e81…`; job `f6b7d100` completed in ~60 s; `ingest_jobs.api_key_id` NULL; shadow user `x402+84532.0xedba…@x402.invalid` (`user_kind x402_payer`); ledger `x402_credit` then `ingest` debit |
| 3 | token reads | **pass**: bearer `ct_` → `GET /jobs/{id}` polled to `completed`, `/channels/{id}/sources` 200, `/videos/{yt}/transcript?format=text` 200 with text |
| 4 | paid query | **pass**: 402 (50000, no quote) → 200 with answer **and citations** (chat-copilot returned them on this path), tx `0xa22649b4…`; `x402_credit` then `consumption` row |
| 5 | wrong owner | **pass**: buyer paid for a query on the keyed user's collection `b9d2edf4` → 403 "not owned by the paying address"; no `x402_payments` row, no USDC moved |
| 6 | replay | **pass**: same `PAYMENT-SIGNATURE` re-sent → 409 `x402-replay` with `payment_id`, `payment_status settled`, `tx_hash`, nonce, `pay_to`, `amount_atomic`. Same `quote_id` with a fresh nonce after settle → 409 `x402-quote-replay` "already paid for" |
| 7 | wrong amount | **pass**: signed `amount-1` → 402 "amount does not match the price", no `PAYMENT-RESPONSE`, nothing settled, no ledger row; the 402 carries the same `quote_id` |
| 8 | refusal restores the quote | **pass**: unfunded random key on quote `qt_OkkZ…` → 402 `invalid_exact_evm_insufficient_balance`, nothing moved, 402 carries the same quote; funded key on the same quote → 202 (tx `0xcd3a84df…`, job `92b62da9` completed) |
| 9 | rate limit (clean minute) | **pass**: 12 unpaid `POST /v1/transcribe` → ten 402 then 429 from the 11th; no `Retry-After` (known). Keyed calls unaffected. The earlier "429 from the 6th" was window carry-over |
| 10 | reconcile dry-run | **verified 2026-10-18 after the T4 deploy** (`T4_BASELINE.md` §15.2 #9: compiled CLI in the image resolves a live settled row and refuses it correctly; the unknown/stale branch still has no row to exercise). Original: **not verified**: no `unknown`/stale `verified` row exists to reconcile, and the script needs `ts-node` + the app's DB settings, which the production image does not ship (`dist/scripts` absent). Follow-up: compile it into the image or run it as a one-off Job. Not a blocker for Sepolia |
| 11 | keyed surface | **pass**: fresh key `t3-keyed` → `/channels` 200 (channel rows only, the payer's collections absent and 404 by key), `/usage` 200, `/quote` 200, keyed `/transcribe` 202 without any `PAYMENT-REQUIRED` header (job `b1c6a05e`, 1.10 USD, completed, debited the fixture user's wallet: lead's probe side effect). Key deactivated, plaintext deleted |
| 12 | logs | **pass**: 754 api-service lines over the window, 0 stack traces, 0 payload/signature/JWT/`ct_` strings; failures logged as one-line `x402-verify-failed` events with nonce/payer only |

Ledger after the run: 4 `x402_payments` rows, all `settled` with `tx_hash` (0.40 + 0.05 + 0.05 + 0.10);
refused and replayed attempts left no row. Buyer balance 20 → 19.40 USDC, exactly the settled sum.

Findings: (a) `buyer.ts` inherits the SDK's default `spendControls.maxAmountPerPayment` ($1), so any
quote over $1.00 (e.g. the 10-minute `aqz-KE-bpKQ` at $1.10) fails client-side before signing. Not a
server defect; the mainnet $1 proof is unaffected. Builder follow-up: pass `spendControls` or document
it. (b) `/v1` x402 query returned citations, so the "chat-copilot persists none" T2 note is path- or
collection-dependent, not universal; re-check the keyed path before closing that item.

Test artifacts left: payer collections `8535f901`, `678a3ee5` (retention sweep removes after 30 days),
keyed collection `b9d2edf4` plus job `b1c6a05e` under the fixture user.

**T3 Sepolia stage: DEPLOYED and verified.** Remaining for T3 close: mainnet $1 proof (`X402_NETWORK`
→ `eip155:8453`, CDP probe, owner's mainnet wallet), then merge/push on the owner's word.

## 27. T3 follow-up plan: buyer spend cap + reconcile script in the image (planner, 2026-10-18 16:45Z)

Packet `qitem-20261018163025-e4802346c9e4f738` (lead, §25c findings (a) and check 10). One branch
`fix/t3-followup-buyer-reconcile` off `release/t3` @ `3385433`. No migration, no edge change, no new
dependency install. Not a deploy trigger by itself: it rides the next api-service image (mainnet
stage or later, lead decides). Hard stops unchanged.

### 27.1 Baseline facts (read on `release/t3` @ `3385433`)

| fact | where | consequence |
|---|---|---|
| `@x402/core` 2.28.0 `SpendControls.maxAmountPerPayment` defaults to `"$1"` on default assets (USDC is one); `Money = string \| number`; `spendControls: false` also drops the asset allow-list | `node_modules/@x402/core/dist/cjs/x402Client-C7_OogbK.d.ts` ~L1359, L1896-1917; README "Spend controls" | raise the USD cap, never pass `false` |
| `buyer.ts:117` is `new x402Client()` with no options; `parseArgs(argv, env)` already takes `env` and `BuyerArgs` is the one place options live | `scripts/x402/buyer.ts:32-48, 117` | the cap is a fourth parsed option, testable offline |
| the buyer `main` test mocks `@x402/fetch` with a bare class `x402Client` and asserts on `console.log` lines | `tests/unit/scripts/x402Buyer.test.ts:51-90` | the cap line test extends that mock to capture the constructor options |
| main `tsconfig.json` has `rootDir: "src"`, `include: ["src/**/*", "tests"]`; `scripts/` is never emitted. `tsconfig.migrate.json` (`rootDir: database`) is the only second emit | `tsconfig.json`, `tsconfig.migrate.json`, `package.json` `build` | a second tsconfig with `rootDir: "."` would emit a duplicate `dist/src/**` tree for the whole import graph of the reconcile service; a `src/scripts/` entry emits to `dist/scripts/` with no new tsconfig |
| the image runs `npm ci --omit=dev`, copies `dist/` whole, and has no `ts-node` | `Dockerfile:46-52` | anything under `dist/` ships already; nothing else to copy |
| `scripts/x402-reconcile-credit.ts` imports `../src/services/x402/x402Reconcile` and `../src/config/db`, prints usage and `process.exit(2)` synchronously when `--payment` is missing; `config/db` builds a `Sequelize` but connects only on `authenticate`/query; `environment.ts` loads `.env` from `path.resolve(__dirname, '../../.env')` (absent in the image; dotenv ignores a missing file) | `scripts/x402-reconcile-credit.ts:16-28`, `src/config/db.ts:8-30`, `src/config/environment.ts:5` | the usage path makes no DB call today and must keep that property as `main()` |
| `x402Reconcile.ts` does `await import('viem')` at runtime (`viemChainReader`); `viem` is in `devDependencies`, but the lock resolves it as a production transitive of `@x402/evm` (`dependencies.viem ^2.48.11`, lock entry not `dev`), so it is present in the image today | `src/services/x402/x402Reconcile.ts:77-93`, `package.json`, `package-lock.json` | the script works in the image only by hoisting; move `viem` to `dependencies` (the `migrate.ts` rule: runtime imports come from `dependencies`). Same resolved version, no size change |
| `jest.config` roots are `src/` and `tests/`; eslint runs on `.` with `*.js` ignored | `jest.config.js:4`, `.eslintrc.js` | a `src/scripts/*.ts` file is linted and may be imported by a unit test |

### 27.2 Plan items

1. **Buyer spend cap** (`scripts/x402/buyer.ts`). Add `maxUsd: string` to `BuyerArgs`, parsed as
   `value('--max-usd') ?? env.X402_BUYER_MAX_USD ?? '$1'`; accept `$N`, `$N.NN`, `N`, `N.NN` (normalise to
   a leading `$`; reject anything else with `a buyer cap must be a USD amount like $1.10`). Construct
   `new x402Client({ spendControls: { maxAmountPerPayment: args.maxUsd } })`. Print once, right after
   the `buyer` address line: `print('spend cap per payment', args.maxUsd)`. Never `spendControls: false`
   and never `allowedAssets: true`. Header comment and CLAUDE.md "Buyer (live check)" bullet: name
   `X402_BUYER_MAX_USD` (default `$1`, raise it for quotes above a dollar, e.g. a 10-minute video at
   `$1.10`), and say that above the cap the SDK refuses client-side before signing (the §25c symptom).
2. **Buyer tests** (`tests/unit/scripts/x402Buyer.test.ts`). (i) `parseArgs`: default `$1`, env override
   `X402_BUYER_MAX_USD=2.50` → `$2.50`, `--max-usd` wins over env, a non-amount throws. (ii) in the
   existing `main` test, make the mocked `x402Client` record its constructor options and assert
   `spendControls.maxAmountPerPayment === '$1'` and that the line `spend cap per payment: $1` is printed
   exactly once, before `1. unpaid`. No network, no signing (as today).
3. **Reconcile entry in `src/`**. Move the CLI into `src/scripts/x402-reconcile-credit.ts` (same file
   name, so the compiled path is `dist/scripts/x402-reconcile-credit.js` and the documented name holds).
   Shape: `export async function main(argv: string[] = process.argv): Promise<number>`; with no
   `--payment` it prints the usage line and returns 2 **before** touching `reconcileCredit` or
   `sequelize` (import `sequelize` lazily inside the paid path, or keep the static import: `config/db`
   does not connect at import either way, but the usage path must not `await` anything). Bottom:
   `if (require.main === module) main().then((code) => process.exit(code))` with the existing
   `sequelize.close()` in both outcomes. Keep `scripts/x402-reconcile-credit.ts` as a two-line shim
   (`import { main } from '../src/scripts/x402-reconcile-credit'; main().then(process.exit)`) so the
   documented `npx ts-node scripts/x402-reconcile-credit.ts …` still works locally. Usage text names both
   forms. Relative imports, `logger` only where the service already logs (the CLI's own output stays
   `console.log` as today: it is an operator tool's stdout, same as `buyer.ts`).
4. **`viem` → `dependencies`** in `package.json` (and the lock's root `devDependencies`/`dependencies`
   listing; the resolved version and the installed tree are unchanged). Note in the commit message why:
   `x402Reconcile.ts` imports it at runtime and the image installs with `--omit=dev`.
5. **Reconcile usage test** (`tests/unit/scripts/x402ReconcileCli.test.ts`, new). Mock
   `../../../src/config/db` (an object with `close: jest.fn()`) and `x402Reconcile` (`reconcileCredit:
   jest.fn()`); `main(['node', 'x'])` returns 2, prints the usage line, and neither mock was called.
   One more case: `main(['node','x','--payment','p1','--tx','0xab','--apply'])` calls `reconcileCredit`
   with `{ paymentId: 'p1', txHash: '0xab', apply: true }`, prints each `lines` entry, closes
   `sequelize`, returns 0 when `ok`. No DB, no RPC.
6. **Docs** (`CLAUDE.md`, x402 section): replace the reconcile sentence with the production form:
   `kubectl -n rag-widget exec deploy/api-service -- node dist/scripts/x402-reconcile-credit.js
   --payment <id> [--tx <hash>] [--apply]` (dry-run by default; the pod already carries the app's
   `DB_*` and `X402_*` env; `X402_RPC_URL` optional), plus the local ts-node form. No Job manifest in
   this packet (optional per the lead; if the builder adds one it goes under `kubernetes/base/` and is
   NOT listed in `kustomization.yaml`).
7. **Done** = `npm run build` emits `dist/scripts/x402-reconcile-credit.js`; `node
   dist/scripts/x402-reconcile-credit.js` (no args) prints the usage line and exits 2 with no DB
   connection attempt (run it with `DB_HOST=127.0.0.1 DB_PORT=1` to prove it: a connect attempt would
   fail loudly); jest `--ci` at the T1 bar (0 failing, no new skips) and lint 0 errors / no new warnings;
   buyer tests cover the cap line; committed on the branch; handed to review.

### 27.3 Out of scope / not verified

- Not a server change: no middleware, ledger, route or migration edits. `facilitatorProbe.ts` also
  imports `viem` but is owner-run locally and is not touched.
- The `kubectl exec` command is documented, not run (hard stop); the lead exercises it on the next
  image (§25c check 10 stays "not verified" until then, and only if an `unknown`/stale `verified` row
  exists).
- The mainnet proof and `X402_NETWORK` flip are the lead's, independent of this packet.

### 25d. Mainnet config live; branches merged and pushed (2026-10-18 16:32–16:41Z)

Owner: "lets do both 1 and 2". Lead flipped `X402_NETWORK` to `eip155:8453` in the k3s overlay
(rag-widget `1f6bf39`), applied, api-service restarted. Live: `/.well-known/x402` and the unpaid 402 now
advertise Base mainnet, USDC `0x8335…2913` ("USD Coin"), pay-to `0xE833…6B30`, $0.10 quote; CDP secret
wired into the pod (names/lengths only checked). **Mainnet paid proof pending** the owner funding the
buyer address with real USDC.

Pushed on the owner's instruction: rag-widget `main` = `release/t3` = `1f6bf39`; transcriptor `main` =
`fix/captions-fail-fast` = `79143f9`; platform `main` = `docs/t3-in-progress` (through `c173588`, §27).

**Lead-owned breakage:** `1f6bf39` fails `tests/unit/kubernetes/x402Edge.test.ts:208`, which pinned the
overlay to Sepolia (lead reproduced: 1 failed / 25 passed). `main` is red on that one assertion until
the §27 follow-up lands. Rework queued to the builder (`qitem-20261018164120-1b57048b6af2e090`): rebase
the follow-up onto `1f6bf39`, pin `eip155:8453`, full suite. The lead also switched the shared
rag-widget tree off the builder's branch during a failed `checkout main` for the push; nothing lost;
lead pushes by refspec only from now on.

### 27.4 Follow-up closed (2026-10-18 16:46Z)

`fix/t3-followup-buyer-reconcile` @ `f46bc5c` (code `a201fb6` on `release/t3` @ `1f6bf39`): buyer spend cap
via `setSpendControls` (`X402_BUYER_MAX_USD` / `--max-usd`, default $1, printed once, asset allow-list
kept), reconcile CLI at `src/scripts/x402-reconcile-credit.ts` compiled to `dist/scripts/` (viem promoted
to `dependencies`, no version change), `x402Edge.test.ts:208` pinned to `eip155:8453`. Reviewer cleared
(1820/13/0, lint 0/1168, build 0, SDK cap boundaries proven offline, prod-only `npm ci` closure). Lead's
independent run in a throwaway worktree at `a201fb6`: jest 1820 passed / 13 skipped / 0 failed, lint 0
errors / 1168 warnings, build exit 0, compiled CLI prints usage and exits 2. Closed. Merging it to `main`
restores the suite to green there. Unmerged/unpushed pending the owner. Ships with the next api-service
image.

### 25e. Mainnet proof PASSED (2026-10-18 17:00Z)

Owner sent 1.00 USDC on Base to the throwaway buyer (Coinbase app). `buyer.ts --poll` on `jNQXAC9IVRw`
(standard, 1 billed minute): 402 on `eip155:8453`, USDC `0x8335…2913`, amount 100000, quote
`qt_1N6BEf5ZKIBYgDiCM4lzmSBn` → signed → **202** with `PAYMENT-RESPONSE success:true`, tx
**`0x02f162f67b0df3b4e18b374dbb8d9a53745bc60e0d8add68e169216ef650fca2`** (block 52776730, status
success). Receipt carries USDC `AuthorizationUsed(buyer, 0x18c3e4c6…)` and `Transfer(buyer → pay_to,
0.10 USDC)`; buyer 1.00 → 0.90, pay-to `0xE833…6B30` +0.10. Job `a7d13128` completed (cache hit from the
hotfix run; `transcript_cache` stamp path), transcript read back by collection token. Ledger: one
`x402_payments` row on `eip155:8453`, `settled`, tx recorded; separate mainnet shadow user
`x402+8453.0xedba…@x402.invalid` (per-network identity as designed). CDP facilitator used (first live
call with the `x402-cdp` key). api-service image `sha256:8c48cfb278501fe11de3acdd569d4a0c35a4da8c1ffebd6a003dcd14df994844`;
0 stack traces, 0 payload/signature/token strings in the log window.

Decision: **mainnet stays on** (config `1f6bf39`, on `main`). Residual 0.90 USDC remains in the throwaway
buyer for future proofs (the rig never moves funds; the key stays in the lead's scratchpad only).

**T3 complete.** Not yet in the running image: the §27 follow-up (`main` @ `f46bc5c`: buyer cap,
reconcile CLI); it ships with the next api-service build.
