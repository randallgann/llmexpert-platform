# Issue #24 — MCP auth failures use REST wording

GitHub: randallgann/llmexpert-platform#24. Source: pineywoodsweb agent friction log, confirmed live by the lead 2026-10-20.

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget`. **Branch:** `feat/issue24-mcp-auth-wording` off the tip of
`feat/issue28-citation-filter` once #28 is closed (stack: #6 → #8 → #28 → #24 → #26 → #25 → #27, one deploy; owner 2026-10-20).

**Problem.** `tools/call get_usage` with `Authorization: Bearer ` (empty) returns HTTP 200 with result text
"/v1 request failed — HTTP 401 Unauthorized. Missing X-API-Key header." An MCP caller never sends X-API-Key (the shim
translates the Bearer into it, `mcp-shim/src/v1Client.ts:106`), so the message points at the wrong fix.

**Intent.** An MCP caller who gets auth wrong reads, in MCP terms, what to send: `Authorization: Bearer <LLMExpert API key>`
(or a `ct_` collection token). Missing, empty and wrong/revoked Bearer each give a clear `isError: true` tool result.

**Watch out — x402.** The paid MCP path lets a caller with no key pay per call (x402, live on Base mainnet). A missing
Bearer is NOT always an error: the planner must confirm which tools/requests are legitimately keyless and keep that path
byte-for-byte unchanged (402 payment-required flow included). Only reword where the request is unauthenticated and no
payment path applies, and rewrite upstream 401/403 details into Bearer terms.

**Scope:** `rag-widget/mcp-shim/src/` (likely `result.ts`, `mcpServer.ts`/`httpServer.ts` for the header check,
`v1Client.ts`) + mcp-shim tests. Not the /v1 API's own REST wording, not chat-copilot, not the transcriptor.

**Done when:** tests for empty, missing (non-x402) and wrong Bearer, an upstream 403 scope error, and an unchanged x402
402 flow; mcp-shim build/lint/tests green with no new warnings; live after deploy: the friction-log repro returns
MCP-worded guidance.

**Verify slot:** one heavy verify at a time across the rig; ask the lead for the slot.

## 1. Baseline (planner, 2026-10-20 17:55Z; no run from this seat)

Base: the #28 tip once #28 closes (stack). `mcp-shim/` is its own package (`npm run build` = tsc, `lint` = eslint, `test` = jest) and is
untouched by #6, #8 and #28. Its recorded bar (T4_BASELINE §16, 2026-10-18): lint 0 errors / 0 warnings, build 0, jest 0 failed; the
recorded runs give no test count, so the builder records the pre-change count from the base in the same slot as the handoff run
(the suite is small: 36 cases across six files by `it(` count). Bar: lint 0/0, build 0, jest 0 failed, no fewer passing than the base.

## 2. Investigation (planner, read-only)

- **Where the credential comes from.** `httpServer.ts:28-34` `extractCredential`: `Authorization: Bearer <v>` (scheme any case) →
  `{ kind: 'collection_token' }` for `ct_…`, else `{ kind: 'api_key' }`. A missing header **and** an empty `Bearer ` (the regex needs at
  least one character) **and** a non-Bearer scheme all yield `undefined`. `v1Client.ts:106-107` then sends `X-API-Key` for an API key,
  `Authorization: Bearer` for a `ct_` token, nothing otherwise. The shim never validates (by design).
- **Where the wording comes from.** `result.ts:97-119` `fail()` renders every non-2xx as `/v1 request failed — HTTP <status> <title>.
  <detail>` plus the problem JSON, with the problem body as `structuredContent` (minus `accepts`). So the friction-log text is /v1's own
  `Missing X-API-Key header.` passed through.
- **The /v1 texts the shim can relay** (`src/api/...` problems): 401 `Missing X-API-Key header.`, `Invalid API key.`,
  `API key has been revoked.`, `API key has expired.`, `Invalid or revoked collection token.`, and the gateway-internal
  `Missing or invalid gateway credentials.` / `Missing or malformed gateway principal headers.`; 403 `This key does not have the
  '<action>' scope.`, `This key is not scoped to channel '<id>'.`, and on the x402 path `This collection is not owned by the paying
  address.` (`x402PaidRequest.ts:280`).
- **x402 keyless (the packet's risk).** Without a Bearer, `transcribe` and `query_collection` reach /v1's x402 routes and get a **402**
  whose body is a v2 `PaymentRequired`; `toToolResult` sends that to `paymentRequired()` (`result.ts:62-85`) **before** `fail()`, so a
  402 never reaches the code this issue changes. The paid retry carries `PAYMENT-SIGNATURE` and answers 200/202/409/502/503; its only 403 is
  the ownership text above. `tools/list` and `initialize` need no credential and make no /v1 call. A payment on a non-payable tool is
  refused in `mcpServer.ts:78` before any call. **Conclusion:** no keyless request that x402 serves ever produces a 401, so rewording 401s
  plus the two `This key …` 403s cannot touch the paid flow.

## 3. Decisions (planner)

- **D1 No pre-validation.** The shim keeps forwarding and never rejects a missing or empty Bearer itself: rejecting would break
  keyless x402 calls and discovery. All rewording happens in rendering, on statuses x402 never returns as payment answers.
- **D2 Credential state.** `httpServer.ts` derives `authState: 'none' | 'malformed' | 'api_key' | 'collection_token'` beside the
  credential: header absent → `none`; header present but not a non-empty Bearer (empty `Bearer `, another scheme) → `malformed`;
  otherwise the credential's kind. Passed through `buildMcpServer` into `toToolResult(res, { authState })` (an optional second
  argument; absent → today's behaviour, so other callers and tests stay valid).
- **D3 Rewording, 401 only plus key-scope 403s.** In `fail()`, when `status === 401`, or `status === 403` and `detail` starts with
  `This key `, the text becomes MCP guidance; every other status and the ownership 403 are untouched:
  - 401, `none`: `Authentication required: send the header "Authorization: Bearer <your LLMExpert API key>" with the MCP request
    (a ct_ collection token works for that collection's reads). Without a key, only transcribe and query_collection can be paid per
    call with x402.`
  - 401, `malformed`: `The Authorization header was empty or not a Bearer token. Send "Authorization: Bearer <your LLMExpert API key>".`
  - 401, `api_key`: `The Bearer API key was not accepted: <reason>. Check the key or create a new one in the dashboard.` with
    reason from the upstream detail: `Invalid API key.` → `unknown key`; `…revoked.` → `revoked`; `…expired.` → `expired`; anything
    else → the upstream detail verbatim.
  - 401, `collection_token`: `The ct_ collection token was not accepted (invalid or revoked).`
  - 403 `This key …`: `Your Bearer API key is valid but not allowed here: <upstream detail>`.
  - Each reworded text ends `(upstream HTTP <status>; request id <instance>)` when an instance exists, and the problem JSON block is
    kept below it as today.
- **D4 structuredContent.** For the reworded cases only: `detail` becomes the MCP text and the original moves to `upstream_detail`
  (additive); every other member, and every non-reworded case, unchanged. `accepts` stripping unchanged.
- **D5 Gateway-internal 401s** (`…gateway credentials/principal headers`) are a server misconfiguration, not the caller's: keep the
  upstream text, add `This is a server-side error, not your credential.` No status mapping changes (still `isError: true`).
- No ruling needed. Single phase, `mcp-shim/` only.

## 4. Phase P1 — builder

Branch `feat/issue24-mcp-auth-wording` off the #28 tip after #28 closes. Files: `mcp-shim/src/httpServer.ts`, `mcpServer.ts`,
`result.ts`, and `mcp-shim/tests/` (`toolCalls.test.ts`, `t4Paid.test.ts`; a new `authWording.test.ts` if clearer). Not `v1Client.ts`
(forwarding is correct), not /v1, not the root package.
1. D2 `authState`, threaded to `toToolResult`. D3/D4/D5 in `result.ts`.
2. Tests (through the HTTP server with a fake /v1, as the existing suites do):
   - `get_usage` with no Authorization header, /v1 401 `Missing X-API-Key header.` → `isError`, text names `Authorization: Bearer`,
     does **not** contain `X-API-Key`; `structuredContent.upstream_detail` is the original;
   - the same with `Authorization: Bearer ` (empty) and with `Authorization: Basic abc` → the `malformed` text;
   - a Bearer API key with /v1 401 `Invalid API key.` / `API key has been revoked.` / `API key has expired.` → reasons
     `unknown key` / `revoked` / `expired`; a `ct_` token with 401 → the collection-token text;
   - a 403 `This key does not have the 'write' scope.` → the scope text containing the upstream detail;
   - **x402 unchanged:** keyless `transcribe` → 402 PaymentRequired: the tool result equals today's byte for byte (text, `structuredContent`,
     `isError`, no `_meta` change); keyless paid retry → 403 `This collection is not owned by the paying address.` is rendered exactly as
     today; the existing `t4Paid.test.ts` cases pass without edits;
   - a gateway-internal 401 → the server-side text.
3. Verify (slot from the lead): in `mcp-shim/`, `npm run lint`, `npm run build`, `npx jest --maxWorkers=2` (record the base count first).
   Bar: §1.
4. Handoff note: head, numbers (base and new test counts), anything contradicting §2.

Deploy: the mcp-shim image is separate from api-service; the lead adds it to the stack's single deploy. Live (lead): the friction-log
repro (`tools/call get_usage` with `Authorization: Bearer `) returns the `malformed` guidance; one keyless `transcribe` still returns the
402 payment-required result unchanged.

## 5. Not verified by the planner
- Nothing run; the shim's bar is the recorded T4 one, with no test count.
- That no x402-served request can yield a 401 rests on the route and middleware reading in §2; the unchanged-402 tests are the proof.

## 6. Scope note (planner, 2026-10-20 18:12Z, from the lead's FYI)

The owner added `chore/registry-listing-0.2.1` @ 606ad4d (mcp-shim 0.2.0 → 0.2.1 and the registry `server.json` text) to the stacked
deploy; the lead merges it onto the final tip after #27. It changes `SERVER_VERSION` in `mcp-shim/src/mcpServer.ts`. **#24 must not
change `SERVER_VERSION` or `server.json`**; its `mcpServer.ts` edit is limited to threading `authState` (D2), which keeps the merge clean.

## 7. P1 handed to review (planner record, 2026-10-20 18:50Z)

Builder report 17:44Z: rag-widget `feat/issue24-mcp-auth-wording` @ 4e3e6b2 (off the closed #28 tip ac731e4, unpushed); mcp-shim lint 0 / 0,
build 0, jest 72 passed / 0 failed (base 50, +22); root lint 0 / 1168. Verified by the planner (read-only): one commit; four files, all
under `mcp-shim/` (`httpServer.ts`, `mcpServer.ts`, `result.ts`, new `tests/authWording.test.ts`); no `SERVER_VERSION` or `server.json` line
changed (§6); `t4Paid.test.ts` untouched (x402 cases pass unedited); `result.ts` rewords only when an `authState` is present: 401 by state,
403 only for details starting `This key `, with `structuredContent.detail` = the MCP text and `upstream_detail` = the original.
Builder's reading of D5, **agreed by the planner and the lead**: a gateway-internal 401 gets the server-side sentence in the text only and
its `structuredContent` stays the /v1 body, since D4 applies to reworded cases and D5 appends rather than rewords. Numbers not re-run by
the planner.

## 8. P1 closed (lead, 2026-10-20)

Lead's independent run at rag-widget 4e3e6b2 (4e3e6b2..51829a5 is the two review files only): mcp-shim `npm run lint`
0/0, `npm run build` 0, `jest --maxWorkers=2` 7 suites / 72 passed / 0 failed (base 50, +22); root `npm run lint`
0 errors / 1168 warnings (baseline). Root tsc/jest do not include mcp-shim (builder, confirmed by config), not run.
Reviewer clearance at 4e3e6b2 accepted (x402 402 and ownership 403 byte-identical regressions pass). **#24 P1 closed
at 4e3e6b2** (tip 51829a5), unpushed, undeployed; ships with the stack. Live check after deploy: the friction-log repro
(empty Bearer on `get_usage`) returns Bearer-worded guidance.

**Reviewer:** cleared at 4e3e6b2 (verdict and runs in `docs/review/issue-24-p1/01-review-reviewer.md`). Artifacts committed docs-only by the
builder at 51829a5 on 4e3e6b2 (two files), verified by the planner. Code head for the lead's run: 4e3e6b2; branch tip: 51829a5.
