# Issue #27 — Channel/playlist expansion fills the cap with Shorts and livestream placeholders

GitHub: randallgann/llmexpert-platform#27. Source: pineywoodsweb agent friction log, confirmed live by the lead 2026-10-20.

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget`. **Branch:** `feat/issue27-shorts-filter` off the closed #25
tip (last on the stack #6 → #8 → #28 → #24 → #26 → #25 → #27; then the lead merges `chore/registry-listing-0.2.1` @ 606ad4d
on top and the stack deploys once; owner 2026-10-20).

**Problem.** Newest-first expansion of a channel or playlist fills `max_videos_per_channel` with Shorts and livestream
placeholders, each billed at the 1-minute minimum and of little retrieval value (one agent job had 18 videos of 9–121 s).

**Owner ruling 2026-10-20:** Shorts are **excluded by default**. A caller opts back in with `exclude_shorts=false`.

**Intent / fix shape (planner decides details):** optional request fields `exclude_shorts` (default true) and
`min_duration_seconds` (default none), applied during expansion **before** the cap, so the cap counts eligible videos.
Excluded videos are listed in `rejected` with reasons `short` / `below_min_duration` (and a livestream/upcoming
placeholder reason if the resolver can tell — planner names it). Planner defines "Short" from what the resolver can
know without extra per-video YouTube calls (duration ≤ 60 s or ≤ 180 s, `/shorts/` URL, or a Shorts playlist); state
the rule and its known misses. Explicit single-video URLs are never filtered (the caller asked for that video).
Interacts with #25's per-source reasons (`no_eligible_videos` when everything was filtered) and with the x402 default
cap in `src/api/middlewares/x402Payment.ts:138-153` (filter must also apply on the x402 path, before its cap).

**Scope:** rag-widget `src/services/youtube/urlResolver.ts` / `channelService.ts` / `videoFetcher.ts` as needed,
`src/services/ingest/ingestJobService.ts`, `src/services/v1/v1IngestionService.ts`, `src/api/controllers/v1/v1CollectionController.ts`
(request parsing), `x402Payment.ts` only for passing the fields through, `mcp-shim` tool input schema for the two fields
(do not touch SERVER_VERSION or `registry/server.json`), + tests. Lead updates `openapi/openapi-v1.yaml` after close.
Not chat-copilot, not the transcriptor.

**Done when:** tests: default excludes Shorts before the cap; `exclude_shorts=false` keeps them; `min_duration_seconds`;
explicit video URL unfiltered; x402 path filtered; rejected reasons present; baseline bar 0 failing / 0 lint errors /
no new warnings / tsc 0; mcp-shim tests green. Live after deploy: a channel expansion returns no videos ≤ the Shorts
threshold unless asked.

**Verify slot:** one heavy verify at a time across the rig; ask the lead for the slot.

## 1. Baseline (planner, 2026-10-20 19:00Z; no run from this seat)

Base: the closed #25 tip (last on the stack). Root bar: the lead's run at #25's close; until then the latest recorded root numbers are
#28's (lint 0 / 1168, tsc 0, jest 1974 / 13 / 0), and the shim's are #24's builder run (lint 0 / 0, build 0, jest 72 / 0). Bar: 0 lint
errors, no new warnings, tsc 0, 0 failing, no new skips, in both packages.

## 2. Investigation (planner, read-only)

- **Why the cap fills with junk.** `resolveChannel` / `resolvePlaylist` (`src/services/youtube/urlResolver.ts:296-331`) first collect the
  newest `maxVideos` ids (`collectPlaylistIds`, `:255-294`, pages of 50) and only then classify them (`resolveVideos` → `classify`,
  `:165-181`). Private, `live`, `upcoming` and `too_long` videos are rejected **after** they have taken a cap slot, so a channel whose
  newest 25 uploads include placeholders and Shorts yields far fewer than 25 usable videos. Shorts are not recognised at all.
- **What the resolver knows without extra calls.** Per video, from the `videos.list` details it already fetches: privacy, live state
  (`liveBroadcastContent`: `live` / `upcoming` cover scheduled-stream placeholders, already rejected), and duration. The API has no
  "is a Short" flag. The undocumented per-channel playlists (`UULF…` long-form only, `UUSH…` Shorts) would identify Shorts exactly but are
  not part of the published API; not used.
- **Where the fields travel.** `v1CollectionController.sourceInput` (`:131-157`) copies body fields into the input; `validateInput`
  (`ingestJobService.ts:209-236`) checks them; `expandSources` (`:238-327`) passes options to the resolver; the x402 path reuses
  `sourceInput` and the same `quote()` (`x402Payment.ts:186-235`), and `quoteBodyHash` (`:171-182`) hashes every input key, so the new fields
  reach it with no x402 edit. `capX402Input` (`:139-154`) sets `max_videos_per_channel` 3 for keyless callers; with the filter inside the
  resolver, those 3 are 3 eligible videos. Explicit video URLs go through `resolveVideos` alone and must stay unfiltered.
  `v1IngestionService.addVideoSource` adds one explicit video: untouched. The shim declares the shared source fields once
  (`mcp-shim/src/tools.ts:85`, beside `max_videos_per_channel`).

## 3. Decisions (planner)

- **D1 The Shorts rule.** A video is `short` when its duration is **≤ 180 seconds** (`SHORTS_MAX_SECONDS = 180`, YouTube's Shorts length
  limit). Known misses, stated for the contract: every regular upload of 3 minutes or less is also excluded (a false positive the caller
  undoes with `exclude_shorts: false`); a Short is never missed by length. No per-video extra call.
- **D2 Request fields.** `exclude_shorts` (boolean, default `true`) and `min_duration_seconds` (integer 0 … `maxVideoSeconds`, default
  none). 400 problem on a wrong type or range (same style as `max_videos_per_channel`). `sourceInput` copies both; it drops
  `exclude_shorts: true` (the default) so an explicit `true` and an absent field hash alike for the x402 quote cache.
- **D3 Classification order** in `classify` for expanded videos: `private` → `live` / `upcoming` → `too_long` → `short` (when
  `excludeShorts`) → `below_min_duration` (when `duration < minDurationSeconds`). `RejectionReason` gains `short` and
  `below_min_duration`. Placeholders keep their existing `live` / `upcoming` reasons (no new placeholder reason needed).
- **D4 The cap counts eligible videos.** `resolveChannel` and `resolvePlaylist` alternate: list one page of ids, fetch and classify that
  page's details, keep accepted videos in order, and stop when `maxVideos` are accepted, the list ends, or `maxVideos × 4` ids (at most
  1000) have been scanned (`EXPANSION_SCAN_FACTOR = 4`, `EXPANSION_SCAN_MAX = 1000`), whichever comes first. Accepted videos past
  `maxVideos` on the last page are dropped silently, as today's newest-first truncation does. Every rejected video scanned is reported.
  YouTube cost stays bounded: at most 20 list pages plus 20 detail batches per source at the 200 cap. A failed page still throws
  `youtube_unavailable`, a 404 uploads list still means "no videos".
- **D5 Explicit videos are never filtered.** `resolveVideos` called for explicit ids gets no Shorts or minimum options; only expansion
  passes them.
- **D6 Interaction with #25.** A source whose scanned videos were all filtered contributes zero and gets #25's `no_eligible_videos`; its
  `short` / `below_min_duration` per-video entries count toward `videos_rejected` under #25's per-video rule.
- **D7 Shim schema.** Add `exclude_shorts: z.boolean().optional()` and `min_duration_seconds: z.number().int().min(0).max(14400).optional()`
  beside `max_videos_per_channel` (`tools.ts:85`), described in one sentence each; nothing else in the shim; `SERVER_VERSION` and
  `server.json` untouched.
- No ruling needed. Single phase.

## 4. Phase P1 — builder

Branch `feat/issue27-shorts-filter` off the closed #25 tip. Files: `src/services/youtube/urlResolver.ts`, `src/services/ingest/ingestJobService.ts`
(input type, `validateInput`, options passed to the resolver), `src/api/controllers/v1/v1CollectionController.ts` (`sourceInput`),
`mcp-shim/src/tools.ts`, and tests (`tests/unit/services/youtube/urlResolver.test.ts` or the resolver's existing test file,
`tests/unit/services/ingest/ingestJobService.test.ts`, the x402 transcribe test, the shim's tool-schema test). Not `channelService.ts` /
`videoFetcher.ts` (legacy dashboard paths), not `x402Payment.ts` (fields reach it through `sourceInput`), not `v1IngestionService.ts`.
1. D1–D7.
2. Tests:
   - a channel whose newest uploads are 10 Shorts then 5 long videos, `max_videos_per_channel 3` → the 3 newest long videos accepted,
     the Shorts rejected `short` (cap counts eligible videos, D4);
   - `exclude_shorts: false` → Shorts accepted and counted by the cap;
   - `min_duration_seconds 600` → shorter videos rejected `below_min_duration`; together with the default, a 90-second video is `short`
     (order D3);
   - an `upcoming` placeholder no longer takes a cap slot;
   - the scan stops at `maxVideos × 4` ids on a channel of only Shorts and reports them, with #25's `no_eligible_videos` source entry;
   - an explicit `/shorts/<id>` or a 30-second explicit video URL is accepted (D5);
   - x402 keyless transcribe of a channel mixing Shorts: 3 eligible videos priced; an explicit `exclude_shorts: true` and an absent field
     give the same quote hash (D2);
   - validation: `exclude_shorts: 'yes'` and `min_duration_seconds: -1` / `1.5` / above the cap → 400;
   - shim: the tool input schema accepts the two fields and rejects wrong types.
3. Verify (slot from the lead): root `npm run lint`, `npx tsc --noEmit`, `npx jest --maxWorkers=2`; `mcp-shim/` lint, build, jest;
   `NODE_OPTIONS=--max-old-space-size=2048`. Bar: §1.
4. Handoff: head, numbers for both packages, anything contradicting §2.

Contract (lead, after close): the two request fields with their defaults, the 180-second rule and its false positives, the two rejection
reasons, and that `max_videos_per_channel` now counts eligible videos. Live (lead): a channel expansion with defaults returns no video of
180 s or less; `exclude_shorts: false` brings them back.

## 5. Not verified by the planner
- Nothing run.
- The 180-second rule is YouTube's published Shorts length limit; the false-positive rate on real channels is not measured.
- Whether the live friction-log channel's placeholders are `upcoming` (already rejected) or zero-length VODs (then `short`) is not checked.

## 6. Builder finding on D4's scan limit; planner ruling R1 (2026-10-20 20:35Z)

**Finding (builder, correct):** §4.2's first example (10 Shorts then 5 long, `max_videos_per_channel 3` → 3 long accepted) cannot hold under
D4 as written: the scan limit is `3 × 4 = 12` ids, so only 2 long videos are reached. The example contradicted the constant; a planner error.
The consequence matters beyond the test: a keyless x402 transcribe is capped at 3 (`capX402Input`), so a channel whose newest 12 uploads are
all Shorts (common for channels posting daily Shorts) would return `no_eligible_videos` and nothing to buy.

**R1: the scan limit never goes below one full page.** `scanLimit = min(EXPANSION_SCAN_MAX, max(EXPANSION_SCAN_MIN, maxVideos ×
EXPANSION_SCAN_FACTOR))` with `EXPANSION_SCAN_MIN = 50` (one `playlistItems` page). A first page of 50 ids costs exactly what 12 cost: one
list call and one details batch. So at cap 3 the resolver scans up to 50 uploads, at cap 25 up to 100, and at cap 200 up to 800 (≤ 1000).
Tests: keep the plan's example (10 Shorts then 5 long, cap 3 → the 3 newest long accepted); the scan-limit case becomes "60 Shorts then long
videos at cap 3 → 50 scanned, 0 accepted, the 50 `short` rejections reported, `no_eligible_videos`"; and one case at a large cap where
`maxVideos × 4` governs. Contract/live note: a channel with no long video in its newest 50 uploads (cap ≤ 12) still yields
`no_eligible_videos` by design.

**Accepted:** the two existing resolver assertions D4 changes (page requests are now full pages of `min(50, scan limit left)`; the playlist
case accepts 60 eligible videos instead of 59 because filtering now happens before the cap). The builder names them in the handoff.

## 7. P1 handed to review; R2 (planner record, 2026-10-20 20:45Z)

Builder report 18:09Z: rag-widget `feat/issue27-shorts-filter` @ 2656467 (off the closed #25 tip e5f9d88, unpushed); root tsc 0, lint 0 / 1168,
full jest 2057 / 13 / 0 (+22); mcp-shim lint 0 / 0, build 0, jest 77 / 0 (+5). Three existing resolver/ingest assertions changed, as accepted
in R1. Verified by the planner (read-only): one commit; nine files, all in scope; no `SERVER_VERSION` change; constants `SHORTS_MAX_SECONDS
180`, `EXPANSION_SCAN_FACTOR 4`, `EXPANSION_SCAN_MIN 50`, `EXPANSION_SCAN_MAX 1000` with `scanLimit = min(MAX, max(MIN, cap × FACTOR))`
(R1); classification adds `short` then `below_min_duration` after `too_long` (D3); expansion passes `excludeShorts` / `minDurationSeconds`
to `resolveChannel` / `resolvePlaylist` only, and explicit ids go to `resolveVideos` without them (D5, `ingestJobService.ts:362`);
`validateInput` defaults `exclude_shorts` to true and range-checks `min_duration_seconds`; `sourceInput` drops `exclude_shorts: true` (D2);
the shim schema gains both fields (D7).

**R2 (lead ruling, recorded by the planner): fix the shim's `max_videos_per_channel` description now; agents read it.** The current text
says "Newest-first cap applied to each channel or playlist", which no longer says what is capped. New wording, in substance: "Newest-first cap
on eligible videos per channel or playlist (Shorts and videos below `min_duration_seconds` are skipped before the cap)." One string in
`mcp-shim/src/tools.ts`, plus a test assertion if one pins the description. Re-run shim jest and lint after. One commit on 2656467; the
reviewer reviews 2656467..tip.

**R2 done:** 7a95d11 on 2656467 changes only the `max_videos_per_channel` description in `mcp-shim/src/tools.ts` plus one shim test
(verified); builder: shim jest 78 / 78, lint 0 / 0. Reviewer reviews 2656467..7a95d11.

**R3 (lead ruling from the reviewer's finding, recorded by the planner, 2026-10-20 20:55Z):** the scan limit must bound **inspected playlist
entries**, which is what costs YouTube quota, not unique video ids. At 2656467 the loop runs `while (videos.length < maxVideos && seen.size <
scanLimit)` with `pageSize = min(50, scanLimit − seen.size)` (`urlResolver.ts:289-295`), where `seen` holds unique ids; a playlist that repeats
entries keeps paging past the limit, so quota is not bounded. My D4 said "`maxVideos × 4` ids … have been scanned" without distinguishing the
two; the build took the unique reading. Rule: keep an `inspected` counter that every playlist entry adds to (duplicates included) and stop
when it reaches `scanLimit`; dedupe separately through `seen`; each page requests `min(50, scanLimit − inspected)`, so the last page asks only
for the remainder (a limit of 80 makes requests of 50 then 30). The reviewer's fixture becomes a test (a playlist with repeated entries
stops at the limit of inspected entries, with the page sizes asserted). One commit on 7a95d11.

**R3 done (planner record, 2026-10-20 21:05Z):** 5b1bd6a on 7a95d11, `urlResolver.ts` and its test only (verified). An `inspected` counter, incremented
per playlist entry including duplicates, drives both the stop (`inspected < scanLimit`) and the page size (`min(50, scanLimit − inspected)`); a
page's items are cut to the remaining budget; the 404-means-empty check now keys on `inspected === 0`; dedupe stays on `seen`. The
reviewer's fixture is a test (150 entries mostly repeating one Short, cap 20 → limit 80 → page requests `[50, 30]`). Builder: the two touched
suites 191 / 191, eslint clean, full root jest 2058 / 13 / 0. Handed back to the reviewer (`qitem-20261020181219-346bb4f9`), which reviews
2656467..5b1bd6a.

**Reviewer (cleared at 5b1bd6a; recorded by the planner, 2026-10-20 21:10Z).** Artifacts committed docs-only by the builder at 07dbb83 on
5b1bd6a (six files: `01-*` the first review with its independent scan-budget fixture and output, `02-*` the R3 re-review), verified by the
planner. Re-review: lint 0 / 1168, tsc 0, resolver suite plus the reviewer's own fixture 75 / 0 (the fixture expects `[50, 30]`, passed at
5b1bd6a and failed at 7a95d11 with `[50, 50, 50]`); no remaining blocking findings. The reviewer's last full root run was at 7a95d11
(2057 / 13 / 0) and was not repeated at 5b1bd6a (focused re-review per the lead); the builder reports 2058 / 13 / 0 there; the lead's close
run is the full one. Shim unchanged since 7a95d11 (lint 0 / 0, build 0, jest 78 / 0). Reviewer's stated limits: the 180-second rule is a
heuristic that also excludes regular uploads of 3 minutes or less by default; the 50-entry floor can miss older eligible videos at small
caps; no live YouTube or quota check; no end-to-end x402 + resolver run (the x402 path shares parsing, quote and expansion by source).
Code head for the close: 5b1bd6a; branch tip: 07dbb83.

## 8. P1 closed + stack gate (lead, 2026-10-20)

Lead's independent run on rag-widget `release/stack-2026-10-20` @ 905b658 = #27 tip 07dbb83 (code head 5b1bd6a) +
`--no-ff` merge of `chore/registry-listing-0.2.1` 606ad4d (5 mcp-shim files, +9/-9; SERVER_VERSION 0.2.1 and #24's
authState threading both present). Root: `npm run lint` 0 errors / 1168 warnings (baseline), `tsc --noEmit` 0,
`jest --maxWorkers=2` 2058 passed / 13 skipped / 0 failed (119 suites passed, 1 skipped). mcp-shim: lint exit 0
(0/0), build 0, jest 8 suites / 78 passed / 0 failed. **#27 P1 closed at 5b1bd6a.** The release branch is the deploy
candidate for the whole stack: #6, #8, #28, #24, #26, #25, #27 + registry 0.2.1 (37 commits over main 0c4383b).

Contract notes: Shorts = duration ≤ 180 s, excluded by default (`exclude_shorts=false` opts in; also drops regular
uploads ≤ 3 min); `min_duration_seconds` optional; filters apply before the cap, so `max_videos_per_channel` counts
eligible videos; scan bounded by inspected entries, max(50, cap × 4) up to 1000, so small caps can miss eligible
videos older than the newest 50 uploads; explicit video URLs are never filtered; rejected reasons `short` /
`below_min_duration`. Live check after deploy: a channel expansion returns no video ≤ 180 s unless asked.

## Stack + TC1 deploy (lead, 2026-10-21, owner: "deploy both")

Built from rag-widget **e8351dc** (`feat/tc1-public-collections` = origin/main 905b658 + TC1; TC1 not yet on main) in a throwaway
worktree, `--platform linux/amd64`. Rollback tags on the node before anything moved: `api-service:pre-stack-1020` (sha256:86ed9ec6…),
`mcp-shim:pre-stack-1020` (sha256:1f50b403…). Live now: api-service sha256:4151c72e…, pod `api-service-5d6bf4676-cl24s`, init
`run-migrations` "Migrations complete." (schema_migrations max 019; `channels.visibility` all 35 'private'; `collection_query_events` 0
rows); mcp-shim sha256:b748fd1d…, serverInfo version **0.2.1**.

Live checks:
- #24: empty-Bearer `get_usage` and keyless `quote` return the Bearer wording (structuredContent keeps `upstream_detail`). ✔
- #25: quote on @SterlingSky + @GoogleSmallBusiness → 0 accepted, two source-level `rejected` entries (`no_videos`), `wallet_usd` +
  `sufficient_funds` present. ✔
- #27: quote on @claude, cap 10 → 10 accepted, all > 180 s, 39 `short` rejections. ✔
- #28: keyed `query_channel` on cc29b8c3 → one substantive citation with locator. ✔
- #26: `list_channels` shows both library channels `ready` before any reset; the answered query cleared cc29b8c3's `failed` itself
  (guarded clear-on-success). Owner-approved reset: `UPDATE channels SET kernel_status='created', kernel_error=NULL WHERE id IN
  (cc29b8c3…, a90b9e4b…) AND kernel_status='failed'` → UPDATE 1 (a90b9e4b; cc29b8c3 already cleared). Before: both
  `failed`/`fetch failed`. Three other `failed` rows (14213d40, 4176c787, bccd2676, the owner's second account) left as is.
- #8: "Stale video sweep started" at startup. Startup kernel sync completed with no new failures.
- #6: owner two-user dashboard smoke pending.
- TC1: not exercised live (no public collection yet); live check 3 (keyless caller IP) pending.

Finding during checks: a keyed `/v1/query` on a channel is token-metered at the gpt-4o ×5 multiplier — 5,585 tokens → 27,925 wallet
tokens = **$8.82** (owner's wallet 66.70 → 57.88). Pre-existing (Oct 4: 29,445 tokens), not from this deploy; belongs to #16 repricing.

Docker hygiene: before images 932.7 MB, volumes 405 MB, build cache 2.353 GB; after all 0 B (reclaimed ≈3.7 GB). Build worktree removed.
