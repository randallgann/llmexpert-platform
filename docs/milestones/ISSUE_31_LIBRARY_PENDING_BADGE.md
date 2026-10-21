# Issue #31: Knowledge page badge still shows raw "pending" for unselected videos

GitHub: https://github.com/randallgann/llmexpert-platform/issues/31. Follows #30 (packet `ISSUE_30_MANAGE_BLANK_PAGE.md`, R1 and R2).
Owner approval (2026-10-21): "send 31 to the planner and we will deploy both at the same time".

## §0 Lead brief

**Repo / branch / base:**
- Repo: `/Users/rgann/source/llmexpert-platform/rag-widget`.
- Branch: `fix/issue31-library-pending-badge`, cut from `fix/issue30-manage-blank-page` at **`bb4520a`**, not `origin/main`.
- Why that base: the owner wants #30 and #31 in one deploy, and #31 reuses #30's label rule. The reviewer artifacts commit `d10aa22`
  may be the base instead if that's simpler; it is docs-only.

**Scope:** dashboard SPA only.
- `src/components/content-library.tsx` (badge at :530 and :622, `getStatusColor` at :216).
- `src/components/video-processing-status.tsx`, only to pull the label rule into a shared helper.
- Their tests.
- No API, DB, migration or ingress change.

**Owner intent:** a user must never read "pending" as "about to be processed" for a video nobody selected. Labels follow #30 R1:
- `pending` plus `processingStage` `waiting_cache` reads **"Queued"** (yellow).
- Any other `pending` YouTube video reads **"Not processed"** (zinc).
- `processing`, `completed` and `failed` keep their words.

**Open for the planner:**
1. Uploads: what statuses do uploads carry, and does upload "pending" mean genuinely in progress? Keep upload wording unless it has
   the same unselected meaning.
2. Does `/api/library` return `processing_stage`? If not, can "Queued" be shown on this page without an API change? If an API
   change would be needed, escalate to the lead. Don't widen scope.
3. Prefer one shared label helper used by both components over two copies.

**Done when:**
- The Knowledge page shows the labels above for YouTube items.
- Upload labels are correct per item 1.
- Tests cover the helper and the library badge.
- The bar holds: full jest `--maxWorkers=2` with 0 failed, lint 0 errors with no new warnings over 1167, tsc 0.
- Stage named paths only.

**Hard stops:** as in culture. No deploy and no push. The lead deploys #30 and #31 together on the owner's word.

## §1 Planner: investigation and escalation (2026-10-21, read-only at bb4520a)

**Status: escalated to the lead before any hand-off.** The packet's premise does not hold as written, and its open question 2 needs
an API change for "Queued". Both are lead or owner calls (§0: "escalate, don't widen scope").

### 1.1 What `/library` actually renders

- **The page is "Library", not "Knowledge".** `/library` is labelled **Library** in the nav, admin-only, studio surface
  (`DashboardLayout.tsx:57`). **Knowledge** is `/knowledge` (`:52`), and it shows only `channel.status` (`knowledge/index.tsx:263`),
  never a video status.
- **What `/library` feeds `ContentLibrary`:**
  - `uploads` from `UploadContext` (`/api/uploads`, camelCase);
  - `videos` = every row of `GET /api/library` (`library/index.tsx:50-56`).
- **What `GET /api/library` returns.** Raw `SELECT` rows from the `content_library` view (`libraryController.ts:80-93,116-121`,
  `QueryTypes.SELECT`, no aliasing), all in snake_case:
  - `processing_status`, `source_type`, `duration_seconds`, `folder_id`, `parent_id`, `user_id`, `created_at`, `updated_at`;
  - no `status`, no `url`, no `thumbnail_url`, and **no `processing_stage`** (view in `database/init.sql:372-401`).
- **So the YouTube badge is almost certainly empty, not "pending".** `ContentLibrary` maps `status: video.status`
  (`content-library.tsx:125`), which is `undefined` for these rows. The badge text `{item.status}` (`:530,622`) is then empty, and
  `getStatusColor(undefined)` gives zinc.
  - Not seen in a browser.
  - #31's "still renders raw 'pending'" came from #30 R2, where I wrote "likely empty". As far as the code shows, nobody has
    observed the raw word on this page.
