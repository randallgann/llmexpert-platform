# TEST_FLAKES — two suites fail about once in fifteen full jest runs

Evidence (RETENTION_FIX.md §2 R9; builder row of 2026-12-17 20:36Z): on `1fd91b6` the reviewer's full run failed at
`tests/unit/api/middlewares/rateLimiter.test.ts:111` (429 expected, 200 received); the builder's 8 full runs had one failure at
`tests/integration/api/controllers/v1Api.test.ts:684` and `:845` (404 received); 6 full runs on base `c40655d` clean; the two suites
alone, 30 and 20 times, clean. Both suites pass in isolation and fail only in full runs at `--maxWorkers=2`. Test-only work, low
priority behind the transcriptor deploy and the ingestion agent's P1.

## §1 Plan (planner, 2026-12-17, read-only; anchors at rag-widget `origin/main` c40655d; branch `test/flakes` off `origin/main` after RETENTION_FIX merges)

### 1.1 What is known from the code

- **`rateLimiter.test.ts:111` (429 expected, 200 received) is wall-clock.** `tokenUsageLimiter` (`src/api/middlewares/rateLimiter.ts:15`)
  is one module-level express-rate-limit 7.5.1 instance with the default MemoryStore, `windowMs` 60 s, `max` 10. The store's window
  for a key starts at its first hit and the count resets to zero when 60 s elapse (express-rate-limit `windowMs` reference). The test
  sends 10 requests for `user-1` and expects the 11th to be 429. Under a loaded machine with two workers, ten supertest round trips
  plus the test's own setup can straddle the reset: the 11th request opens a new window and gets 200. In isolation the whole test takes
  milliseconds, so it never fails there. No shared-state or order dependence is needed to explain it, and none was found (the
  instance is shared across the file's tests, but every test uses a distinct user id or IP, so sharing only ever adds hits).
- **`v1Api.test.ts:684` has a wall-clock mechanism too, but it explains a 200, not a 404.** `consumeRateLimit`
  (`src/services/programmaticApiKey/rateLimit.ts:59-61`) keys the counter on `Math.floor(Date.now() / 60000)`. `throttled-key` has
  `rateLimitPerMinute: 1`; the test expects the first `GET /v1/channels` to answer 200 with remaining 0 and the second 429. If a minute
  boundary falls between the two requests the second lands in a fresh window and answers 200. That is a real nondeterminism to fix,
  but the recorded failure was a **404**, which this cannot produce.
- **The 404s at 684 and 845 are not explained yet.** Both routes are registered unconditionally (`v1Routes.ts:63, 81`). A 404 on them
  can only come from: the router's fallthrough "No such endpoint" (`v1Routes.ts:93-94`, reached when a handler calls `next()` without
  responding), `authorization.ts:36/57` ("Channel/Collection does not exist", when the mocked `Channel.findOne` returns null), or a
  controller `notFound`. The fixtures in the test are constants with no mutation anywhere in the file; `Channel.findOne` is a factory
  mock that `jest.clearAllMocks()` does not reset (jest config has no `resetMocks`); `process.env` is only mutated in unrelated suites
  (logger, encryption, sweeps, collectionToken) and jest isolates the module registry per file. Nothing in the record says which
  `detail` the 404 carried, and that one string would settle it. Guessing further is not useful; capturing it is.

### 1.2 Fixes (test-only; one production refactor that changes no behaviour)

- **R1 `rateLimiter.ts`: a factory beside the instance.** `export function createTokenUsageLimiter(overrides: Partial<Options> = {})`
  returning `rateLimit({ ...the current options, ...overrides })`, and `export const tokenUsageLimiter = createTokenUsageLimiter()`.
  Production imports are untouched and the instance is byte-for-byte the same configuration. The same for `rateLimiter` is not needed
  (no test exhausts it).
- **R2 `rateLimiter.test.ts`: no clock.** Each test builds its own limiter with `createTokenUsageLimiter({ store: new CountingStore() })`,
  where `CountingStore` is a ten-line test helper (`tests/helpers/countingStore.ts`) implementing express-rate-limit's `Store` with a
  `Map<string, number>` and no `resetTime` arithmetic (`increment` returns `{ totalHits, resetTime: undefined }`); `windowMs` is then
  irrelevant and the limit holds for the life of the test. The user-1/user-2 and IP tests keep their assertions. Fake timers are **not**
  used: supertest needs real I/O timers, and `jest.useFakeTimers` with express-rate-limit's interval-based MemoryStore is the classic
  hang.
