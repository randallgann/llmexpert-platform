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
