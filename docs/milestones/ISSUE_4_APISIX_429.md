# Issue #4 — APISIX 429 bodies and Retry-After (rag-widget gateway config only)

Packet lead → planner, 2026-10-19 22:30Z. GitHub randallgann/llmexpert-platform#4. Repo: rag-widget `main` @ `b5dc2e9`.
Scope: **rag-widget `kubernetes/base/apisix/`** (and the production overlay if it carries APISIX config) plus the kubernetes unit tests
that cover it. No Node code, no `/v1` controllers, no contract change unless the planner finds the 429 shape in `openapi/openapi-v1.yaml`
disagrees with what will ship (then the lead edits the contract). Hard stops per CLAUDE.local.md; host resource rule in force.

## 0. Intent (lead)
Today the gateway's `limit-count` plugin answers 429 with `{"error_msg": "<the whole body as a string>"}` and no `Retry-After`, on every
route (observed in T3-P4 and T4-P3). Done when: a 429 on `/v1/*` is `application/problem+json` (the same shape `problemDetails.ts`
emits for `rate-limited`, with `retry_after`), a 429 on `/mcp` is a JSON-RPC error object, both carry `Retry-After: <seconds>`
(the plugin's window remainder or the configured window), covered by the kubernetes unit tests and one live check after apply.
Prefer one mechanism (a response-rewrite on status 429 per route group) over per-route copies. Deploy = `kubectl apply` of the rendered
APISIX config by the lead on the owner's word, with `kubectl diff` first and a live 429 reproduced with a throttle key.

## 1. Baseline (planner, 2026-10-19 22:40Z)

rag-widget `main` @ b5dc2e9 = `origin/main` (verified after fetch). b5dc2e9 is the docs-only review-artifact commit on top of 2ac8aab,
whose numbers the lead recorded in ISSUE_14 §11: lint 0 errors / 1168 warnings, jest 1861 passed / 13 skipped / 0 failed, build 0.
Reused as this issue's baseline; no verify run from the planner's seat (host rule). The kubernetes suite that covers the gateway
config is `tests/unit/kubernetes/x402Edge.test.ts` (20 tests). Bar: 0 / no new warnings / 0 failing / no new skips.

## 2. Investigation (planner, read-only)

### 2.1 Why the body is `{"error_msg": "<string>"}` today
Every route under `kubernetes/base/apisix/routes/` already sets a JSON `rejected_msg` on `limit-count` (problem+json text on
`v1-api`, `v1-x402-pay`, `v1-x402-read`, `well-known`; a JSON-RPC error on `mcp-shim`, `mcp-shim-keyed`). The plugin itself wraps
`rejected_msg` as `{"error_msg": <string>}` with `Content-Type: application/json` and sets no `Retry-After`. So the shape is the
plugin's envelope, not a wrong string in our config. On five routes nothing in Node is involved. **Amended (§7):** on `v1-api.json` the
common 429 is the app's own, thrown by `/internal/v1/authenticate` behind `forward-auth` (`v1ForwardAuthController.ts:107-109`) and
relayed with `Content-Type` and `Retry-After` already correct; only that route's 600/min backstop 429 has the plugin envelope.
`show_limit_quota_header` is `false` on every route, deliberately: turning it on would put the gateway's backstop `X-RateLimit-*`
on every response and clobber the per-key headers the app sets (`v1RateLimiter.ts`).

### 2.2 The target shapes
- `/v1` and `/.well-known/x402`: what `problemDetails.ts:89-103` emits for `problems.rateLimited`: header `Retry-After: <seconds>`,
  `Content-Type: application/problem+json`, body members `type` (`https://api.llmexpert.io/errors/rate-limited`), `title`
  (`Too many requests`), `status` (429), `detail`. The app adds `instance` (the request id) and has **no `retry_after` body member**;
  the contract (`openapi-v1.yaml:1015`, `RateLimited` = `Retry-After` header + `Problem`) agrees. A static rewrite body cannot carry
  the per-request id, so `instance` is omitted at the gateway; the `request-id` plugin still sets the `X-Request-Id` header.
- `/mcp`: a JSON-RPC error object, as today's `rejected_msg` already is: `{"jsonrpc":"2.0","error":{"code":-32000,"message":…},"id":null}`,
  `Content-Type: application/json`.

### 2.3 Mechanism
APISIX 3.13.0 (`kubernetes/base/apisix.yml:35`, same in compose). `config.yaml` has no `plugins:` allow-list, so the default list is in
force and `response-rewrite` is available (default-enabled plugin; the builder confirms with `apisix` docs for 3.13 if in doubt).
`response-rewrite` runs in the header/body filter phases on any response of a matched route, including one `limit-count` produces in
the access phase, and takes `vars` (`[["status","==","429"]]`) so it fires only on the 429. It can set headers and replace the body.
This is one mechanism, one plugin block per route; the differing bodies are data. A `global_rule` was considered and rejected: the two
`/mcp` routes need a different body from the four problem+json routes, and `apply-config.sh` only converges routes.

### 2.4 Retry-After value
`limit-count` exposes the window remainder only through `X-RateLimit-Reset` with `show_limit_quota_header: true` (rejected, §2.1).
The packet allows "the configured window": every route has `time_window: 60`, so `Retry-After: 60`, static per route, equal to that
route's `time_window`. A client waiting the full window is always safe. **D1 (planner): static window.**

### 2.5 Tests and apply path
`tests/unit/kubernetes/x402Edge.test.ts:26-29` pins `v1-api.json` byte-for-byte (sha256) to the T3-P3 head; this issue edits that file,
so the pin is re-set deliberately (§4.3). `apply-config.sh --dry-run <dir>` renders the routes with placeholders substituted without
the admin API. Deploy: the k3s overlay builds the ConfigMap from `kubernetes/base/apisix/` via kustomize; the `apisix-configure` Job
(`apisix.yml:136-150`) is immutable, so the deploy is: `kubectl diff -k`, delete the job, re-apply, then reproduce a 429.
No file under `kubernetes/overlays/` carries APISIX route config (only replica/resource patches), so the base routes are the only edit.

## 3. Decisions and rulings

- **D1 (planner):** `Retry-After` = the route's `time_window` (60), static. See §2.4.
- **D2 (planner):** keep today's `rejected_msg` on every route unchanged. If the rewrite ever does not fire, the client still gets a
  429 with JSON text inside `error_msg`, which is today's behaviour, never worse.
- **R1 (lead to rule):** the packet says "with `retry_after`". The app and the contract carry it only as the header. Default: header
  only, body = `type/title/status/detail`. Say yes if you want a `retry_after: 60` extension member in the body too (the `Problem`
  schema allows extension members; the lead would add it to the contract example).
- **R2 (lead to rule):** the local reproduction in §4.5 brings up the compose gateway stack (etcd, apisix, configure one-shot, edge,
  redis). On the 16 GB host that counts as a heavy step: the builder asks for the slot. Default: run it. If you would rather the live
  check after apply be the only proof, say so and the builder skips §4.5.
- **Escalate, don't improvise:** if the rewrite does not replace the `limit-count` body in §4.5 (or live), stop; the fallback would be a
  `serverless-pre-function` in the `header_filter`/`body_filter` phase, which is a different mechanism and the lead's call.

## 4. Phase P1 (single phase) — builder

Branch `feat/issue4-apisix-429` off `origin/main` b5dc2e9 (fetch first; local `main` in the shared checkout may be stale; check
`git branch --show-current` before each commit). Files: the six route JSONs and `tests/unit/kubernetes/x402Edge.test.ts` (or a new
sibling test file). Nothing under `src/`, no contract edit.

1. **Add `response-rewrite` to every route that has `limit-count` except `v1-api.json`** (five routes; R3/§7: the keyed route's
   429s are the app's own and must not be rewritten), placed after `limit-count` in `plugins`:
   ```json
   "response-rewrite": {
     "vars": [["status", "==", "429"]],
     "headers": { "set": { "Content-Type": "application/problem+json", "Retry-After": "60" } },
     "body": "{\"type\":\"https://api.llmexpert.io/errors/rate-limited\",\"title\":\"Too many requests\",\"status\":429,\"detail\":\"<this route's detail text, verbatim from its rejected_msg>\"}"
   }
   ```
   For `mcp-shim.json` and `mcp-shim-keyed.json`: `Content-Type: application/json` and `body` = the route's JSON-RPC `rejected_msg`
   text verbatim. Keep `rejected_msg`, `rejected_code` and everything else as is (D2). Keep `desc` ≤ 256 chars. The `vars` operand
   spelling (`"429"` as a string) follows the plugin docs; confirm against the 3.13 docs and keep the test in step with what you ship.
2. **Render check:** `kubernetes/base/apisix/apply-config.sh --dry-run <scratch dir>` renders all six with valid JSON (`python3 -m json.tool`).
3. **Tests** (`tests/unit/kubernetes/x402Edge.test.ts`, new `describe('429 bodies (issue #4)')`), driven by the route files on disk:
   - every route file whose `plugins` has `limit-count` also has `response-rewrite` with `vars` exactly `[["status","==","429"]]`;
   - `headers.set['Retry-After']` equals `String(limit-count.time_window)` for that route;
   - `/mcp*` routes: `Content-Type` is `application/json` and `JSON.parse(body)` matches `{ jsonrpc: '2.0', error: { code: -32000 }, id: null }`;
   - all other routes: `Content-Type` is `application/problem+json` and `JSON.parse(body)` equals
     `{ type: 'https://api.llmexpert.io/errors/rate-limited', title: 'Too many requests', status: 429, detail: <string> }` with no other
     members (R1 default), and `detail` equals `JSON.parse(rejected_msg).detail` (the two texts stay in step);
   - the existing `it.each` at `:33-42` for `/mcp` keeps passing unchanged;
   - **re-pin** `:26-29`: replace the sha256 with the new `v1-api.json` digest and retitle the test
     "the keyed v1-api route is byte-for-byte the issue #4 head (T3-P3 + the 429 rewrite)". Also assert, structurally, that
     `forward-auth`, `proxy-rewrite` and `limit-count` on `v1-api.json` deep-equal their pre-change values (copy them into the test as
     literals from b5dc2e9) so the pin's original purpose, "x402 never touched the keyed route", survives the re-pin.
   - the compose dry-run test, if the suite already runs `apply-config.sh --dry-run` (it imports `execFileSync`), continues to pass.
4. **Verify (one slot, ask the lead first):** `npm run lint`, then `npx jest --maxWorkers=2` with `NODE_OPTIONS=--max-old-space-size=2048`.
   Bar: §1.
5. **Local reproduction (R2 default yes; ask the lead for the slot; it is a separate slot from step 4):**
   `docker compose up -d apisix-etcd apisix apisix-configure edge redis api-service` (per `docker-compose.yml:149-220`, trust mode on),
   wait for the configure one-shot to exit 0, then 61 × `curl -si http://localhost:8080/.well-known/x402` and check the 61st:
   `HTTP/1.1 429`, `Content-Type: application/problem+json`, `Retry-After: 60`, body = the §4.1 problem object; then 61 × a keyless
   `POST http://localhost:8080/mcp` (any JSON body) and check the 61st: 429, `application/json`, JSON-RPC error, `Retry-After: 60`.
   Paste both final responses (headers + body) in the handoff note. `docker compose down` afterwards (the Docker hygiene rule's
   prune is the lead's step after a deploy, not yours; do not prune).
6. **Handoff note:** branch + head, lint/jest numbers, the dry-run result, the two reproduced 429s (or that R2 was ruled no), the new
   sha, and anything that contradicted this plan.

Deploy (lead, owner's word): `kubectl diff -k kubernetes/overlays/k3s`, `kubectl -n rag-widget delete job apisix-configure
--ignore-not-found`, apply, wait for the job; live: a throttle key against `/v1` (600/min is impractical; the `/.well-known/x402` and
keyless `/mcp` routes at 60/min reproduce it with the same mechanism) → 429 + problem+json + `Retry-After: 60`; the keyed `/v1` route's
normal 200 path unchanged (`GET /v1/channels` with a key).

## 5. Not verified by the planner
- No command run beyond git reads and file reads; baseline numbers are the lead's at 2ac8aab (§1).
- That `response-rewrite` fires on a `limit-count` 429 is from the plugin's documented phases, not from a run here; §4.5 / the live check
  is the proof, and §3 says what to do if it does not.
- The `vars` operand spelling for a numeric status in 3.13 (string `"429"` per docs) is the builder's to confirm.

## 6. Lead rulings (2026-10-19 22:25Z)

- **Builder escalation accepted, option A.** On `v1-api.json` the 429 that `/v1` callers actually meet is the app's own
  (forward-auth → `problems.rateLimited`, per-key detail, exact `Retry-After`), relayed by APISIX. A status-429 response-rewrite on
  that route would overwrite it with the static backstop text and a 60 s window: a regression. So: **no response-rewrite on
  `v1-api.json`**; the other five routes (no app-side 429) get the rewrite. The gateway's own 600/min backstop 429 on `/v1` keeps the
  `error_msg` envelope — recorded as a known residual on GitHub #4, rare by construction (per-key limits are far below it).
  Option B (a discriminating var on the relayed `Retry-After`) is not pursued now; it would need proof on APISIX 3.13 and buys only
  the backstop case.
- **R1: no.** `retry_after` stays a header, as the app and the contract have it. Body shapes: problem+json on the `/v1`-family
  routes that get the rewrite, JSON-RPC error on `/mcp`.
- **R2: yes**, reproduce the 429 in the local compose before handoff, in its own verify slot (ask me).
- D1 accepted (`Retry-After` = the window, 60, static; `show_limit_quota_header` stays off).
- Test re-pin of `x402Edge.test.ts` with structural guards: accepted.

## 7. Builder escalation and planner ruling R3 (2026-10-19 22:50Z)

**Erratum to §2.1 (planner).** "The 429 never reaches the app" is wrong for `v1-api.json`. On the keyed route the common 429 comes
*from the app*: `forward-auth` calls `/internal/v1/authenticate`, which throws `problems.rateLimited(<per-key detail>,
rate.retryAfterSeconds)` (`v1ForwardAuthController.ts:107-109`), and APISIX relays it with `client_headers` `Content-Type`,
`Retry-After`, `X-RateLimit-Remaining` (route file, `forward-auth.client_headers`). That 429 is already the contract shape, with the
key's real limit text, the exact window remainder and `instance`. Per-key limits sit far below the 600/min backstop, so it is the 429
`/v1` callers actually see. A `response-rewrite` on `status == 429` would run on that relayed response too and replace it with the
static backstop text and `Retry-After: 60`: a regression. The builder caught this before editing (22:17Z). The other five routes have
no app-side 429 (x402 middleware, `/.well-known/x402` and the shim emit none), so §4.1 stands for them.

**R3 (planner ruling, option A):** `v1-api.json` gets **no** `response-rewrite` and is not edited; its sha pin at
`x402Edge.test.ts:26-29` stays as is and §4.3's re-pin item is void. The rewrite goes on the five other routes (`v1-x402-pay`,
`v1-x402-read`, `well-known`, `mcp-shim`, `mcp-shim-keyed`). The §4.3 test asserts the invariant positively: every `limit-count`
route *except* `v1-api.json` has the rewrite, and `v1-api.json` has none (with the reason in the test name). Residual, for the
lead to carry to the owner: the keyed route's own 600/min backstop 429 keeps the `{"error_msg": …}` envelope and no `Retry-After`.
Option B (a second `vars` term that distinguishes the relayed 429 by its `Retry-After`, e.g. on `sent_http_retry_after`) is unproven
on 3.13 and is only worth doing if the owner wants the backstop shape fixed; it would need the R2 reproduction to show both cases.
Not a separate phase unless the lead asks.

## 8. P1 handed to review (planner record, 2026-10-19 23:15Z)

Builder report 22:21Z: rag-widget `feat/issue4-apisix-429` @ 70f483f; lint 0 / 1168; jest 1872 passed / 13 skipped / 0 failed (11 new);
compose reproduction (R2): the 61st `GET /.well-known/x402` → 429, `application/problem+json`, `Retry-After: 60`; the 61st keyless
`POST /mcp` → 429 JSON-RPC error, `Retry-After: 60`; a 503 was not rewritten (the `vars` guard holds); stack brought down with `-v`.
Handed to the reviewer; builder moved on to #15.

Verified by the planner (read-only on 70f483f): one commit on b5dc2e9; six files, 101 insertions, 0 deletions: the five route JSONs
and `x402Edge.test.ts`; `v1-api.json`, `config.yaml` and everything under `src/` untouched (R3); every one of the five routes carries
`response-rewrite` with `vars [["status","==",429]]`, `Retry-After: "60"` (= `time_window`), `Content-Type` `application/problem+json`
on the three problem routes and `application/json` on the two `/mcp` routes; each problem body's `detail` equals its route's
`rejected_msg` detail; the `/mcp` bodies carry `error.code -32000`; all six route files parse as JSON. Note: the builder used a
numeric `429` in `vars` (the plan guessed the string spelling); the reproduction shows the numeric form fires on 3.13, which resolves
§5's caveat. Not verified by the planner: the lint/jest numbers and the reproduction itself (builder's run; the reviewer's and lead's
follow, one slot at a time).

**Reviewer (22:23Z):** cleared at 70f483f, no blocking findings, no implementation edited; reviewed the six-file diff against R3
option A, R1 header-only and D1/D2. Reviewer's run: `npx jest --ci --maxWorkers=2` 118 suites passed / 1 skipped, 1872 / 13 / 0,
exit 0, including the source/render consistency checks and the unchanged keyed-route hash; the reviewer also reran the compose
reproduction (its script and output are in the artifacts). Artifacts committed docs-only by the builder at e73fa05 on 70f483f
(`docs/review/issue-4-p1/01-*`, four files), verified by the planner. Code head for the lead's run and apply: 70f483f; branch tip: e73fa05.

## 9. P1 closed (lead, 2026-10-19 22:40Z)

rag-widget `feat/issue4-apisix-429` code `70f483f` (6 files, +101: one status-429 `response-rewrite` block on each of
`mcp-shim.json`, `mcp-shim-keyed.json`, `v1-x402-pay.json`, `v1-x402-read.json`, `well-known.json`; `v1-api.json` untouched per §6;
`x402Edge.test.ts` +51), branch tip `e73fa05` (reviewer artifacts, docs-only). Builder: lint 0/1168, jest 1872/13/0, compose repro
of both 429 shapes + a 503 control. Reviewer (row `qitem-20261019222252-9598b9a0`): same numbers plus an APISIX 3.13 reproduction of
four throttle cases (discovery, keyless MCP, x402 pay, x402 read) and a non-429 control. Lead's independent run (throwaway worktree at
`70f483f`, sequenced): lint **0 / 1168**, jest **118 suites / 1872 passed / 13 skipped / 0 failed**; diff read: scope and the untouched
keyed route confirmed. **Closed.** Not verified: live at the edge. Deploy = render the APISIX config (`kubernetes/base/apisix/`
+ overlay), `kubectl diff` the ConfigMap/route objects, apply, then reproduce one live 429 (61 keyless `/mcp` calls in a minute and
the x402 read route) and confirm a keyed `/v1` 429 still carries the app's own problem body. Awaiting the owner's "deploy".

## 10. Deployed; live pass (lead, 2026-10-19 23:32Z)

`kubectl diff -k kubernetes/overlays/k3s` at `70f483f` showed two objects: `ConfigMap/apisix-config` (the #4 change) and
`Deployment/youtube-video-transcriptor` (the inert `YTDLP_PROXY_CHAIN` env from parked #3 P1b, never applied — applying it would have
restarted the worker mid-queue). Applied only the rendered ConfigMap and re-ran `Job/apisix-configure` (six routes applied, "APISIX
configuration applied"). Live: 61st keyless `POST /mcp` in a minute → **429, `application/json`, `Retry-After: 60`, JSON-RPC error
-32000**; 61st `GET /.well-known/x402` → **429, `application/problem+json`, `Retry-After: 60`, problem body**; keyed `GET /v1/channels`
→ 200 (untouched route). Residual as ruled: the keyed route's 600/min backstop keeps the envelope.
