# Issue #24 — MCP auth failures use REST wording

GitHub: randallgann/llmexpert-platform#24. Source: pineywoodsweb agent friction log, confirmed live by the lead 2026-10-20.

## §0 Lead packet

**Repo:** `/Users/rgann/source/llmexpert-platform/rag-widget`. **Branch:** `feat/issue24-mcp-auth-wording` off the tip of
`feat/issue28-citation-filter` once #28 is closed (stack: #6 → #8 → #28 → #24 → #26 → #25 → #27, one deploy; owner 2026-10-20).

**Problem.** `tools/call get_usage` with `Authorization: Bearer ` (empty) returns HTTP 200 with result text
"/v1 request failed — HTTP 401 Unauthorized. Missing X-API-Key header." An MCP caller never sends X-API-Key (the shim
translates the Bearer into it, `mcp-shim/src/v1Client.ts:106`), so the message points at the wrong fix.

**Intent.** An MCP caller who gets auth wrong reads, in MCP terms, what to send: `Authorization: Bearer <LLMExpert API key>`
(or a `ct_` collection token). Missing, empty and wrong/revoked Bearer each give a clear `isError: true` tool result.

**Watch out — x402.** The paid MCP path lets a caller with no key pay per call (x402, live on Base mainnet). A missing
Bearer is NOT always an error: the planner must confirm which tools/requests are legitimately keyless and keep that path
byte-for-byte unchanged (402 payment-required flow included). Only reword where the request is unauthenticated and no
payment path applies, and rewrite upstream 401/403 details into Bearer terms.

**Scope:** `rag-widget/mcp-shim/src/` (likely `result.ts`, `mcpServer.ts`/`httpServer.ts` for the header check,
`v1Client.ts`) + mcp-shim tests. Not the /v1 API's own REST wording, not chat-copilot, not the transcriptor.

**Done when:** tests for empty, missing (non-x402) and wrong Bearer, an upstream 403 scope error, and an unchanged x402
402 flow; mcp-shim build/lint/tests green with no new warnings; live after deploy: the friction-log repro returns
MCP-worded guidance.

**Verify slot:** one heavy verify at a time across the rig; ask the lead for the slot.