- **R3 `v1Api.test.ts` rate-limit test: pin the minute.** In the 'rate limiting' test, `const clock = jest.spyOn(Date, 'now')
  .mockReturnValue(Date.parse('2026-07-15T12:00:30Z'))` before the two requests, and `clock.mockRestore()` in a `finally` inside the
  test, so no suite hook changes and no other test sees the pinned clock. `FakeRedis` expiry also reads `Date.now`
  (`tests/helpers/fakeRedis.ts:57, 81`) and stays consistent under the same pinned value. No production change.
- **R4 Capture the 404 before fixing it.** Two small additions so the next failure explains itself: (i) in `v1Api.test.ts`, a helper
  `expectStatus(res, code)` that on mismatch fails with `res.status`, `res.body.title` and `res.body.detail` in the message, used at the
  assertions in the 'rate limiting' and 'collections query' tests (684, 845 and their neighbours); (ii) the acceptance loop (R5) runs
  jest with `--json --outputFile=<scratch>/run-N.json` so a failure's message survives the run. If a 404 recurs, its `detail` names the
  source: "No such endpoint" means a handler fell through to the fallback (then read that handler's `next()` paths); "Collection
  'col-a' does not exist" means the `Channel.findOne` mock answered null (then look at mock reset order and `jest.clearAllMocks`
  interplay with a request still in flight from the previous test). **Either finding is a second commit on the same branch, not a new
  packet, unless it reaches production code, which stops and reports.**
- **R5 Acceptance: ten consecutive full runs green** at `--maxWorkers=2 NODE_OPTIONS=--max-old-space-size=2048`, about 15 minutes
  each. A loop script `scripts/test/jest-loop.sh <N> <outdir>` (bash, 15 lines: run, keep the json, stop at the first red, print a
  one-line tally) committed with the branch, run on the lead's slot as one background job overnight, the slot released at the end.
  A red run is read from its json, not re-run away. If the 404 does not recur in ten runs, it is recorded as unreproduced with the
  capture in place, and the row closes on the two wall-clock fixes.
