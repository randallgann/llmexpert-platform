# Issue #30: Dashboard "Manage" opens a blank channel page

GitHub: https://github.com/randallgann/llmexpert-platform/issues/30 (has the full repro).
Owner approval (2026-10-21): "send it to planner to get it fixed, also while we are there lets align the button names, if they
both go to the same screen they should say the same things, I guess I would prefer they both read 'Manage'".

## §0 Lead brief

**Repo / branch / base:**
- Repo: `/Users/rgann/source/llmexpert-platform/rag-widget`.
- Branch: `fix/issue30-manage-blank-page`, cut from `origin/main` at `7c8a588`. The local `main` ref is stale; don't branch from it.

**Scope:** dashboard SPA only.
- Main files: `src/components/AnimatedRoutes.tsx`, `src/views/dashboard/index.tsx`, `src/views/channels/index.tsx`, plus their tests.
- `src/views/App.tsx` only if the fix needs it.
- No API, migration or ingress change.

**Problem.** Lead reproduced it live on 2026-10-21:
- Clicking Dashboard → **Manage** goes to `/channels/<id>`. The detail page renders in the DOM, but its wrapper `motion.div` stays at
  inline `opacity: 0`, so the page looks blank. The console shows no errors.
- YouTube → **Details** goes to the same URL and is visible.
- Suspect: `AnimatedRoutes` (`AnimatePresence mode="wait"`, `motion.div` keyed on `location.pathname`, `initial` opacity 0). Its
  `Switch` reads the live location. `/dashboard` is eager, while `/channels/:channelId` is `React.lazy` in `Suspense`.
- The planner confirms the root cause before choosing a fix. Not verified: why the Details path works.

**Owner-requested change:** the channels list button `Details` (`src/views/channels/index.tsx:379`) becomes **`Manage`**, matching
the dashboard (`src/views/dashboard/index.tsx:683`). Both go to the same screen. Keep the icon only if it still fits the label.
Update any test or e2e selector that matches "Details".

**Done when:**
- Dashboard → Manage shows the channel page.
- No authenticated route is left at opacity 0 after any navigation (eager→lazy, lazy→eager, lazy→lazy, same route with a different id).
- A test covers an eager-to-lazy transition and the opacity ending at 1, or the equivalent rendered-visible assertion.
- Both buttons read "Manage".
- The standard bar holds: full jest `--maxWorkers=2` with 0 failed, lint 0 errors with no new warnings, tsc 0. Stage named paths only.

**Hard stops:** as in culture. No deploy and no push. The lead runs the browser check after deploy, on the owner's word.

## §1 Planner

Read-only at rag-widget `origin/main` 7c8a588 (framer-motion 12.34.3, react 19.2.4, react-router-dom 5.3.4).

### 1.1 Root cause (from source; confirmed against the live evidence, not reproduced in a browser)

