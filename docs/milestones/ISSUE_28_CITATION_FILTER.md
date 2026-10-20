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

## 1. Baseline (planner, 2026-10-20 17:45Z; recorded numbers reused, no run from this seat)

Base: rag-widget `feat/issue8-stale-import-sweep` @ 7898c3e (local, unpushed; docs-only on the #8 code head d7a943a, which sits on #6).
Lead's independent run at d7a943a (ISSUE_8 §10): lint 0 / 1168, tsc 0, jest 1964 passed / 13 skipped / 0 failed. Bar: 0 lint errors,
no new warnings, tsc 0, 0 failing, no new skips.

## 2. Investigation (planner, read-only)

- **The mapper.** `v1QueryService.mapCitations` (`src/services/v1/v1QueryService.ts:309-420`) parses every retrieved source (structured
  fields, else the import header, R2/R8 from #13), strips the header from the snippet (`:347`), and **already dedupes by `source_id`
  keeping the highest score** (`:355-358`). Three gaps produce the reported 18-of-18 output:
  1. the dedupe picks the highest-scoring passage *before* looking at its text, so a source's surviving passage can be the one whose
     snippet is `''`, `'The'` or `'Welcome'`;
  2. nothing drops a source whose best passage is still empty or a fragment, and there is no relevance floor: chat-copilot retrieves
     transcripts at a fixed `minRelevance` of 0.3 (`chat-copilot/webapi/Agents/AgentMemoryPlugin.cs:219`), so every passage above 0.3 is
     reported;
  3. no cap, and the output order is Map insertion order (retrieval order), not score.
- **Score scale.** `relevanceScore` is Kernel Memory's cosine relevance, 0–1, ≥ 0.3 by construction on the agent path. Sources rebuilt
  from the persisted message default a missing score to 0 (`widgetService.ts:543`); a test fixture or an old message can carry no score.
- **The MCP side (the file the packet asked me to name).** `mcp-shim/src/tools.ts:379-400` (`query_collection`) and `:106` (`query_channel`)
  forward the `/v1` body; `mcp-shim/src/result.ts` returns the `/v1` JSON verbatim as the text block plus `structuredContent`. The shim
  never builds, reorders or truncates citations. **No shim change**: fixing `mapCitations` fixes both surfaces. Existing shim tests
  (`mcp-shim/tests/toolCalls.test.ts`) already assert the pass-through.
- **Test fixture.** `tests/unit/services/v1/v1QueryService.citations.test.ts:72-73` builds every source with `snippet: 'snip'`
  (4 characters). Under a minimum-length rule every existing case would collapse to the single-survivor fallback, so the fixture's
  default snippet must become substantive (§4.3).

## 3. Decisions (planner; constants exported from `v1QueryService.ts`, no env)

Applied in this order inside `mapCitations`, after parsing and **before** the Video lookup (fewer ids looked up):
- **D1 substantive snippet.** A passage is *substantive* when its header-stripped, trimmed snippet has at least
  `CITATION_MIN_SNIPPET_CHARS = 40` characters **and** at least `CITATION_MIN_SNIPPET_WORDS = 5` whitespace-separated words. 40/5
  drops `''`, `'The'`, `'Welcome'`, a title line or a stray caption fragment, and keeps any real sentence. Non-substantive passages
  are dropped before deduping.
- **D2 best passage per source.** Dedupe by `source_id` over substantive passages only, keeping the highest score (ties: first seen).
  This fixes gap 1: a source is represented by its best *readable* passage, not by a higher-scoring empty one.
- **D3 relevance floor relative to the top.** `top` = the highest score among the deduped passages. Keep passages with
  `score >= top * CITATION_RELATIVE_FLOOR`, `CITATION_RELATIVE_FLOOR = 0.8`. Reasoning: with cosine scores packed between 0.3 and
  roughly 0.6, an absolute floor would be either a no-op or would empty weak answers; 80 % of the best match keeps the passages that
  are about as relevant as the best one and drops the long tail that the 0.3 retrieval floor lets in. If no passage has a positive
  numeric score (persisted-message fallback, old data), the floor is skipped: there is nothing to rank by.
- **D4 order and cap.** Sort by score descending (missing score last, stable), then keep the first `CITATION_MAX = 5`.
- **D5 zero-survivor fallback (the packet's open question, confirmed).** If sources were retrieved but D1 leaves none, return exactly
  one citation: the highest-scoring passage overall (header-stripped; its snippet omitted if empty, as today), so an answer built from
  retrieved material always points at something. If no source parses at all, `[]` as today.
- **D6 locators unchanged.** Everything after the filter (Video lookup, cache start seconds, url with `&t=`, R4/R7) is untouched and
  runs on the survivors only.
- **D7 log line.** One `logger.debug` per answer: `v1 citations: <in> retrieved, <n> kept (<dropped snippet> short, <dropped floor>
  below floor, <dropped cap> over cap)`, ids only, no snippet text.
- No ruling needed. Single phase.

## 4. Phase P1 — builder

Branch `feat/issue28-citation-filter` off `feat/issue8-stale-import-sweep` @ 7898c3e (local; check `git branch --show-current` before
each commit). Files: `src/services/v1/v1QueryService.ts` (`mapCitations` and the exported constants) and
`tests/unit/services/v1/v1QueryService.citations.test.ts`. No shim, retrieval, chat-copilot, model, contract or view change.
1. D1–D7 as written. Keep the function's existing structure: add the filter between the parse loop and `videoIds`.
2. Fixture: change the default `snippet` at `:73` to a substantive sentence (≥ 40 chars, ≥ 5 words) so existing cases keep testing what
   they tested; keep every existing assertion passing (the #13 header cases already carry real bodies).
3. New tests, each on `mapCitations` through the file's `run()` helper:
   - empty, whitespace-only, `'The'`, `'Welcome'` and a 39-character snippet are dropped; a 40-character five-word one is kept;
   - a source whose highest-score passage is empty but whose second passage is substantive is cited with the second passage (D2);
   - scores 0.60, 0.50, 0.47, 0.40 → kept 0.60 and 0.50 (≥ 0.48), dropped 0.47 and 0.40 (D3);
   - all scores missing or 0 → no floor applied, cap still applies (D3);
   - eight substantive sources above the floor → exactly five, in descending score (D4);
   - every snippet short but sources exist → exactly one citation, the top-scoring one (D5); no sources → `[]`;
   - the Video lookup is called only with survivors' ids (D6);
   - a #13 locator case (header, `&t=`) still produces the same locator for a surviving citation.
4. Verify (slot from the lead): `npm run lint`, `npx tsc --noEmit`, `npx jest --maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`.
   Bar: §1.
5. Handoff note: head, numbers, anything contradicting §2.

Contract (lead, after close): `openapi/openapi-v1.yaml` `citations` description: "the most relevant supporting passages, at most
five, one per source, ordered by score; fragments are omitted". Deploy: with #6, #8 and the rest of the stack, one api-service image.
Live (lead): the agent's example query returns at most five citations, none with an empty or one-word snippet.

## 5. Not verified by the planner
- Nothing run; numbers are the lead's at d7a943a.
- The 0.8 relative floor and 40/5 snippet rule are judgement from the score scale and the reported fragments, not measured on the
  owner's collections; they are named constants so a live adjustment is one line.

## 6. Builder notes during the build; planner ruling (2026-10-20 18:00Z)

- The first `mapCitations` case (unknown ids left raw) used scores 0.9 / 0.8 / 0.4 and asserted all three; D3 drops 0.4 (< 0.72). The
  builder raised that input to 0.75; the case tests id mapping, not the floor. **Accepted.**
- The fixture's `'snip'` became a 55-character `SNIP` constant (§4.2). **Accepted.**
- The #13 locator cases with short bodies (`'revenue grew'`, `'text'`, `'low/high'`) now pass only through the D5 single-citation
  fallback. **Ruling:** give those cases substantive bodies (≥ 40 chars, ≥ 5 words) so they exercise the normal path they were written
  for, and keep D5 covered by its own dedicated test (§4.3). A locator test that passes only via the fallback would hide a regression
  in either.

## Stack deploy note (lead, 2026-10-20)

Owner 2026-10-20: rag-widget `chore/registry-listing-0.2.1` @ 606ad4d (mcp-shim 0.2.1: registry title/description, version
bump in server.json/SERVER_VERSION/package.json/lockfile; 5 files, 9+/9-) joins this deploy. It is off main 0c4383b and
merges clean onto the stack (checked against 7898c3e). The lead merges it onto the final stack tip (after #27) before the
lead's independent run. The MCP Registry republish of 0.2.1 is an outward publication: separate owner word, after deploy.

## 7. P1 handed to review (planner record, 2026-10-20 18:10Z)

Builder report 17:39Z: rag-widget `feat/issue28-citation-filter` @ 3447b6d (on 7898c3e, unpushed); tsc 0; lint 0 / 1168; jest 1974 /
13 / 0 (+10). §6 applied. Verified by the planner (read-only): one commit; two files only (`v1QueryService.ts` +54, its citations test);
constants exported as planned (40 / 5 / 0.8 / 5, `:107-110`); the filter sits between the parse loop and the Video lookup (`:374-404`):
substantive check before dedupe, best substantive passage per source, relative floor, sort descending, cap, single-citation fallback when
no passage is substantive, and a debug count line with no snippet text; the lookup uses survivors' ids only. One case still runs on the
fallback by design: "text that only looks like a header is left alone" (`citations.test.ts:295`) asserts that `Content: is king…` is not
stripped, which is decided by header parsing before the filter, so the fallback does not weaken it. **Accepted.** Numbers not re-run by
the planner.

**Reviewer:** cleared at 3447b6d (verdict and run in `docs/review/issue-28-p1/01-review-reviewer.md`). Artifacts committed docs-only by
the builder at ac731e4 on 3447b6d (two files), verified by the planner. Code head for the lead's run: 3447b6d; branch tip: ac731e4.

## 8. P1 closed (lead, 2026-10-20)

Lead's independent run at rag-widget 3447b6d (tree at ac731e4; 3447b6d..ac731e4 is the two review files only):
`npm run lint` 0 errors / 1168 warnings (baseline), `tsc --noEmit` 0, `jest --maxWorkers=2` 1974 passed / 13 skipped /
0 failed (118 suites passed, 1 skipped), +10 over 1964. Reviewer clearance at 3447b6d accepted. **#28 P1 closed at
3447b6d** (tip ac731e4), unpushed, undeployed; goes out with the stack. Contract note for the lead's openapi update:
citations are filtered (≥40 chars and ≥5 words, best per source, ≥0.8×top score, max 5), with one exception — when no
passage is substantive, the single top passage is returned even if short or empty (D5). Live check after deploy: the
agent's example query returns a few substantive citations.
