# Issue #28 — Query citations are unfiltered

GitHub: randallgann/llmexpert-platform#28. Source: pineywoodsweb agent friction log, confirmed live by the lead 2026-10-20.

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget`. **Branch:** `feat/issue28-citation-filter` off
`feat/issue8-stale-import-sweep` @ 7898c3e (stacked: #6 + #8 + #28 go out in one deploy, by the owner's choice 2026-10-20
to keep fixing before deploying).

**Problem.** A 4-item answer cited 18 of 18 videos, many with snippets `''`, `'The'`, `'Welcome'`. `v1QueryService.mapCitations`
(`src/services/v1/v1QueryService.ts:309`) passes every retrieved source through; MCP output inherits it.

**Intent.** A caller (human or agent) gets a handful of substantive citations that support the answer, not the whole
retrieval set. Citation locators from #13 (timestamps, URLs) are unchanged for the citations that survive.

**Fix shape (planner decides details):** drop citations whose snippet is empty or below a minimum length after header
stripping; relevance floor relative to the top score; best passage per source (dedupe by video/source); cap the count.
Constants named and tested. If the filter would leave zero citations while sources exist, keep the top one (planner to
confirm or rule otherwise).

**Scope:** `src/services/v1/v1QueryService.ts` citation mapping, the MCP tool result formatting that renders citations
(planner to name the file), their tests. Contract: lead updates `openapi/openapi-v1.yaml` description of `citations`
(filtered, capped) after close. Not chat-copilot, not the transcriptor, no change to retrieval itself (top-k, Qdrant
queries) — only what is reported back.

**Done when:** unit tests cover empty/short snippets, relevance floor, per-source dedupe, cap, zero-survivor fallback;
baseline bar 0 failing / 0 lint errors / no new warnings / tsc 0; live after deploy, the agent's example query returns a
few substantive citations.

**Verify slot:** one heavy verify at a time across the rig; ask the lead for the slot.
