# Issue #32: Landing page presents the Transcription API and MCP server

GitHub: https://github.com/randallgann/llmexpert-platform/issues/32
Owner (2026-10-21): "update our landing page to reflect the new mcp server we have running, I don't think we are mentioning it on the
landing page at all". Scope picked in chat: **Full landing page (Recommended)**.

## §0 Lead brief

**Repo / branch / base:**
- Repo: `/Users/rgann/source/llmexpert-platform/rag-widget`.
- Branch: `feat/issue32-landing-page`, cut from **`bb4520a`** (`fix/issue30-manage-blank-page`).
- Why that base: #30 is being deployed from `bb4520a` but is not on `origin/main` yet. A branch from `origin/main` would un-ship #30 at
  the next deploy.

**Today:**
- `HomePage` is an inline component in `src/views/App.tsx:797`, mounted as `<GuestRoute exact path="/">` at :925.
- It is one card: the BrandLockup, the tagline "A SaaS service that enables YouTube content creators to add an AI-powered Q&A widget
  to their websites.", and a "Log In / Sign Up" button that goes to `/api/auth/login`.
- It says nothing about the API or MCP.

**Wanted:** a real landing page, guest-only as now, in the reskin's look: dark-first, `hero-glow`, the existing tokens, components
and BrandLockup.
1. **Hero:** what LLMExpert is now. Turn any YouTube video, channel or playlist into searchable, cited knowledge, for people (the
   widget) and for agents (the API and MCP). Log In / Sign Up stays the primary call to action.
2. **Three offerings:**
   - Q&A widget for creators.
   - Transcription API: `/v1`, API key, collections, cited query.
   - MCP server: `https://llmexpert.io/mcp`, streamable HTTP, Bearer API key, the tool list.
3. **MCP block:**
   - Endpoint plus a copy-paste client config (one generic `mcpServers` JSON).
   - A short "pay per call with USDC via x402, no account needed" line, for the tools that support it (transcribe, query_collection).
   - Copy button.
4. **Pricing:**
   - The live rate card: standard $0.01/min, whisper $0.03/min, 1-minute minimum per video, collection and channel query $0.02 flat.
   - Take the values from `src/services/pricing/pricingService.ts` constants, or import them. Don't hard-code a second copy if it
     can be avoided.
   - `quote` is free.
5. **Links:**
   - `/v1` docs or the OpenAPI spec, if one is publicly served. The planner checks what is publicly reachable and links only that.
   - The MCP Registry listing only if it is live; the planner verifies the name and version.
   - **Don't** claim Smithery, Glama or PulseMCP listings; they are not submitted.
   - **Don't** advertise public collections or Conference Talks; none is public yet.

**Facts must match the live product.** The planner verifies every claim against the code and the live `/mcp` before the builder
writes copy: tool names, auth header, prices, x402 tools. Prefer extracting the page into its own file, `src/views/landing/`, over
growing `App.tsx`. Keep `GuestRoute`. Also update `public/index.html` `<title>` and meta description if they describe only the
widget. No new route, so no ingress or SPA-fallback change.

**Done when:**
- The page renders for a logged-out visitor at phone width (16 px gutter, no horizontal scroll) and desktop, in light and dark.
- Login still works.
- Tests: the page renders the three offerings, the MCP URL and the prices from the pricing source; login button behaviour.
- The bar holds: full jest `--maxWorkers=2` with 0 failed, lint 0 errors with no new warnings over 1167, tsc 0, build.
- Stage named paths only.

**Hard stops:** as in culture. No deploy and no push. Copy is outward-facing, so the lead shows the owner the final text (or a
screenshot) before deploy.

## §1 Planner
