# Issue #14 — dashboard: API collections as their own section (rag-widget only)

Packet lead → planner, 2026-10-19 14:40Z. GitHub issue randallgann/llmexpert-platform#14. Repo: rag-widget `main` @ `7dad2c1`.
Scope: **rag-widget/ only** (dashboard API + views + tests + SPA fallback + both ingress files). Not chat-copilot, not the
transcriptor, no change to the `/v1` controllers or `openapi/openapi-v1.yaml` (the lead owns the contract; nothing changes there).
Hard stops per CLAUDE.local.md. Host resource rule in force (one heavy verify at a time; ask the lead for the slot).

## 0. Intent (lead)

Owner, 2026-10-19: rows titled `Transcription 2026-10-17T…` (collections created by the keyed API tests, `channels.kind = 'collection'`,
migration 015 façade) show up in the dashboard channel list. **Owner decision: do not hide them; show them as separate things.**

Done when (from the issue):
- the dashboard channel list (`GET /api/channels`, `channelController.ts:93` `Channel.findAll`) returns only `kind = 'channel'` rows;
- a Collections view lists the signed-in user's `kind = 'collection'` rows: title, created, sources (count), ingest job status
  (`IngestJob` model), price paid / credited (the job's `price_usd` / `credited_usd` as the `/v1` job shape exposes them), query count
  (from the usage/token-transaction records the `/v1` query path writes — planner to confirm the source);
- unit tests on both queries (channel list excludes collections; collections list is per-user and kind-filtered);
- `/v1` lists unchanged (regression test or an existing test cited);
- new dashboard page rules (rag-widget/CLAUDE.md): `src/views/App.tsx` route, `src/app.ts:397` SPA fallback list, both ingress files
  (`kubernetes/ingress.yml`, `kubernetes/overlays/production/ingress-prod.yaml` — CRLF file, keep line endings).

Planner: baseline (lint, jest with `--maxWorkers=2`, slot from the lead), investigate the surfaces, then a short phase plan
(expect one phase, two at most: P1 API filter + collections endpoint + tests; P2 view + routing + ingress). Any choice that
changes what a collection *is* (model, migrations, Qdrant) is out of scope: escalate, don't improvise.
Deploy is an api-service image (dashboard is served by it) + applying the rendered Ingress object only; lead does it on the owner's word.

## 1. Baseline (planner, 2026-10-19 14:50Z)

Tree 7dad2c1 (= rag-widget `origin/main`; the P1 #13 branch tip is the same commit). Verify slot granted by the lead 14:35Z, one
run at a time, released 14:48Z.

| check | command | result |
|---|---|---|
| lint | `NODE_OPTIONS=--max-old-space-size=2048 npm run lint` | 0 errors / 1168 warnings, exit 0 |
| jest | `NODE_OPTIONS=--max-old-space-size=2048 npx jest --maxWorkers=2` | 117 passed / 1 skipped suites; 1851 passed / 13 skipped / 0 failed, exit 0 |

Bar for this issue: 0 lint errors, no new warnings over 1168, 0 failing tests, no new skips.

Note for the builder: the local `main` ref in the shared rag-widget checkout is stale at 0c4383b. Branch from `origin/main`
(7dad2c1) after a fetch, not from local `main`. Check `git branch --show-current` right before every commit (shared worktree).

## 2. Investigation (planner, read-only)

### 2.1 Where collections leak into the dashboard
- `GET /api/channels` → `dashboardRoutes.ts:23` → `channelController.getUserChannels` (`channelController.ts:93`):
  `Channel.findAll({ where: { userId } })`, no `kind` filter. Envelope `{ status: 'success', data: { channels: [...] } }`,
  each row = `channel.toJSON()` + `videoStats`. Consumers: `src/views/channels/index.tsx:120` (the YouTube page),
  `src/views/widgets/index.tsx:197` (channel picker), `src/views/channelOnboarding/index.tsx:283`.
- `dashboardController.getDashboardStats` (`dashboardController.ts:31-39`) counts and lists `Channel` rows for the home page
  with no `kind` filter either; `getUserChannels` / `getUserWidgets` in the same file (`:97`, `:132`) likewise. Not named in the
  packet's done-when → ruling R1 below.
- The sidebar lives in `src/components/DashboardLayout.tsx:48-58` (`navigationItems`), entry `{ href: '/channels', label: 'YouTube' }`.
- No existing test exercises `getUserChannels` (checked `tests/unit/api/controllers/channelController.test.ts` and
  `tests/integration/api/controllers/channelController.test.ts`). Both tests for this issue are new.

### 2.2 What a collection is (unchanged by this issue)
`channels.kind` (migration 015, `Channel.ts:181`), `'channel' | 'collection'`, default `'channel'`. A collection's Qdrant name
still comes only from the resolver; nothing here touches it. `/v1` already filters by kind: `v1ChannelController.listChannelsOfKind`
(`:47-64`), with the regression test `tests/integration/api/controllers/v1Api.test.ts:743`
("GET /v1/collections lists collections only; GET /v1/channels no longer lists them"). `/v1` is not edited; that test is the citation.

### 2.3 Data sources for the Collections view (per the done-when)
| field | source |
|---|---|
| title, created | `channels.name`, `channels.created_at` |
| sources (count) | `videos` rows by `channel_id` — same query `/v1` uses, `v1ChannelController.videoCountsByChannel(ids)` (`:33-44`, exported) |
| ingest job status | `IngestJob` (`ingest_jobs.channel_id = collection id`; `IngestJob.belongsTo(Channel)` exists, `IngestJob.ts:95`). Status values `expanding | queued | processing | completed | partial | failed`. A collection can have several jobs (`POST /v1/collections/{id}/sources` adds one per request): show the latest job's status plus `videosCompleted/videosAccepted`, and roll price/credited up across all jobs. |
| price paid / credited | `ingest_jobs.price_usd_micros` / `credited_usd_micros`, formatted exactly as `/v1` does: `microsToUsdString` in `src/api/controllers/v1/mappers.ts:71-74` (`price_usd` string + `_micros` number). Sum per collection. |
| query count | **Confirmed source, with a caveat.** Each collection query writes one `token_transactions` row: `v1QueryService.chargeFlatFee` (`v1QueryService.ts:261-279`) → `tokenTrackingService.debitUsd(..., description = \`v1 collection query ${channel.id}\`, ingestJobId = null, transactionType = 'consumption')`. The row has **no channel_id and no chat_session_id** (`debitUsd` takes neither). The only link is the description string, so the count is `COUNT(*) FROM token_transactions WHERE user_id = $owner AND transaction_type = 'consumption' AND ingest_job_id IS NULL AND description IN ('v1 collection query <id>', …) GROUP BY description`, exact match, never LIKE. Caveats recorded: (a) it counts *charged* queries — a query answered when the wallet could not cover the fee, or when `queryFee()` is 0, writes no row (`:280-284`); (b) the second row per query, the token capture `v1 query on channel <id>` (`:218-225`), is also description-keyed and only written when `actualTokens > 0`; do not count it (double count). Adding a `channel_id` column to `token_transactions` would be the clean fix and is a model + migration change: out of this packet's scope, noted for the lead. |

x402 payers' collections belong to shadow users (`user_kind = 'x402_payer'`) and never to a signed-in dashboard user, so the
Collections view shows keyed collections only. That is correct, not a gap.

## 3. Decisions and rulings requested

- **D1 (planner, decisive): one phase, one branch**, `feat/issue14-dashboard-collections` off `origin/main` 7dad2c1. The API and
  the view are each small, and one branch means one builder verify, one reviewer verify, one lead verify on a 16 GB host.
  Work items are ordered inside the phase (§4) so the builder can commit the API first.
- **R1 (lead to rule):** also add `kind: 'channel'` to the three unfiltered queries in `dashboardController.ts` (`:31`, `:36`, `:97`,
  `:132`) so the home-page "channels" count and lists match the owner's "separate things" intent. Default if no ruling: **yes**,
  same one-line filter, covered by the existing dashboard tests if any, else one assertion. Say no if you want the packet read
  literally (channel list only).
- **R2 (lead to rule):** the Knowledge page (`/knowledge`, ownership tree) and `/channels/:id` detail are **not** touched; a
  collection id opened at `/channels/:id` still renders the channel detail page. Default: leave as is, log as a follow-up if the owner
  wants collections in the tree.
- **R3 (lead, FYI):** the query count is "charged queries" per §2.3. If the owner wants every query counted, that needs the
  `token_transactions.channel_id` column (migration) → a separate issue.

## 4. Phase P1 (single phase) — builder

Branch `feat/issue14-dashboard-collections` off `origin/main` 7dad2c1. rag-widget only. No change under `src/api/controllers/v1/`,
`src/services/v1/`, `src/db/models/`, `database/`, or `openapi/`.

1. **Channel list filter.** `channelController.getUserChannels` (`:93`): `where: { userId: user.id, kind: 'channel' }`. Nothing else
   in the function changes; the envelope is unchanged for the three view consumers. With R1 yes: the same `kind: 'channel'` on the
   four `dashboardController.ts` queries.
2. **Collections endpoint.** `GET /api/collections` in `dashboardRoutes.ts` (next to `:23`, same `validateAuth0Token, requireAuth`),
   handler `getUserCollections` in a new `src/api/controllers/collectionController.ts` (dashboard controller, not `/v1`). Resolve the
   user exactly as `getUserChannels` does (`userService.getUserByAuth0Id`, 401/404). Then:
   - `Channel.findAll({ where: { userId: user.id, kind: 'collection' }, order: [['createdAt', 'DESC']] })`;
   - sources: `videoCountsByChannel(ids)` imported from `../v1/v1ChannelController` (or the same query inlined; builder's call,
     say which);
   - jobs: `IngestJob.findAll({ where: { channelId: ids }, order: [['createdAt', 'DESC']] })`, group in memory per collection:
     `latestJob` (status, videosAccepted, videosCompleted, videosFailed, createdAt) and sums of `priceUsdMicros` / `creditedUsdMicros`;
   - query count: the exact-match `token_transactions` query from §2.3 (`attributes: ['description', [fn('COUNT', col('id')), 'count']]`,
     `group: ['description']`, `raw: true`), mapped back by stripping the `v1 collection query ` prefix.
   - Envelope `{ status: 'success', data: { collections: [...] } }`, each:
     `{ id, title, createdAt, sourcesCount, ingest: { status, videosAccepted, videosCompleted, videosFailed, jobCount, updatedAt } | null,
        price_usd, price_usd_micros, credited_usd, credited_usd_micros, queryCount }` (money fields in the `/v1` spelling so the two
     surfaces agree; `microsToUsdString` from `../v1/mappers`).
   - Empty list → `collections: []`, 200.
3. **Tests (unit, new).**
   - `tests/unit/api/controllers/channelController.test.ts`: new `describe('getUserChannels')` — `Channel.findAll` is called with
     `where` containing `kind: 'channel'` and the user's id; a mocked collection row is not in the response. Same mock scaffold the file
     already has (`Channel.findAll` is already a mock, line 25).
   - `tests/unit/api/controllers/collectionController.test.ts`: per-user and kind-filtered `where`; counts, latest job and money sums
     map correctly for a collection with two jobs; a collection with no job → `ingest: null`, `queryCount: 0`; 401 without user.
   - With R1 yes: one assertion on `getDashboardStats`'s `Channel.count` where clause.
   - `/v1` regression: cite `v1Api.test.ts:743` (unchanged, must stay green); no `/v1` file is in the diff.
4. **View.** `src/views/collections/index.tsx`, lazy page following the lazy-loaded user pattern in rag-widget/CLAUDE.md
   (`authenticatedFetch`, `user: initialUser` fallback). Table: title, created, sources, ingest status (+ completed/accepted), price
   paid, credited, queries. Empty state: one line saying collections are created through the Transcription API. No detail page, no
   actions (delete/rename stay out: a collection's lifecycle is the API's).
5. **Routing (all three, per rag-widget/CLAUDE.md).** `src/views/App.tsx`: `const CollectionsPage = React.lazy(...)` at module scope
   (`:23-34` block) and an exact `/collections` route in the same shape as `/channels` (`:957-965`, with `ErrorBoundary` + Suspense).
   `src/app.ts:397`: add `'/collections', '/collections/*'` to the SPA list (file is CRLF, 655 CRs — keep them).
   `kubernetes/ingress.yml:51` and `kubernetes/overlays/production/ingress-prod.yaml:127`: a `/collections` Prefix path to
   `api-service:3001` beside `/channels`, before the catch-all `/`. The prod overlay is CRLF (406 CRs) — keep line endings
   (`grep -c $'\r'` before and after). Sidebar: `src/components/DashboardLayout.tsx:50`, add
   `{ href: '/collections', label: 'Collections', icon: <a heroicon> }` right after the YouTube item (not adminOnly).
6. **Verify (one slot, ask the lead first):** `npm run lint` then `npx jest --maxWorkers=2` with `NODE_OPTIONS=--max-old-space-size=2048`.
   Bar: §1. Also `npm run build` is not required for handoff (the lead's deploy builds the image); say if you ran it.
7. **Handoff note:** branch + head, the lint/jest numbers, which option you took for `videoCountsByChannel`, CR counts for the two CRLF
   files, and anything that contradicted this plan (stop and escalate rather than improvise on model/migration/Qdrant).

Deploy (lead, on the owner's word): api-service image + apply the rendered Ingress object (`kubectl diff` first); live checks:
`GET /api/channels` has no `Transcription 2026-10-17T…` rows; `/collections` lists them with status and money; `GET /v1/collections`
and `/v1/channels` unchanged.

## 5. Not verified by the planner
- Nothing was run beyond §1's two commands; no code was written.
- The jest numbers are from the current tree, not a fresh clone.
- `microsToUsdString` and `videoCountsByChannel` are exported (seen in grep); the builder confirms the import paths compile.
- No live check of what the dashboard shows today beyond the owner's report.

## 6. Lead rulings (2026-10-19 14:45Z)

- **R1: yes.** `kind: 'channel'` on the four `dashboardController.ts` queries (`:31`, `:36`, `:97`, `:132`) too; "separate things"
  means the home page's channel count and lists are channel-only as well. One assertion on `getDashboardStats`'s `Channel.count`.
- **R2: yes**, leave the Knowledge tree and `/channels/:id` untouched; follow-up if the owner wants collections there.
- **R3 noted.** The count is charged queries; label the column "Queries (charged)" in the view so the number is honest. A
  `token_transactions.channel_id` column is a separate issue if the owner wants every query counted.
- D1 accepted (one phase, one branch). Builder: ask for the verify slot before lint/jest.

## 7. P1 handed to review (planner record, 2026-10-19 14:55Z)

Builder report 14:46Z: rag-widget `feat/issue14-dashboard-collections` @ 3e4bec1; lint 0 / 1168; jest 1861 passed / 13 skipped /
0 failed; build 0. Handed to the reviewer.

**Erratum to §2.1 / §4.2 (planner).** `GET /api/channels` is `channelRoutes.ts:33` (`getAllChannels`, mounted at `/api/channels`
in `app.ts:346`); `dashboardRoutes.ts` is mounted at `/api/dashboard` (`app.ts:345`), so `dashboardRoutes.ts:23` is
`GET /api/dashboard/channels` (`dashboardController.getUserChannels`), a different endpoint. The plan's instruction to add the
collections route "next to dashboardRoutes.ts:23" would have produced `/api/dashboard/collections`. The builder's deviation, its
own `collectionRoutes.ts` mounted at `/api/collections` (`app.ts:347`), is the correct reading and is accepted.

Builder's other notes: ownership-fixture rows gained `kind: 'channel'` (so the fixture still matches the filtered queries);
with R1 the home page `videoCount` no longer includes collection videos (consistent with "separate things").

Verified by the planner (read-only on 3e4bec1): descends from 7dad2c1, one commit; no path under `src/api/controllers/v1/`,
`src/services/v1/`, `src/db/models/`, `database/` or `openapi/` in the diff; `kind: 'channel'` on all five dashboard queries
(`channelController.ts` + four in `dashboardController.ts`); query count is `Op.in` over exact `v1 collection query <id>` strings
with `transactionType: 'consumption'`, `ingestJobId: null`, grouped by description (§2.3 as written); `videoCountsByChannel` is
imported from `./v1/v1ChannelController`; CR counts `src/app.ts` 655 → 657 and `ingress-prod.yaml` 406 → 413, matching the lines
added. Not verified by the planner: the lint/jest/build numbers (builder's run; reviewer's and lead's runs follow, one at a time),
the rendered page, and `microsToUsdString`'s import path (`services/pricing/pricingService`, builder's choice; compiles per build 0).

**Reviewer (14:48Z):** cleared at 3e4bec1, no blocking findings, no implementation edited. Reviewer's run: `npx jest --ci --maxWorkers=2`
118 suites pass / 1 skipped, 1861 / 13 / 0, exit 0; plus three jsdom checks on the real Collections component (populated table,
failure-vs-empty with Retry, empty state naming the Transcription API), fixture kept only as `.txt` in the artifacts. Artifacts
committed docs-only by the builder at eb815d5 on top of 3e4bec1 (`docs/review/issue-14-p1/01-*`, four files), not pushed.
Planner verified eb815d5 descends from 3e4bec1 and touches only those four files. Code head for the lead's run and deploy: 3e4bec1;
branch tip: eb815d5.

## 8. P1 closed (lead, 2026-10-19 14:55Z)

rag-widget `feat/issue14-dashboard-collections`: code `3e4bec1` (15 files, +689/−13 over main `7dad2c1`), branch tip `eb815d5`
(reviewer artifacts, docs-only). Diff scope checked: nothing under `src/api/controllers/v1/`, `src/services/v1/`, `src/db/models/`,
`database/` or the openapi contract. CRLF preserved (`src/app.ts` 655 → 657 CRs, `ingress-prod.yaml` 406 → 413, the added lines
carry CRs). Builder: lint 0/1168, jest 1861/13/0, build 0. Reviewer (row `qitem-20261019144839-1861fa65`): same numbers plus three
jsdom page checks and an offline k3s render routing `/collections` to api-service. Lead's independent run (throwaway worktree at
`3e4bec1`, sequenced): lint **0 errors / 1168 warnings**, jest **118 suites / 1861 passed / 13 skipped / 0 failed**, build **exit 0**
(webpack, 3 pre-existing chunk-size warnings). Code read: channel list + four home-page queries filter `kind: 'channel'`;
`GET /api/collections` (own router, `validateAuth0Token, requireAuth`) is per-user and `kind: 'collection'`; charged-query count is an
exact description match. **Closed.** Not verified: live (the dashboard in a browser), the ingress apply.
Deploy = api-service image from `3e4bec1` (dashboard is served by it), rollback tag `api-service:pre-issue14`, then apply only the
rendered Ingress object (`kubectl diff` first); live checks: `GET /api/channels` has no `Transcription 2026-…` rows, `/collections`
lists them with status and money, `GET /v1/collections` and `/v1/channels` unchanged, owner browser smoke. Awaiting the owner's "deploy".

## 9. Deployed (lead, 2026-10-19 16:10Z, owner "deploy")

Image `llmexpert.local/api-service:latest` from a throwaway worktree at `3e4bec1` (linux/amd64), pushed with `k3s-push-image.sh`,
rolled; running `sha256:96db0acb…`. Rollback tag `api-service:pre-issue14` (= the prior `33468a0d…`, rag-widget `cb521fb`).
Ingress: rendered the production overlay, extracted the three Ingress objects, `kubectl diff` showed only the added `/collections`
Prefix → api-service:3001 on `rag-widget-ingress`; applied that file only (the other two unchanged).

| check | result |
|---|---|
| `GET /collections`, `/collections/x` at the edge | 200 text/html (SPA fallback + ingress route) |
| `GET /api/collections` unauthenticated | 401 JSON (route mounted, auth enforced) |
| `/v1/channels`, `/v1/collections` (throwaway key `issue14-live`, deactivated after, plaintext deleted) | 200, 2 channels / 13 collections = the DB's `kind` counts for the owner's user; unchanged shape |
| dashboard channel list has no `Transcription 2026-…` rows; `/collections` lists 13 with status and money | **owner browser smoke** (Auth0 session; not reachable from the rig) |
| api-service log since rollout | one pre-existing warn: v1 rate limiter failing open on a Redis "stream isn't writeable" at startup (documented B5 policy); no errors |

Docker env cleaned on the host after the deploy (owner's ask): the four local `llmexpert.local/*` images (all live on the node with
rollback tags), 11.6 GB build cache, 28 unattached anonymous volumes, and the unused base images; `docker system df` = 0 B.
Next builds re-pull bases. Throwaway worktree removed.

## 10. Owner smoke; R1 rename (lead, 2026-10-19 16:25Z)

Owner browser smoke: the channel list shows only YouTube channels — **pass**. The Collections page showed 3 rows, not 13: the
dashboard session is the owner's gmail user (`88707cd5…`, 3 collections from the T1–T3 keyed tests), while the 13 counted in §9
belong to the gannsystems user (`42e73aa9…`, the fixture user the keyed checks run as). Per-user filter working as designed.
**Owner decision: rename to "API Transcriptions", rename only.** R1 (builder, same branch): sidebar label, page heading/title and
empty-state wording say "API Transcriptions"; route `/collections`, `GET /api/collections` and the data shape unchanged; test
expectations updated where they assert the label. Then builder verify → reviewer → lead, redeploy on the owner's word.

**R1 built (planner record, 2026-10-19 16:30Z):** rag-widget `feat/issue14-dashboard-collections` @ 2ac8aab on eb815d5, handed to
the reviewer (qitem-20261019162551-b969c414f0931a29). Builder: lint 0 / 1168, jest 1861 / 13 / 0, build 0. Planner verified read-only:
one commit on eb815d5; three files only (`src/components/DashboardLayout.tsx`, `src/views/App.tsx`, `src/views/collections/index.tsx`,
14 insertions / 14 deletions); zero diff under `src/app.ts`, `src/api/` or `kubernetes/`; `href: '/collections'` unchanged, label
"Collections" → "API Transcriptions"; no test asserted the old label (builder). Rename-only as ruled. Numbers not re-run by the planner.

**R1 reviewer (16:26Z):** cleared at 2ac8aab, no blocking findings; text-only delta, so no heavy verify rerun and no reviewer slot
consumed (the P1 gates at 3e4bec1 stand for behaviour; the lint/jest/build numbers are the builder's). Artifact committed docs-only
by the builder at b5dc2e9 on 2ac8aab (`docs/review/issue-14-p1/02-rename-reviewer.md`), verified by the planner. Code head for the
lead's run and redeploy: 2ac8aab; branch tip: b5dc2e9.

## 11. R1 closed (lead, 2026-10-19 16:30Z)

rag-widget `feat/issue14-dashboard-collections` code `2ac8aab` (3 UI files, 14/14 lines, label/copy only; every changed line mentions
the label; route, API, data shape, ingress untouched), branch tip `b5dc2e9` (reviewer artifact, docs-only). Builder: 0/1168,
1861/13/0, build 0. Reviewer (row `qitem-20261019162620-a914f26b`): read-only clearance, proportionate for a strings diff. Lead's
independent full run (throwaway worktree at `2ac8aab`, sequenced): lint **0 / 1168**, jest **1861 / 13 / 0**, build **0**. **Closed.**
Redeploy = api-service image from `2ac8aab` (rollback tag `pre-issue14` stays as the pre-#14 image); live check: sidebar and page say
"API Transcriptions"; owner glance. Awaiting the owner's "deploy".

## 12. Rename deployed; #14 live-complete (lead, 2026-10-19 16:50Z, owner "deploy and docs branch push")

api-service image from a throwaway worktree at `2ac8aab`, pushed and rolled; running `sha256:81192654…`. No ingress change.
Rollback tag `api-service:pre-issue14` unchanged (pre-#14 image). Live: `/js/bundle.js` at the edge and inside the pod carry
`label:"API Transcriptions"` (the first edge probe, taken while the old pod was still terminating, showed the old label; the
re-probe after it was gone shows the new one). Owner smoke of the channel list already passed (§10); the rename is a glance.

Docker hygiene (new standing rule, CLAUDE.local.md "Docker hygiene"): one deploy from an empty Docker env left 1 image (208 MB)
and 22 build-cache entries (2.1 GB), base images re-pulled; after the cleanup step `docker system df` is 0 B again. The first
build after a full prune was slower (base-image pull); acceptable per the owner.

Pushed: platform docs `docs/t3-in-progress` → main `515c261` (this section after). rag-widget `feat/issue14-dashboard-collections`
@ `b5dc2e9` (code `2ac8aab`) **not pushed** (not asked).

Pushed 2026-10-19: rag-widget main `b5dc2e9`. **#14 closed.**