- **R5a (2026-12-17 20:51Z, builder's measurement):** a full run at `--maxWorkers=2` takes 16-41 s on this Mac, not ~15 min. With
  2 reds in 23 full runs so far (about 1 in 12), ten greens in a row would happen by chance about 40 % of the time, so **the
  acceptance is N = 50 consecutive green runs** (about 30 minutes on the slot; the chance of 50 greens at the observed rate is about
  1 %). No overnight job. The loop script's `<N>` argument already covers it.
- **R6 Scope:** `src/api/middlewares/rateLimiter.ts` (R1), `tests/unit/api/middlewares/rateLimiter.test.ts`, `tests/helpers/countingStore.ts`,
  `tests/integration/api/controllers/v1Api.test.ts` (R3, R4), `scripts/test/jest-loop.sh`. Bar: tsc 0, eslint 0 errors / no new warnings,
  the two suites green in isolation, then R5. Nothing in `rateLimit.ts`, `v1Routes.ts` or any controller.

- **R7 (2026-12-18 00:1xZ, after §2's run 19):** a third suite, `tests/unit/api/publicSearchRoutes.test.ts:199` (ten anonymous
  searches then a status check), went red with a 404 for a 200, and nothing captured the body because `expectStatus` lived in one
  file. Rulings:
  - **Scope widens to capture, not to fixes:** `expectStatus(res, code)` moves to `tests/helpers/expectStatus.ts` and is used at every
    status assertion in the three suites (`rateLimiter`, `v1Api`, `publicSearchRoutes`), including the ones inside loops. On a mismatch
    it fails with: status, `content-type`, `x-request-id`, and the body as text cut at 600 characters. Both routers' 404 messages
    already carry `No such endpoint: <METHOD> <originalUrl>` (`v1Routes.ts:94`; `publicSearchController.ts:239-241`), so one captured
    body separates "the request asked a wrong path" from "a handler called `next()` without answering" from a mocked lookup's
    "does not exist".
  - **No new hypothesis is acted on** (the shared one, a catch-all reached through an unanswered `next()`, is plausible and is what the
    capture will confirm or refute). No production code changes in this row.
  - **The 50-run count restarts from zero on the new head**, about 30 minutes; a red run that carries a body is **not a failure of the
    row**: it is the result. The row then closes in one of two ways: 50 consecutive greens (recorded as "not reproduced in 50, capture
    in place"), or one red whose body names the source, recorded in §2 with the body, and a new row for the fix (test-side here;
    production-side stops and reports). The loop stops at the first red, as the script already does.
  - The `rateLimiter` and `v1Api` wall-clock fixes (R1-R3) stand regardless.

- **R8 (2026-12-18 00:2xZ, after §2.4's run 22, the captured body):** the 404s are `text/plain` "not found" from **other local
  processes**: supertest starts the app on the wildcard address (`::`, port 0) and connects to `127.0.0.1:<port>`; when another
  process on this Mac (Claude Code sessions, among others) has bound `127.0.0.1:<that port>` specifically, macOS delivers the
  connection to the specific bind, so the test talks to a stranger. Reproduced with plain Node (§2.4). This explains "only in full
  runs, only on this machine, any suite with many requests", and why the reviewer saw it too. **Fix (a), approved, test-only:** one jest
  `setupFiles` entry that makes a `listen(0)` with no host bind `127.0.0.1` (patching `http.Server.prototype.listen` only for the
  no-host, port-0 call supertest makes; a comment names the mechanism and this packet; a small test asserts the bound address is
  `127.0.0.1`). No suite changes, no production code. The `expectStatus` helper stays: it is what caught this. The rateLimiter and v1
  wall-clock fixes (R1-R3) stand on their own evidence. **Acceptance (lead's variant, 00:21Z):** the mechanism is deterministic, so the proof is the reproduction, not
  a long loop: §2.4's plain-Node script becomes a committed test (`tests/unit/helpers/loopbackBind.test.ts`: hold `127.0.0.1:P`
  specifically, show that a `::` listener on P reached via 127.0.0.1 gets the stranger and that the patched `listen(0)` never receives a
  port the OS has handed to a specific bind), plus **20** consecutive green full runs on the new head. 20 green then closes the row as
  **root-caused and fixed**, with §2.4's body as the proof. Record in the walkthrough backlog: "a flake that was never in the app".

### 1.3 Not verified here
- That the 60 s reset is what the reviewer's machine hit (the mechanism is certain; the timing of that run is not recorded).
- The 404's source (R4 exists because it is unknown).

## §2 Findings (builder, 2026-12-18; rag-widget `test/flakes` 14f6412)

### 2.1 The R5a loop: red at run 19 after 18 green
- `scripts/test/jest-loop.sh 50`, `--maxWorkers=2`, NODE_OPTIONS 2048. Runs 1-18 green (2923 passed, 0 failed, 13 skipped, 16-38 s
  each); the lead's PAUSE for the 23:55Z deploy held between runs as designed. Run 19 failed: 2922 passed, 1 failed.
- The failure is in a **third suite**, not one of the two in §1: `tests/unit/api/publicSearchRoutes.test.ts:199`, "the 11th search is a
  402 sign-in prompt…", inside its loop of ten anonymous `POST /api/public/search/talks`: `Expected: 200, Received: 404` (test 7 ms).
- **The capture did not name the source.** R4's `expectStatus` is only in `v1Api.test.ts` (R6 scope); this suite asserts with plain
  `expect(res.status).toBe(200)`, so `run-19.json` holds the status and nothing else. No title, detail or body was recorded.

### 2.2 What the code allows (read, not run)
- The public search router (`publicSearchRoutes.ts`) can answer 404 in exactly two ways: `houseCollection`'s "No such search: '<slug>'"
  (`houseCollections.ts:99`; not plausible here, the slug is the constant `talks` and the same request answered 200 in the other runs), or
  the catch-all `publicSearchNotFound` "No such endpoint" (`publicSearchController.ts:239-241`), reached only when a middleware or the
  handler calls `next()` with no error (or a falsy one) instead of answering.
- `/v1` has the same shape: §1's 404 sites (`v1Api.test.ts` 684/845) sit behind the same kind of catch-all (`v1Routes.ts:93-94`).
- So the shared candidate is now "a request fell through to its router's catch-all", in two different routers, intermittently, only under
  the parallel full run. It is not shown. §1's other candidate (the `Channel.findOne` mock answering null) cannot give a 404 on this
  route (a private collection is a 403 here, `searchService.ts:100`).

### 2.3 Proposed next step (needs a ruling: outside R6)
- Move `expectStatus` to `tests/helpers/expectStatus.ts`, use it at the status asserts of `publicSearchRoutes.test.ts`, and run the loop
  again until a red carries the detail. "No such endpoint" then points at a `next()` path, and the body's request id ties it to the run's
  log. No fix before that (lead, 00:11Z); no heavy run until the ruling.

### 2.4 The R7 loop: red at run 22 after 21 green; the body names the mechanism (rag-widget `test/flakes` c1b540e)
- Same loop, from zero on the R7 head, jest cache in scratch. Runs 1-21 green; run 22: 2921 passed, **2 failed**, both 404s:
  - `v1Api.test.ts:443` "GET /v1/channels/{channelId}/sources 400s on an unknown type", through `expectStatus`:
    `expected HTTP 400, got 404 for GET /v1/channels/chan-a/sources?type=podcast; content-type=text/plain;charset=utf-8 x-request-id=-; body=not found`
  - `v1GatewayAuth.test.ts:251` "GET /internal/v1/authenticate spend-gates write routes": `Expected: 402, Received: 404` (a fourth suite,
    no expectStatus, so status only).
- **The 404 is not from the app.** Every router here answers problem+json with an `x-request-id` (§2.2); this one is `text/plain`,
  body `not found`, no request id. The request reached a **different process**.
- **Mechanism: a loopback port collision.**
  - supertest's `request(app)` starts the app with `listen(0)`, which binds the wildcard `::`, then always connects to
    `http://127.0.0.1:<port>` (`node_modules/supertest/lib/test.js:51`).
  - On macOS a wildcard bind succeeds on a port that another process already holds on `127.0.0.1` specifically, and a connection to
    `127.0.0.1:<port>` then goes to the specific bind, not to the app.
  - Reproduced with plain Node on this Mac: a server on `127.0.0.1:P` answering "not found", then `listen(P)` on `::` succeeds; a request
    to `127.0.0.1:P` gets "not found" (404) and one to `[::1]:P` gets the app.
- **Who holds those ports here:** at 00:3xZ eight processes listened on `127.0.0.1` in the ephemeral range (49152-65535), all Claude Code
  sessions on this Mac (`lsof -iTCP -sTCP:LISTEN`). A GET to an unknown path on seven of them answers exactly
  `404 text/plain;charset=utf-8` `not found`, byte for byte the failing response.
- **What this explains:** a 404 in any suite that uses `request(app)`, at random, only when the kernel hands the app a port that a local
  session already holds on loopback. The seats' own sessions supply the listeners, so it shows on this Mac and not on a clean CI runner, and
  more listeners mean more collisions. That covers the v1Api 404s in §1 (684/845), §2.1's publicSearchRoutes 404 and both of run 22's.
  It does **not** explain §1's `rateLimiter.test.ts:111` 200 (a collision answers 404), which stays the wall-clock reset that R2 removed.
- **Not fixed** (R7: a red with a body is the result). The fix is test-side and small, for a ruling:
  - (a) A jest setup file (`setupFiles`) that makes supertest's app bind `127.0.0.1`. The OS then refuses a port that is already held,
    and picks another.
  - (b) Or a `testRequest(app)` helper, `request(app.listen(0, '127.0.0.1'))` with the server closed after; that means every suite's
    imports change.
  - Then the 50-run loop again.
  - The R2/R3 clock fixes and the R7 capture stay as they are.

### 2.5 The fix, its acceptance, and the platform difference (rag-widget `test/flakes` d07fbf3)
- **R8 fix (9db0178):** `tests/setupLoopbackListen.ts`, a `setupFiles` entry of jest's node project. A no-host port-0 listen binds
  `127.0.0.1` synchronously through net.Server's `_listen2` (supertest reads the port right after `listen(0)`, and a listen with a host
  resolves it asynchronously).
- **R8a acceptance:** 20 of 20 consecutive full runs green on 9db0178 (2931 passed, 0 failed, 13 skipped each, 14-36 s).
- **The collision is macOS-only (review, 00:34Z):** it is BSD socket semantics, where a wildcard bind coexists with a specific one on the
  same port. Linux refuses that wildcard bind with EADDRINUSE, so a clean Linux CI runner could never show the flake.
  - d07fbf3 makes the repro test assert each platform's behaviour: on macOS 127.0.0.1 reaches the stranger, elsewhere the bind is refused.
  - Verified in a throwaway `node:22` container (Linux aarch64, Node 22.24.0): loopbackBind 8/8, with the first case taking the "bind is
    refused (linux)" branch; with rateLimiter, v1Api and publicSearchRoutes, 108/108.
  - The patched path (the 127.0.0.1 bind refused on a held port, the synchronous bind, supertest over 127.0.0.1) passes on both.

### 2.6 Merged (lead)

- rag-widget `main` = `abf69f2` (test/flakes rebased onto the deployed head; reviewed clear at d07fbf3, 02:55Z: tsc 0, eslint 0/1099, full jest 2931/0, 20/20 acceptance, Linux 108/108). Production change is only R1's factory in `rateLimiter.ts` with the same instance configuration; no deploy for it. The next api-service deploy carries it.
