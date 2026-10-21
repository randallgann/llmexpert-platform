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

## §1 Planner
