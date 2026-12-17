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

### 1.3 Not verified here
- That the 60 s reset is what the reviewer's machine hit (the mechanism is certain; the timing of that run is not recorded).
- The 404's source (R4 exists because it is unknown).