- **Uploads (open question 1).**
  - The upload badge shows `upload.status`. That is the record lifecycle field (`Upload.ts:210-212`,
    `'active' | 'inactive' | 'pending'`, default `'active'`), not processing.
  - No code in `src/` sets an upload's `status` to `'pending'` (grep).
  - Upload processing state is `processingStatus`, which this badge never shows.
  - So uploads normally read "active". There is no unselected-"pending" problem there; keep them as they are.
- **Related defect, out of scope.** `/api/library` rows include the view's `source_type 'upload'` rows, and `library/index.tsx`
  passes them all as `videos`. `ContentLibrary` types every one as `'youtube'` (`content-library.tsx:119-131`). So each upload
  likely appears twice (once from `uploads`, once as a "youtube" item), and YouTube items lack url and thumbnail. Not verified in a
  browser.

### 1.2 Open question 2: "Queued" needs `processing_stage`, which `/api/library` does not return

Options:
- **A. SPA only (inside the packet's scope).**
  - `library/index.tsx` maps the API rows to the `ContentLibrary` shape (`processing_status`, `source_type`, and the rest).
  - YouTube badges use the shared helper.
  - With no stage available, every `pending` reads "Not processed". A video in the transient `waiting_cache` state (selected,
    waiting on a shared transcript, minutes at most) would be mislabelled, which is the hazard #30 R1 exists for.
- **B. A, plus one small API change, no migration.**
  - `libraryController.ts` adds `processing_stage` to its response with a `LEFT JOIN videos` on id (uploads get NULL). The view is
    untouched, so no `database/` change.
  - "Queued" then works exactly as on the channel page.
  - This adds an API file to the scope.
- **C. B, but by adding `processing_stage` to the `content_library` view.** Needs a migration plus `init.sql`. Not recommended:
  more surface for the same result.

**Planner recommendation: B.** One query change keeps the R1 rule honest on both pages. Within the SPA:
- **Shared helper (question 3, yes).**
  - New `src/utils/processingStatusLabel.ts` exporting `processingStatusLabel(status, stage) -> { label, color }`.
  - Used by `video-processing-status.tsx` (replacing #30's inline rule, same output) and by the library YouTube badge.
- **Upload badges unchanged.**
- **Mapping fix.** `library/index.tsx` (or the component) maps the rows to `processingStatus`/`processingStage` and sets `type`
  from `source_type`. Whether to also drop the duplicate upload rows (`source_type 'upload'`) and map `url`/thumbnail is a scope
  question for the lead.
  - Recommendation: drop the duplicate upload rows now. It is the same mapping line, and showing an upload as a YouTube item with a
    "Not processed" badge would be a new wrong label.
  - Leave url/thumbnail for a separate issue.

**Waiting on the lead:** A or B (or C); the duplicate-upload line; and whether to check `/library` in a browser first (admin-only)
to confirm the badge is empty today.


## §2 Lead ruling on the escalation (recorded by the planner, 2026-10-21 18:14Z)

- The premise error is acknowledged by the lead.
- Lead checked live: `/library` redirects to `/dashboard` for the owner's account (Studio-only surface), so no normal user sees that
  badge.
- **No A/B/C build.** The row is held. The lead recommends that the owner close #31 or move it to the backlog, with §1.1's two
  findings kept for when Studio returns:
  - the empty YouTube badge (snake_case `/api/library` rows vs `item.status`);
  - upload rows mapped as `youtube` and listed twice.
- **Owner's word on the label rule:** one shared rule, and "pending" wording should only mean *selected*. That matches #30 R1 as
  built: `waiting_cache` → "Queued", any other `pending` → "Not processed".
- The shared helper from §1.2 is not built here. It would only matter if the library badge comes back.

## §3 Closed (recorded by the planner, 2026-10-21 18:20Z)

The owner closed #31. GitHub #31 is closed as not planned, with the §1.1 findings kept. The planner closed the queue row
qitem-20261021181248-d084e75ad233ab1b as done, closure reason `no-follow-on`. No rag-widget branch was created.
