# Issue #25 — Quote/transcribe responses: silent zero-accept, bare lines, no balance check, unexplained credits

GitHub: randallgann/llmexpert-platform#25. Source: pineywoodsweb agent friction log, confirmed live by the lead 2026-10-20.

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget`. **Branch:** `feat/issue25-quote-responses` off the closed
#26 tip (stack #6 → #8 → #28 → #24 → #26 → #25 → #27, one deploy; owner 2026-10-20).

**Intent.** An agent spending money through the API can tell, from the responses alone, what it is buying, from which
source, whether it can afford it, and why any money came back. Four gaps:

1. **Silent zero-accept (confirmed live).** `POST /v1/quote` with `channel_urls` [@SterlingSky, @GoogleSmallBusiness]
   returns 200, `videos_accepted 0`, `rejected []`. Every input source that yields no usable videos gets a `rejected`
   entry with a reason (`no_eligible_videos`, `channel_not_found`, `youtube_unavailable`, or what the resolver actually
   distinguishes — planner names the set). Whether an all-rejected quote stays 200 or becomes 422: planner proposes,
   keep backward-compatible unless there is a reason not to.
2. **Lines carry only youtubeId.** Each quote line gains `title`, `duration_seconds`, `source` (the input URL it came from)
   and `source_channel_title`, from data the resolver already has (no extra YouTube calls per line if avoidable).
3. **No balance check on quote.** For keyed callers the quote adds `wallet_usd` and `sufficient_funds`. Quote does not
   fail on insufficient funds (transcribe's 402 stays the enforcement point). x402 (keyless) callers: omit both fields.
4. **Credits without a reason.** The job response adds `credits: [{source_id, youtube_id, reason, usd}]` summing to
   `credited_usd`, from the existing refund/credit records (#19 made refunds final-failure only). If the data to build
   it is not stored today, planner says what is missing — escalate before adding a migration.

**Scope:** rag-widget `src/services/v1/v1IngestionService.ts`, `src/services/ingest/ingestJobService.ts`, the URL resolver
it calls, `src/api/controllers/v1/` write/usage controllers + `mappers.ts`, `src/db/models/IngestJob.ts` (read side),
`mcp-shim` quote/job formatting if it reshapes these bodies (planner checks; #28 found the shim forwards verbatim), + tests.
Lead updates `openapi/openapi-v1.yaml` after close. x402 middlewares only if the quote body is built there. Not
chat-copilot, not the transcriptor. Must not touch #27's filter fields (next on the stack).

**Done when:** tests for each of the four; the live repro (two channels with no eligible videos) returns two `rejected`
entries; baseline bar 0 failing / 0 lint errors / no new warnings / tsc 0; mcp-shim tests green if touched.

**Verify slot:** one heavy verify at a time across the rig; ask the lead for the slot.
