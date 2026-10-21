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