1. `src/components/AnimatedRoutes.tsx:31-41` wraps `children` (App's `<Switch>`, `App.tsx:948-1150`) in one `motion.div` keyed on
   `location.pathname` inside `AnimatePresence mode="wait"`. The `Switch` gets no `location` prop, so it reads the **live** router
   location.
2. On navigation, `AnimatePresence` keeps rendering the **exiting** wrapper (key `/dashboard`) alone until its exit finishes
   (`framer-motion/dist/es/components/AnimatePresence/index.mjs`, `mode === "wait"` branch). Because its `Switch` reads the live
   location, the exiting wrapper re-renders with the **new** route inside it: `/channels/:channelId`.
3. That route is `React.lazy` with `<React.Suspense fallback={<PageLoader …/>}>` (`App.tsx:982-994`). On the first visit in a
   session the lazy component suspends, so `PageLoader` mounts. `PageLoader` (`src/components/loading/PageLoader.tsx:13-18`) is
   itself a `motion.div` with `exit`.
4. A motion element that **mounts inside a non-present tree** runs `ExitAnimationFeature.mount()`
   (`framer-motion/dist/es/motion/features/animation/exit.mjs:24-31`). It first calls `onExitComplete(id)`, then
   `register(id)`, which sets its entry back to `false` in the `PresenceChild` map (`PresenceChild.mjs:20-31`). Its `update()`
   never starts an exit, because `isPresent` never changes for it. So the entry stays `false`.
5. The wrapper's own exit finishes (opacity 0) and calls `onExitComplete`, but the loader's `false` entry makes it return early.
   When the chunk loads, `PageLoader` unmounts and its entry is deleted. Nothing calls `onExitComplete` again, so `AnimatePresence`
   never swaps in the new wrapper.
6. End state: one `div` at inline `opacity: 0` (the old wrapper, stuck after its exit) holding the fully rendered detail page,
   because its live `Switch` now renders `ChannelDetailPage`. There is no error. This matches #30 exactly: "detail DOM fully
   rendered under a single div at inline opacity 0, no console errors".

**Why Details looked fine.** Nothing here depends on Dashboard being eager. It is a race: a motion element mounts inside the exiting
wrapper during its 150 ms exit. That happens on the **first** visit to any lazy route whose fallback is a `PageLoader` (9 such
routes in `App.tsx`). It also happens whenever the outgoing page mounts a motion element during its exit.
- **Prediction (not verified):** Details, as the first visit in a fresh session, also blanks. Manage works once the detail chunk is
  loaded. The lead likely clicked Details after Manage had loaded the chunk.
- The lead can test this in the browser with a hard reload on `/channels`, then Details. Not needed before the build.
- The `/channels` list route's fallback is `ChannelsSkeleton` (not motion), so entering the list does not trigger it.

### 1.2 Fix (D1–D3)

- **D1. Pin each wrapper to its own location.** `AnimatedRoutes` passes the `location` it keyed on to its child, so the exiting
  wrapper keeps rendering the **old** route until it is removed.
  - This is the standard react-router v5 pattern for `AnimatePresence`.
  - Suggested shape: `React.isValidElement(children) ? React.cloneElement(children, { location }) : children`, typed for a
    `Switch` child. Alternatively, a render-prop/`location` handed to the `Switch` in `App.tsx:949`. Builder's choice, same
    effect.
  - Nothing new mounts in a non-present tree. The lazy route suspends in the **new**, present wrapper, where `PageLoader` animates in
    and out normally.
  - This covers eager→lazy, lazy→eager, lazy→lazy, and the same route with a new id: the key is the pathname, and each wrapper
    renders only its own pathname.
- **D2. No change to framer-motion, `PageLoader`, `mode="wait"` or the transition.** Out of scope.
  - Known residual: if an outgoing page itself mounts a new motion element during its own 150 ms exit (e.g. Dashboard flipping into
    its `PageLoader`, `dashboard/index.tsx:458`), the same stall can still occur. That needs a state change in exactly that window.
    Note it in a code comment, not in this fix.
- **D3. Optional, builder's call:** add `data-route={location.pathname}` on the wrapper for the test below. It is harmless in the
  DOM.

### 1.3 Test ruling (replaces "opacity ending at 1": jsdom does not run framer-motion's animations)

The planner's jsdom probe left every wrapper at opacity 0, including cases that cannot be broken, so opacity is not a usable
assertion in jest here. The real-browser check stays with the lead after deploy.
- **Required (structural, real framer-motion, no mock):** new `tests/unit/components/AnimatedRoutes.test.tsx`, jsdom project.
  - Setup: `Router` + `createMemoryHistory` at `/dashboard`. `AnimatedRoutes` around a `Switch` with an eager `/dashboard` route
    and a `React.lazy` `/channels/:id` route whose `Suspense` fallback is a motion element (or the real `PageLoader`).
  - Push `/channels/abc`.
  - Assert that, after the push, no wrapper renders a route other than its own key. The wrapper keyed `/dashboard` still shows the
    dashboard marker and contains neither the detail marker nor the fallback.
  - This fails on the current code (the exiting wrapper shows the fallback or detail) and passes with D1.
  - Add a lazy→lazy and a same-route-new-id case on the same rule.
- **If real framer-motion in jsdom proves unworkable** (e.g. the wrapper never re-renders), fall back to asserting that
  `AnimatedRoutes` hands its own `location` to its child: a spy child records the `location.pathname` it received per wrapper key.
  Report which one was used.
- No e2e or selector depends on "Details": grep of `tests/` and `src/` finds none (the "Details" hits are problem-detail strings).
  `channelsWidgetsColumn.test.tsx` does not match button text.

### 1.4 Button rename

- `src/views/channels/index.tsx:376-381`: label `Details` → **`Manage`**, same link.
- Icon: swap `DocumentTextIcon` for `Cog6ToothIcon` from the same `@heroicons/react/16/solid` set. It reads as "manage", and the row's
  other button keeps its icon. Drop `DocumentTextIcon` from the import if it becomes unused.
- The dashboard button (`dashboard/index.tsx:683`) already reads "Manage": no change.

### 1.5 Files, bar, branch

- Branch `fix/issue30-manage-blank-page` off `origin/main` **7c8a588**.
- Files: `src/components/AnimatedRoutes.tsx`, `src/views/channels/index.tsx`, new `tests/unit/components/AnimatedRoutes.test.tsx`,
  and `src/views/App.tsx` only if the builder takes the `Switch location` route in D1.
- No API, migration, ingress or CLAUDE.md change.
- Bar: full jest `--maxWorkers=2` + `NODE_OPTIONS=--max-old-space-size=2048`, 0 failed; lint 0 errors, no new warnings; tsc 0;
  `npm run build` 0 (webpack bundles the SPA). Heavy-verify slot via the lead. Stage named paths only.
- Live after deploy (lead):
  - hard reload → Dashboard → Manage shows the page;
  - hard reload on `/channels` → Manage shows it;
  - lazy→lazy (YouTube → API Transcriptions) and channel A → channel B are visible.

**Not verified by the planner:** no browser run. The 1.1 mechanism is read from the installed framer-motion source and matches the
#30 evidence, but it has not been watched happening. The Details-first prediction has not been tried. The jsdom probe was
inconclusive (one run in the lead's slot, scratchpad only).

## §0b Owner scope addition (2026-10-21, lead)

The owner's words: "this means user might think they are pending being processed when they haven't even been selected for processing
yet, we need to change this status name to something more appropriately named".

- **Display-only change.** In `src/components/video-processing-status.tsx`, the badge prints the raw `processingStatus`. For
  `pending`, show **"Not processed"** in a neutral colour (zinc, not yellow). `processing`, `completed` and `failed` keep their labels
  and colours.
- **Keep the stored value.** The DB/API value stays `pending`: no migration, no API or type rename, and no change to
  `isQueueableForProcessing`.
- If `src/components/content-library.tsx` renders the raw word "pending" for a YouTube video, give it the same label. That file
  already uses zinc.
- **Test:** a `pending` status renders "Not processed".

## §2 Rulings (planner)

**R1 (planner, 2026-10-21 18:0xZ): §0b label: one `pending` case is not "not processed".** Read-only at origin/main 7c8a588:
- `processingStatus = 'pending'` is set by:
  - a reset (`videoController.ts` ~500/539, `selectedForProcessing: false`): genuinely not processed;
  - a video that was **selected and is waiting on a shared transcript another job is producing** (`videoProcessor.ts:111-117`:
    `processingStatus 'pending'`, `processingStage = WAITING_CACHE_STAGE` = `'waiting_cache'`, `transcriptCacheService.ts:59`).
  - The sweep (`staleVideoSweep.ts:182`) and `failWaiter` (`transcriptCacheService.ts:380`) act on that waiting state.
- Labelling the waiting case "Not processed" would mislead the other way: it is in the pipeline.

So in `video-processing-status.tsx`:
- `pending` with `processingStage === 'waiting_cache'` → **"Queued"**, yellow (today's colour).
  - The component already destructures `processingStage`.
  - Import `WAITING_CACHE_STAGE` only if that file can take the import without pulling server code into the SPA bundle (it lives in
    `src/services/transcription/transcriptCacheService.ts`, a server module). Otherwise compare to the literal `'waiting_cache'`
    with a comment naming the constant. Expect the literal.
- Every other `pending` → **"Not processed"**, zinc (§0b as written).
- Test: both cases.
- `content-library.tsx` follows the same rule if it shows the raw word.
- DB/API value unchanged (§0b).
- "Queued" is the planner's wording for a state the owner did not discuss. The lead may swap the word after asking the owner; the
  rule stays.

## §3 Builder hand-off verified (planner, 2026-10-21 18:0xZ)

Builder head **bb4520a** on `fix/issue30-manage-blank-page` (one commit, to review-reviewer). Planner checks, read-only:
- 7c8a588 is an ancestor. 6 files, +238/−8: `AnimatedRoutes.tsx`, `video-processing-status.tsx`, `channels/index.tsx` and three
  test files. `App.tsx` and `content-library.tsx` untouched; no API, migration or ingress change.
- **D1:** `React.cloneElement(children, { location })` with the keyed location. The docblock states the mechanism and the D2
  residual.
- **D3:** `data-route` added.
- **Rename:** `Details` → `Manage`, `Cog6ToothIcon` replacing `DocumentTextIcon`.
- **R1 as ruled:** `pending` + `'waiting_cache'` reads "Queued" (yellow), using the literal with a comment; other `pending` reads
  "Not processed" (zinc). Side effect: any status outside completed/processing/failed/pending now gets zinc instead of yellow.
  Accepted, since the type has no other values.
- **Builder-reported, not rerun by the planner:**
  - bar: jest 2184 / 13 skipped / 0 failed, lint 0 / 1167, tsc 0, build 0;
  - the structural `AnimatedRoutes` test (real framer-motion) fails on the old code in all 3 cases.

**R2 (planner): `content-library.tsx` is out of #30. It is a follow-up candidate for the lead.**
- The builder found that it never prints "pending". Its badges read `item.status` (`content-library.tsx:530,622`).
- `/api/library` selects `processing_status` with no `status` alias (`libraryController.ts:80-93`), so on that path the badge is
  likely empty today.
- Planner checked the SQL and the reads. Not checked: every caller that feeds `content-library` (it also maps `upload.status` /
  `video.status`, `:108,125`), so "empty everywhere" is not established.
- Pre-existing and unrelated to the blank page. Whether to open an issue is the lead's call.

## §4 Review artifacts (recorded by the planner, 2026-10-21 18:05Z)

Reviewer artifacts committed docs-only as **d10aa22** on `fix/issue30-manage-blank-page`. Planner check: its parent is bb4520a,
5 files (+151), all under `docs/review/issue-30-p1/`. Code head stays **bb4520a**. The clearance verdict itself is the reviewer's
and lead's record; the planner saw only the builder's report of the artifact commit. Awaiting the lead's close and the owner's
deploy, then the §1.5 live checks, including the first-visit Details prediction (§1.1).

## §5 Lead close (2026-10-21)

Closed at code `bb4520a`. Reviewer artifacts are at `d10aa22`, and branch `fix/issue30-manage-blank-page` is not pushed.
- **Diff read:**
  - `AnimatedRoutes` pins each wrapper's child to its keyed location.
  - The badge reads "Not processed" (zinc) or "Queued" (yellow, `waiting_cache`), per R1. The stored value is unchanged.
  - The channels list button reads "Manage".
- **Lead's independent run** (throwaway worktree, `NODE_OPTIONS` 2048): lint **0 / 1167**, tsc **exit 0**, jest **127 suites passed / 1
  skipped, 2184 passed / 13 skipped / 0 failed**. This matches the reviewer.
- **Not verified yet:**
  - Live visibility in a real browser, including the planner's first-visit-Details prediction. Lead checks after deploy.
  - The outgoing-page-motion residual, which is documented and accepted.
- **Follow-up:** the Knowledge page badge is GitHub #31 (R2).

## §6 Deploy (2026-10-21, owner's word "deploy 30")

**Image:** `llmexpert.local/api-service:latest`, built from `bb4520a` in a throwaway worktree.
- On the node it is `sha256:b619a13b3c7d…`.
- Rollback tag `api-service:pre-issue30` = `sha256:ff187b2d10d6…`.
- Rolled out with `k3s-push-image.sh`; the new pod Running. No migration.

**Live checks** (owner's Chrome, signed in as gannhometech):
- Dashboard → Manage → `/channels/14213d40…` (Claude): the page is visible, and its `data-route` wrapper has computed opacity **1**.
  Badges: 42 "Not processed", 8 "completed ✓", no raw "pending".
- Hard load of `/channels`: all three buttons read **Manage**. Clicking the first one (first visit, Dr. Julia DiGangi) shows the
  page at opacity **1**. Badges: 10 "Not processed", 40 "completed ✓". The planner's first-visit-blank prediction did not reproduce
  on the fixed build.
- **Not observed:** a "Queued" badge. No video was in `waiting_cache` at the time; that label is covered only by the unit test.

**Docker hygiene:**
- Before: images 208.3 MB, build cache 2.12 GB (886.2 MB reclaimable).
- Removed the `llmexpert.local/*` tag, then ran builder/image/volume prune.
- After: images 0 B, build cache 1.234 GB still in use. **About 1.1 GB reclaimed.**
- Build worktree removed.

GitHub #30 is closed. Branch `fix/issue30-manage-blank-page` (`d10aa22`) is not pushed and not on `main`.
