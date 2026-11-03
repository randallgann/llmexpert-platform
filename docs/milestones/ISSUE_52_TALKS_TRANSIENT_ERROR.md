# Issue #52: `/talks` shows the exhausted-allowance card during a Redis window

**Owner's word (2026-11-03, second of three):** fix the transient-error message. GitHub #52. Packet by the planner (the lead's row carried the
brief); rag-widget off `origin/main` @ `3d5d310` (= live).

## §1 Cause (read-only at 3d5d310)

- `publicAllowance.consumeFree` answers **`null` for three different things**: the limit is reached (the Lua grants 0), there is no Redis
  client (`:128`), or the Redis call throws (`:135`). `peekFree` likewise answers `false` for "none left" and "can't tell" (`:111-118`).
  That is TC1's **fail-closed** policy: Redis-down never means free. It stays.
- The #51 route maps every `null` to **402 `web_allowance_reached`** (`publicSearchController.ts:66-80`), which the page renders as the
  sign-in card. During the startup window before Redis connects, every anonymous visitor sees "You've used today's 10 free searches".
- **`document.title` is set at runtime:** confirmed, `views/talks/index.tsx:176-177` (`document.title` and `og:title` from the page's `meta`).

## §2 Plan

1. **`publicAllowance`:** `consumeFree` and `peekFree` keep their signatures for the `/v1` callers, and gain **result variants** the web route
   uses: `consumeFreeResult(caller) → {ok:true, unit} | {ok:false, reason:'exhausted'} | {ok:false, reason:'unavailable'}` (no client, or
   the call threw) and `peekFreeResult` the same way. The existing functions become thin wrappers (`unavailable` → `null`/`false`, as today),
   so **the `/v1` x402 keyless path is unchanged**: it still answers a 402 `PaymentRequired` whether exhausted or unavailable (an API
   caller can pay; a test pins it).
2. **The web route** (`publicSearchController`), anonymous branch:
   - `exhausted` → 402 `web_allowance_reached` as today (event `refused`);
   - **`unavailable` → 503**, `typeSlug 'web-allowance-unavailable'`, `code: 'web_allowance_unavailable'`, title `Search is briefly unavailable`,
     detail `Try again in a moment.`, **`retryAfterSeconds: 10`** (the `ProblemError` option that sets `Retry-After`); **no allowance key is
     touched and no event row is written** (nothing was asked and nothing was refused for allowance); one `logger.warn` per occurrence.
   - **Signed-in stays per TC1:** `freePublicQueryAvailable` false → `checkQueryBudget` → the wallet pays $0.02. Known and deliberate
     (fail closed to paid); noted here for the owner, not changed.
3. **`meta`:** if its `allowance.remaining` is read from Redis, it becomes **`null` ("unknown") when Redis can't tell**, instead of 0, so the
   page doesn't say "0 free searches left today" before the first search. The builder confirms how `meta` computes it.
4. **The page** (`views/talks/index.tsx`): a 503 (or `code: 'web_allowance_unavailable'`) → a new `kind: 'unavailable'` state: "Search is
   briefly unavailable. Try again in a moment." with a **Retry** button that re-runs the same question; **never the sign-in card**. The
   allowance counter line is hidden while `remaining` is `null`.
5. **Tests:** `consumeFreeResult` → `unavailable` with no client and on an `eval` throw, `exhausted` on a 0 grant, `ok` on a grant; the route
   maps each (402 vs 503 with `Retry-After: 10`, no event and no key touched on 503); the `/v1` keyless path still answers 402
   `PaymentRequired` for both (unchanged); `meta` gives `allowance.remaining: null` when unavailable; the page renders the unavailable
   state (not the sign-in card) on a 503 and hides the counter when `remaining` is `null`.
6. **Branch:** `fix/issue52-talks-transient` off `origin/main` @ `3d5d310`. **Files:** `src/services/v1/publicAllowance.ts`,
   `src/api/controllers/publicSearchController.ts`, `src/views/talks/index.tsx`, tests. No migration, no `/v1` behaviour change.
7. **Bars:** the standard rag-widget bar (full jest 0 failed; lint 0 errors, warnings ≤ 1100; tsc 0; build 0); a screenshot of the
   unavailable state at 390 and 1440 (a mocked 503). **Deploy:** api-service image, by the lead on the owner's word; the live check is a
   fresh pod's first seconds (`/talks` shows "briefly unavailable", not the sign-in card) if that window can be caught, else the mocked proof.

## §3 Builder head `97b0778`: planner verification (read-only, 2026-11-03 18:2xZ)

- `3d5d310` is an ancestor of `97b0778`: one commit, 6 files (+200/−51): the three planned source files and three tests
  (`publicAllowance.web.test.ts`, `publicSearchRoutes.test.ts`, `publicSearchPage.test.tsx`). No migration, no `/v1` source change.
- **As planned:** `FreeResult`/`PeekResult` with `reason: 'exhausted' | 'unavailable'` (`publicAllowance.ts:109-142`); the web route's anonymous
  branch answers **503 `web_allowance_unavailable` with `retryAfterSeconds: 10`**, touches no key and writes no event (`publicSearchController.ts:145-149`),
  and keeps 402 `web_allowance_reached` + the `refused` event for `exhausted`; the page's `Allowance.remaining` is `number | null`, the counter
  line renders only when it isn't `null` (`index.tsx:337`), and a 503 or `web_allowance_unavailable` maps to the `unavailable` state with a
  Retry button (`:119`, `:377-380`).
- **Builder's note, accepted:** the web route uses `consumeFreeWeb`, so `consumeFreeWebResult` was added beside `consumeFreeResult`/`peekFreeResult`.
  A tier at 0 or a missing IP counts as `exhausted` (nothing is offered), and only "no client" or a throw as `unavailable`. Right.
- **The `/v1` keyless path:** `x402Payment.search.test.ts` runs with `getRedisClient: () => null`, i.e. the unavailable case, and expects today's
  402. The reviewer confirms the pin.
- **Not verified by me:** the bar and the screenshots (the reviewer's); the live first-seconds window (the lead's, if it can be caught).

## §4 Cleared; lead's independent run (2026-11-03 18:3xZ)

- Reviewer: clear at `97b0778`; evidence committed docs-only at `b21d8a7` (branch head). Browser proof: the "briefly unavailable" state with Retry on a mocked 503, no exhausted card, no counter.
- Lead, throwaway worktree at `97b0778`: eslint 0 / 1100; tsc 0; jest 2852 / 13 / 0; build 0.
- Not exercised: a real Redis outage. Post-deploy check: the first seconds after the pod starts (a search in the startup window should answer 503 `web_allowance_unavailable`, not the exhausted card).
- Deploy = api-service image from `b21d8a7`; no migration, no k8s change. Waiting on the owner's word.

## §5 Deployed; startup-window check PASSED (owner's word "deploy both", 2026-11-03 18:46Z)

- api-service image from `b21d8a7`; rollback `api-service:pre-issue52` = `sha256:694996fa8f40…` (the #51 image). Rolling restart, no migration.
- **The check that failed last time now passes:** the new pod was ready at 18:46:17Z; the first web search in the startup window answered **503 `web_allowance_unavailable`** (no allowance consumed), and the next two answered 200 free with the counter intact (remaining 8, then 7). The exhausted card no longer appears for a transient store failure.
- Closed.
