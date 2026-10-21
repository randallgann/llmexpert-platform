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

## §1 Planner: verification and escalation (2026-10-21 ~18:40Z)

**Status: escalated before any hand-off.** The packet targets the wrong codebase for what visitors see.

### 1.1 `llmexpert.io/` is not served by rag-widget's `HomePage`

- **Ingress.** The prod ingress (`kubernetes/overlays/production/ingress-prod.yaml:302-320`, inherited by the k3s overlay) sends the
  `/` catch-all to the **`frontend`** service (:3003), not to api-service. That image is built as `rag-widget-frontend:latest`
  (`scripts/production/prod-up.sh:342`) and renamed `llmexpert.local/frontend` in the k3s overlay.
- **Live (GET, 2026-10-21).** `https://llmexpert.io/` returns a Next.js page (`_next/static`) titled "llmexpert.io — AI Chat Widget
  for Your Website".
- **Its source.** `/Users/rgann/source/llmexpert-platform/electric-landing-page-template` (git `randallgann/electric-landing-page-template`,
  branch `master`, clean): Next.js `app/` with `page.tsx`, `docs/`, `changelog/`, `privacy/`, `terms/`, and `components/`
  (`hero.tsx`, `pricing.tsx`, `faq.tsx`, …). None of it mentions MCP, x402 or the Transcription API (grep).
- **`App.tsx`'s `HomePage`** (`GuestRoute exact path="/"`) is only reached on api-service's own `/`, i.e. local dev on :3001. In prod
  the ingress never routes `/` there.
  - A logged-out visitor on a dashboard path is sent to `getLandingPageUrl()` = `window.location.origin` (`urlUtils.ts:6-16`), i.e.
    the Next.js site.
  - So the packet's build (§0: `src/views/landing/` in rag-widget) would ship and **change nothing a visitor sees**.

**Options for the lead/owner:**
- **L1 (recommended).** Build the landing changes in **electric-landing-page-template**: new MCP/API sections, pricing additions, and
  docs links in its Next.js components.
  - That repo is outside the rig's packet scope today, so it needs the owner's word to add it.
  - Its deploy is the `frontend` image (build, import, rollout), the lead's on the owner's word.
  - It has its own toolchain: pnpm 10.28.2 pinned (commit fde4caf), Next.js; bar to be recorded before the first change.
  - Base is that repo's `master`, which is independent of #30/bb4520a.
- **L2.** Do as the packet says in rag-widget. Visible only in local dev; not recommended.
- **L3.** Both: L1 for visitors, plus a minimal `HomePage` refresh for dev parity. Not needed.

### 1.2 Verified facts for the copy (whichever repo)

- **MCP server, live `POST https://llmexpert.io/mcp`:**
  - Server: `initialize` returns `serverInfo {name: "llmexpert-mcp-shim", version: "0.2.2"}`, protocol `2025-06-18`.
  - Transport: stateless Streamable HTTP, JSON responses (`mcp-shim/` CLAUDE.md section). It rejects anything but
    `Content-Type: application/json`.
  - Auth: `Authorization: Bearer <API key>` (a `ct_` collection token also works for `get_status`/`get_transcript`; server
    instructions, mcp-shim CLAUDE.md).
- **13 live tools** (`tools/list`, keyless):
  - `query_channel`, `list_channels`, `list_sources`, `get_source`, `add_source`, `get_usage`;
  - `quote` (free), `transcribe` (charged), `create_collection` (free), `add_sources` (charged), `get_status` (free),
    `get_transcript` (free), `query_collection` (charged, $0.02 flat).
- **x402, keyless pay-per-call in USDC.** Only `transcribe` and `query_collection` are payable this way.
  - Live `/.well-known/x402` lists `POST /v1/transcribe` and `POST /v1/collections/{id}/query` on network `eip155:8453` (Base
    mainnet), asset USDC `0x8335…2913`.
  - Copy should say "USDC on Base". It should not print the pay-to address (public, but nothing to gain).
- **Prices.** Source of truth is `DEFAULT_PRICING` at `src/services/pricing/pricingService.ts` (rag-widget, #16): standard $0.01/min,
  Whisper $0.03/min, 1-minute minimum per video, every query (channel or collection) $0.02 flat, `quote` free.
  - The lead verified no `PRICE_*` env on the live Deployment (#16 §3).
  - Cached transcripts cost the same as fresh ones. Don't advertise a cache discount.
  - The packet's "import the constants" only works inside rag-widget. Under L1 the Next.js site cannot import them, so the copy
    states them, and a short comment there names `pricingService.ts` as the source.
- **Registry.** `registry.modelcontextprotocol.io` lists **`io.llmexpert/transcription` 0.2.0 and 0.2.1, both `active`** (0.2.1
  published 2026-10-20). The live server is 0.2.2, which is **not** published; publishing it is an owner word.
  - Linking the listing is fine: the server name is stable across versions.
  - Smithery, Glama and PulseMCP: not submitted. Don't claim them.
- **Public API docs: none to link.**
  - `GET /openapi.yaml` and `/openapi-v1.yaml` return 404 (edge). `/v1/openapi.yaml` returns 401 (auth).
  - `/docs/` is the Next.js widget documentation (getting started, embed code). It has no `/v1` or MCP content.
  - `/api-docs` returns the dashboard SPA shell (title "llmexpert.io — Dashboard"), not API docs.
  - So the page can link the MCP endpoint, `/.well-known/x402` and the registry listing, but no `/v1` reference. Publishing the
    OpenAPI spec or writing a docs page is a separate owner decision. The platform repo's `openapi/openapi-v1.yaml` is not served.
- **Not to advertise:** public collections and Conference Talks (§0). Free-tier allowances are TC1 code but only apply to public
  collections, so they are not advertised either.
- **Noticed, not verified.** The existing Next.js `components/pricing.tsx` shows widget plans at $49 and $149/month. Whether they
  match the dashboard's Stripe plans was not checked; flag it to the owner if the landing page is redone.

**Waiting on the lead:** L1/L2/L3. If L1: the owner's word to add `electric-landing-page-template` to the rig's scope, who builds
there, and its base/branch. Row held.


## §2 Lead ruling (recorded by the planner, 2026-10-21 18:33Z)

The lead confirmed §1.1 live: the ingress `/` goes to `frontend` (`llmexpert.local/frontend:latest`), and the live `/` is the Next.js
"AI Chat Widget for Your Website" page. No build. The lead is recommending **L1** (electric-landing-page-template, its own frontend
deploy) to the owner. The row qitem-20261021183046-d021c5be98d2f4a7 is parked as blocked on `owner-decision`, waking after 12h.
§1.2's verified facts stand for whichever repo is chosen; recheck prices, tools and registry versions if the build starts after a
later deploy.

## §0b Re-scope (lead, 2026-10-21, owner's word)

The planner's §1 finding is confirmed live:
- The `rag-widget-ingress` routes `/` on llmexpert.io and www to the `frontend` service (`llmexpert.local/frontend:latest`).
- The live `/` is the Next.js site from **electric-landing-page-template**, titled "AI Chat Widget for Your Website".

The owner chose **"Landing site repo (Recommended)"**, so §0's rag-widget target is replaced:
- **Repo:** `/Users/rgann/source/llmexpert-platform/electric-landing-page-template` (remote `randallgann/electric-landing-page-template`).
- **Branch:** `feat/issue32-api-mcp`, cut from `origin/master`.
- **rag-widget:** out of scope. `HomePage` in `App.tsx` stays as it is.
- **Content:** §0 items 1–5 and the fact rules stand, using the facts the planner verified in §1.2:
  - 13 live tools, shim 0.2.2, Bearer API key, x402 on transcribe and query_collection in USDC on Base, the prices.
  - The Registry lists `io.llmexpert/transcription` 0.2.0/0.2.1. Link it only as "MCP Registry" without pinning a version.
  - There are no public /v1 docs or OpenAPI, so link neither.
- **Done when:** that repo's own lint, typecheck, test and build bar, recorded before and after. It also renders at phone and
  desktop widths in light and dark, the existing widget demo and login links still work, and the `<title>` and meta description
  cover all three offerings.
- **Deploy:** a frontend image, on the owner's word after they see the copy or a screenshot. The lead checks the build-time
  `NEXT_PUBLIC_*` args (commit fde4caf bakes the demo widget values at build).

## §1.3 Plan for electric-landing-page-template (planner, after §0b)

Read-only at `origin/master` **fde4caf** (fetched 2026-10-21, equal to local `master`, tree clean). Next 16.0.10, React 19.2.0,
static export (`next.config.mjs`: `output: 'export'`, `trailingSlash`, `images.unoptimized`).

**Toolchain and bar (record BEFORE the first change, then after)**
- pnpm **10.28.2** (Dockerfile pins it via corepack); `node_modules` is absent locally, so the first step is
  `corepack pnpm@10.28.2 install --frozen-lockfile`.
- Scripts: `pnpm lint` (`eslint .`), `pnpm build` (`next build` → `out/`). There is **no test runner and no typecheck script**, and
  `next.config.mjs` has `typescript.ignoreBuildErrors: true`, so the build does not typecheck. Bar:
  - `pnpm exec tsc --noEmit`: record the baseline count; no new errors.
  - `pnpm lint`: record the baseline. `eslint` is not in `package.json` and there is no eslint config file, so it may not run at all.
    If so, record "lint does not run (pre-existing)" and don't fix it here.
  - `pnpm build`: must pass.
- `pnpm build` is a heavy verify: ask the lead for the slot (the rig's rule), with `NODE_OPTIONS=--max-old-space-size=2048`.
- **R1 (ruling): no test framework is added for this issue.** The repo has none, and adding one is out of scope. In its place:
  - a fact check on the built HTML. After `pnpm build`, grep `out/index.html` for: `https://llmexpert.io/mcp`, `Authorization:
    Bearer`, `$0.01`, `$0.03`, `$0.02`, `transcribe`, `query_collection`, `x402`, `USDC`, `Base`, and the title. Record the output
    in the hand-off.
  - screenshots at phone width (≤390 px) and desktop, light and dark, of `pnpm dev` or the built `out/` served locally. These are
    for the owner's copy review, via the lead.

**Where the copy lives**
- `app/page.tsx` composes the sections.
- `app/layout.tsx:17-40`: `metadata` title, description, openGraph and twitter.
- `components/hero.tsx`, `components/navbar.tsx` (nav links; login via `useConfig().loginUrl`, `hooks/use-config.ts`),
  `components/pricing.tsx` (plans at :10-40), `components/faq.tsx`, `components/footer.tsx`.

**Build-time args (for the lead's deploy check)**
- `NEXT_PUBLIC_*` used in source:
  - `NEXT_PUBLIC_DEMO_WIDGET_{FREECODECAMP,CRASHCOURSE,3BLUE1BROWN,LEX_FRIDMAN}`: Dockerfile ARG/ENV, baked at build (fde4caf);
  - `NEXT_PUBLIC_API_URL` (`use-config.ts`, server-side fallback only; the browser path uses `window.location.origin + '/api'`);
  - `NEXT_PUBLIC_WALKTHROUGH_VIDEO_ID`.
  The last two are **not** Dockerfile ARGs; that is unchanged by this issue.
- This issue adds **no** new `NEXT_PUBLIC_*`: every fact is static copy.
- Runtime env (`API_URL`, `CORS_ORIGIN`, `CLOUD_FUNCTION_URL`) only feeds nginx (`docker-entrypoint.sh`).

**Decisions**
- **D1 Hero** (`hero.tsx`).
  - Headline and subcopy: turn YouTube videos, channels and playlists into searchable, cited knowledge, for your visitors (the
    widget) and for AI agents (the Transcription API and MCP server).
  - The existing primary CTA (login/sign-up via `useConfig`) and the demo flow stay as they are.
  - A secondary link scrolls to `#developers`.
- **D2 New section `components/developers.tsx`** (id `developers`), placed after `HowItWorks`. It covers:
  - three offering cards: the Q&A widget, the Transcription API (`/v1`, API key, collections, cited answers), and the MCP server;
  - an MCP block: the endpoint `https://llmexpert.io/mcp` (Streamable HTTP; auth `Authorization: Bearer <API key>`) and a
    copy-paste config with a copy button:
    `{"mcpServers":{"llmexpert":{"type":"http","url":"https://llmexpert.io/mcp","headers":{"Authorization":"Bearer YOUR_API_KEY"}}}}`;
  - "Get an API key in your dashboard under Account → Developer API keys". This is where it lives today:
    `rag-widget/src/views/settings/account.tsx:478`;
  - the tool list (13), grouped:
    - Transcribe and collections: `quote` (free), `transcribe`, `create_collection` (free), `add_sources`, `get_status`,
      `get_transcript`, `query_collection`.
    - Channels: `query_channel`, `list_channels`, `list_sources`, `get_source`, `add_source`.
    - Account: `get_usage`.
  - one x402 line: "No account? `transcribe` and `query_collection` can be paid per call in USDC on Base via x402." Do not print
    the pay-to address;
  - a link "Listed in the MCP Registry", to the registry's search for `io.llmexpert/transcription`, with no version pinned (§0b).
    No Smithery, Glama or PulseMCP. No link to /v1 docs or OpenAPI (none public).
- **D3 Pricing** (`pricing.tsx`). Add a "Transcription API & MCP: pay as you go" block next to or below the plans:
  - standard transcription $0.01/min, Whisper $0.03/min, 1-minute minimum per video;
  - each query $0.02 flat (channel or collection);
  - `quote` free.
  - A comment names `rag-widget/src/services/pricing/pricingService.ts` `DEFAULT_PRICING` as the source.
  - The $49 / $149 plans are **untouched** (not verified against Stripe; §1.2 flag for the owner).
- **D4 Nav** (`navbar.tsx`): add a "Developers" link to `#developers` (desktop and mobile lists).
- **D5 Metadata** (`layout.tsx`): title and description cover all three offerings, e.g. title "llmexpert.io — AI widget,
  Transcription API and MCP server for YouTube knowledge"; the same in openGraph and twitter. The OG image is unchanged (no
  regeneration).
- **D6 Not advertised:** public collections, Conference Talks, free allowances, cache discounts, other directories, any
  version number.
- **Style:** use the repo's own components (`components/ui/*`, `framer-motion` with `useReducedMotion` as `pricing.tsx` does) and its
  theme tokens. Phone width: 16 px gutter, no horizontal scroll (`page.tsx` already has `overflow-x-hidden`; the config `<pre>`
  must scroll inside itself).

**Files** (expected): `components/hero.tsx`, `components/developers.tsx` (new), `app/page.tsx`, `components/pricing.tsx`,
`components/navbar.tsx`, `app/layout.tsx`. Nothing in rag-widget. No Dockerfile, nginx or `public/` change (unless a static icon is
needed; say so).

**Branch:** `feat/issue32-api-mcp` off `origin/master` fde4caf. Stage named paths only. No push, no deploy. The lead shows the owner
the screenshots before any frontend image build.

**Not verified by the planner:** whether `pnpm lint` runs at all; the tsc baseline; the $49/$149 plans versus Stripe; the exact
registry search URL format (the builder picks the link `registry.modelcontextprotocol.io` serves for a server name and checks it
returns the listing).

## §0c Owner decision: subscription plans (lead, 2026-10-21)

On whether the existing $49/$149 widget plans stay, the owner said: "those prices should come off for now".
- Remove every $49/$149 plan mention: pricing cards, tables, FAQ lines, and metadata or JSON-LD offers if present.
- Remove the plan-selection or checkout buttons tied to them.
- Their call to action becomes Log In / Sign Up.
- The usage prices from §0 item 4 are now the only prices on the page.
- Don't delete Stripe code or config beyond what the page renders.

## §1.4 Rulings after §0c (planner, 2026-10-21 18:3xZ)

**R2: where §0c lands in the repo** (read-only at fde4caf; grep for `$49`, `$149`, `planKey`, `checkout`, `/month`, `Pricing`,
`ld+json`):
- `components/pricing.tsx:8-40,44-50,112`: the two plan cards, `handleCTA` (`?intent=checkout&plan=…`) and its buttons.
  - Remove the cards and the checkout handler.
  - The section keeps id `pricing` and becomes the D3 pay-as-you-go block, plus one Log In / Sign Up CTA via `useConfig().loginUrl`
    (as `navbar.tsx:32-33` does).
  - The "legacy-plans" link to `#faq-token-plans` (`faq.tsx:7`) goes with the cards.
- `components/faq.tsx`:
  - `:43-45` "What happens when I hit my plan's conversation limit?" is a plan line: remove it.
  - `:53-56` "Looking for usage-based pricing?" (id `faq-token-plans`) points at plans and billing settings: **replace** it with
    one usage-pricing answer that states the §1.3 D3 prices and that `quote` is free (same id is fine).
  - Delete the `TOKEN_PLANS_ANCHOR_ID` constant only if nothing else uses it.
- `components/navbar.tsx:12` and `components/footer.tsx:7` keep the "Pricing" → `#pricing` link (the section stays).
  `app/docs/page.tsx:148` also links `/#pricing`, which still resolves.
- Metadata and JSON-LD: there is no `ld+json` and no offers anywhere (grep), and `app/layout.tsx` metadata has no prices. Nothing
  to remove; D5 still applies.
- **Fact grep (R1) adds:** `out/` must contain no `$49`, `$149`, `/month` or `intent=checkout`.
  - Check the whole `out/` tree with `grep -rE`, not just `index.html`, excluding `out/docs/` and `out/terms/` (see R3).
  - Report any hit.
- No Stripe code exists in this repo beyond that link (grep). Nothing else to touch.

**R3: the `/docs` and `/terms` pages are outside §0c's "landing page"; flagged to the lead, not built.**
- `app/docs/page.tsx` still says "choose a plan" (`:14`).
- It also has a "Plans" section naming Free / Pro / Business (`:138-166`), and claims "Pro and Business plan users get API access"
  (`:66`), which is false for today's /v1 (any account with an API key).
- `app/terms/page.tsx:78-90` covers paid subscriptions: that is legal text, left alone.
- Whether `/docs` changes in this issue is the lead's or owner's call. Until a ruling, the builder leaves `app/docs` and `app/terms`
  untouched.

## §1.5 Rulings on the builder's questions and the lead's R3 call (planner, 2026-10-21 18:4xZ)

- **R3 (lead's call, recorded): `/docs` changes in #32. `/terms` is untouched** (the lead flags it to the owner as a separate legal
  item). In `app/docs/page.tsx`:
  - Remove the "choose a plan" step text (`:14`) and the "Plans" section (`:138-150`: Free / Starter / Pro / Business tiers and the
    "See full pricing details" link). If a pricing pointer is wanted, one sentence with the §1.2 usage prices and a `/#pricing` link
    is fine.
  - Replace the "API access" feature (`:64-67`) with: any account can create an API key in **Settings → Developer API keys** and use
    the Transcription API or the MCP server at `https://llmexpert.io/mcp`; or, without an account, pay per call in USDC on Base via
    x402 (`transcribe` and `query_collection` only). Facts from §1.2 only.
  - Run the fact grep over `out/docs/` too. Only `out/terms/` stays excluded.
- **Correction to §1.3 D2:** the dashboard path is **Settings → Developer API keys**:
  - sidebar label "Settings" → `/settings/account` (`rag-widget DashboardLayout.tsx:60`);
  - section heading "Developer API keys" (`settings/account.tsx:474`).
  It is not "Account → …". Use the same words on the landing page and in `/docs`.
- **R4 (builder Q1): keep the frozen h1.** "Turn your YouTube channel into an AI knowledge base" is a TRUST-02 / D-05 frozen string
  (`hero.tsx:60-61`, a9109b0), and it still fits.
  - The people-plus-agents line (widget, Transcription API, MCP) goes in the subcopy, with the `#developers` link.
  - This narrows D1: the headline is not changed.
- **R5 (builder Q2): dark only.** The site has no light theme (`layout.tsx:65,74` force `dark`; one palette in `globals.css`).
  - Screenshots: dark at phone and desktop width, with a note that light mode does not exist.
  - Do not add a light theme. This replaces "light and dark" in §0b and R1.
- **R6 (builder's note): accepted.** Reword the pricing subline "No hidden fees. Cancel anytime." for pay-as-you-go, e.g. "Pay
  only for what you use. Get a free quote before you transcribe." Wording within the §1.2 facts.

## §1.6 Builder hand-off verified (planner, 2026-10-21 19:2xZ)

Builder head **7090828** on `feat/issue32-api-mcp` (electric-landing-page-template; one commit off fde4caf, not pushed; to
review-reviewer). Planner checks, read-only on the commit:
- **Scope:** fde4caf is an ancestor. 8 files, +277/−137: `app/docs/page.tsx`, `app/layout.tsx`, `app/page.tsx`,
  `components/{developers (new), faq, hero, navbar, pricing}.tsx`. No Dockerfile, nginx or `public/` change; `app/terms` untouched.
- **`developers.tsx` facts:**
  - the MCP URL, `Bearer YOUR_API_KEY` config, and "Settings → Developer API keys";
  - all 13 tool names present;
  - x402 "USDC on Base" for `transcribe`/`query_collection` only;
  - no Smithery, Glama, PulseMCP, Talks, public collections or version string (grep).
- **Prices:** `pricing.tsx` has $0.01 / $0.03 per minute, $0.02 per query, the 1-minute minimum and the free quote. No
  `$49`/`$149`/`/month`/`intent=checkout` in `app/` or `components/` outside `app/terms` (git grep).
- **Metadata:** the title covers all three offerings.
- **Registry link** `https://registry.modelcontextprotocol.io/?q=io.llmexpert%2Ftranscription` returns 200. Whether its page
  actually shows the listing was not checked (it is a client-side page).
- **Builder-reported, not rerun by the planner:** tsc 1 → 1 (pre-existing), lint does not run (pre-existing), build 0, and the
  `out/` fact grep passes.

**R7 (builder flag 1): accepted.** Removing "Paid plan customers receive priority email support." from `/docs` follows §0c (a paid-plan
mention).

**R8 (builder flag 2): `/changelog` stays untouched.**
- "Four pricing tiers: Free, Starter, Pro, and Business" (`app/changelog/page.tsx:20`) is a dated historical entry with no prices
  in it.
- Rewriting history is not what §0c asked.
- Flagged to the lead with `/terms` as an owner item. If the owner wants it gone, it is a one-line follow-up.

## §9 Lead close (2026-10-21)

Closed at electric-landing-page-template **`7090828`** on branch `feat/issue32-api-mcp`, which is not pushed. The reviewer cleared
it; its report is under `docs/review/issue-32-p1/`.

**Lead's independent run** (throwaway worktree, real `pnpm@10.28.2 install --frozen-lockfile`, NODE_OPTIONS 2048):
- tsc: the 1 pre-existing error (`final-cta.tsx:25`), the same as the baseline.
- `pnpm build`: exit 0, static export.
- `out/`: no `$49`, `$149`, `/month` or `intent=checkout` anywhere. `index.html` contains `llmexpert.io/mcp` and the prices
  $0.01, $0.02 and $0.03.
- An earlier attempt with a symlinked `node_modules` failed in Turbopack ("Symlink node_modules is invalid"). That was the
  instrument, not the code.

**Owner reviewed the copy** in chat. "Free during early access" stays (owner: "yes free during early access is still true").
`/terms` and the `/changelog` history line are left for later.

**Not verified:**
- That the MCP Registry link renders the listing. It returns 200 per the planner; the reviewer's lookup timed out.
- The live demo widgets after deploy, which depend on the build-time `NEXT_PUBLIC_DEMO_WIDGET_*` values.

## §1.7 Review artifacts (recorded by the planner, 2026-10-21 19:29Z)

Reviewer artifacts committed docs-only as **7f48989** on `feat/issue32-api-mcp` (electric-landing-page-template). Planner check:
parent 7090828, 13 files (+214), all under `docs/review/issue-32-p1/`: 5 text files plus 8 screenshots (phone and desktop of hero,
developers, pricing, docs). Code head stays **7090828**. The repo-root `docs/` is outside `app/`, so it is not in the static export.
The clearance verdict is the reviewer's and lead's record. Next: the lead shows the owner the screenshots (including the kept h1,
R4) before any frontend image build.

## §10 Deploy (2026-10-21, owner's word "deploy #32")

**Image:** `llmexpert.local/frontend:latest`, built from electric-landing-page-template `7090828` in a throwaway worktree.
- On the node it is `sha256:e3325ed038f5…`.
- Rollback tag `frontend:pre-issue32` = `sha256:0a8dcfd1929f…`.
- Rolled out with `k3s-push-image.sh`.

**Build args:** none passed. The live bundle before deploy carried the code's fallback demo IDs (`demo-freecodecamp`,
`demo-crashcourse`, `demo-3blue1brown`, `demo-lex-fridman`), so the old image was also built without the `NEXT_PUBLIC_DEMO_WIDGET_*`
args. A no-arg build reproduces it.

**Live checks:**
- `/` has the title "llmexpert.io — AI widget, Transcription API and MCP server for YouTube knowledge", "Connect the MCP server",
  "Pay as you go", and `llmexpert.io/mcp` twice.
- `/` and `/docs` have no `$49`, `$149`, "Pro and Business" or "choose a plan".
- `/api/auth/login` returns 302.
- Owner's Chrome at desktop width: no horizontal overflow, `#developers` present. "Try a Sample Channel" opens the chooser, and
  freeCodeCamp → Chat now opens the demo panel with its suggested questions. No question was sent.

**Defect found:**
- The "Listed in the MCP Registry" link (`registry.modelcontextprotocol.io/?q=io.llmexpert%2Ftranscription`) opens the Registry's
  "Recently Updated" front page. The UI ignores `?q=` and `?search=` and has no per-server page. The listing itself exists: the API
  `/v0/servers?search=io.llmexpert` returns `io.llmexpert/transcription` 0.2.0 and 0.2.1.
- Follow-up fix proposed to the owner.

**Docker hygiene:** before, images 30.71 MB and build cache 2.095 GB; after, everything 0 B. **About 2.1 GB reclaimed.** Worktree
removed.

Branch `feat/issue32-api-mcp` (`7f48989`) is not pushed, and electric-landing-page-template `master` is still at `fde4caf`.

## §11 Follow-up P2: registry link (owner's word 2026-10-21, "do the registry link fix")

**Defect** (§10): the "Listed in the MCP Registry" button links to `registry.modelcontextprotocol.io/?q=…`, which the Registry UI
ignores; it lands on "Recently Updated". The UI has no per-server page and no search parameter (lead checked `?q=` and `?search=`).

**Fix:**
- The button or its caption shows the server name **`io.llmexpert/transcription`**, so a visitor can paste it into the Registry's
  search box.
- The link goes to `https://registry.modelcontextprotocol.io/`. Drop the useless `?q=`.
- The planner may also make the name copyable (the page already has a copy button pattern), or link the public API lookup
  `https://registry.modelcontextprotocol.io/v0/servers?search=io.llmexpert`. That returns JSON, so only as a secondary "view
  listing data" link if it reads well. Planner's call.

**Repo / branch:** electric-landing-page-template, `fix/issue32-registry-link`, cut from `origin/master` at `7f48989` (pushed
2026-10-21; it includes #32).

**Done when:**
- The built `out/index.html` contains `io.llmexpert/transcription`, and no `?q=` registry URL.
- tsc shows no new errors over the 1 pre-existing one; build 0.
- One desktop and one phone screenshot of the developers block.

**Deploy:** frontend image, on the owner's word already given ("do the registry link fix"), after review and the lead's run.

### §11.1 Plan (planner, 2026-10-21 22:5xZ, read-only at electric-landing-page-template `origin/master` 7f48989)

**Verified now:**
- The only registry link is `components/developers.tsx:11`,
  `REGISTRY_URL = "https://registry.modelcontextprotocol.io/?q=io.llmexpert%2Ftranscription"`. It is used once, by the
  outline button "Listed in the MCP Registry" (around line 167).
- The public API `GET /v0/servers?search=io.llmexpert` answers 200 JSON with `io.llmexpert/transcription` 0.2.0 and 0.2.1,
  both `active`, so "Listed" stays true. The front page answers 200.
- The block already has a copy pattern: the `copied` state, `handleCopy`, and the lucide `Copy`/`Check` icon button over the MCP config.

**Decisions:**
- **P2-D1.** `REGISTRY_URL = "https://registry.modelcontextprotocol.io/"`. The button keeps its look. Its label reads **"Find
  us in the MCP Registry"**: the link now goes to a front page, so the label says what the visitor does there.
- **P2-D2.** Under the button, one line of muted text: "Search for" + `io.llmexpert/transcription` in the existing inline
  `<code className="font-mono text-foreground">` style, plus a small copy icon button.
  - It reuses the existing `Copy`/`Check` icons and a **separate** `nameCopied` state, so copying the name doesn't flip the
    config button's icon.
  - `aria-label` is "Copy server name", or "Copied".
  - The name is a constant `REGISTRY_NAME = "io.llmexpert/transcription"`, used in both the text and the clipboard.
  - If the clipboard call fails (insecure context), it fails as quietly as the existing `handleCopy`; mirror whatever that
    does.
- **P2-D3, the planner's call: no JSON API link.** Raw JSON reads badly for a site visitor, and it shows two versions. Leave it out.
- **Scope:** `components/developers.tsx` only. Nothing else in the repo changes.

**Verify** (the bar from §1.3 and R1: no test runner; pnpm 10.28.2), with the build slot from the lead:
- `pnpm tsc --noEmit`: exactly the 1 pre-existing error, no new ones. `pnpm build`: exit 0.
- Fact grep on `out/`: `grep -c 'io.llmexpert/transcription' out/index.html` ≥ 1;
  `grep -c 'registry.modelcontextprotocol.io/?q=' -r out/` = 0; `grep -c 'href="https://registry.modelcontextprotocol.io/"' out/index.html` = 1.
- The earlier #32 fact greps still hold (no `$49` or `$149` in `out/`).
- Screenshots, dark only (R5): the developers block at 1440 px and 390 px, with the name line visible and not overflowing at
  390. Click-test the name copy once in a real browser; the clipboard can't be asserted headless.

**Branch:** `fix/issue32-registry-link` off `origin/master` 7f48989. Stage named paths only. No push.

### §11.2 Planner verification of the builder head `d719005` (read-only, 2026-10-21 22:5xZ)

- **Ancestry and scope:** `7f48989` is an ancestor of `d719005`, which adds one commit and touches only `components/developers.tsx`
  (+30/−2).
- **The plan, as written:**
  - P2-D1: `REGISTRY_URL` is the bare front-page URL, with a comment on why; the label reads "Find us in the MCP Registry".
  - P2-D2: a `REGISTRY_NAME` constant, used in both the text and the clipboard. A separate `nameCopied` state and
    `handleCopyName` mirror `handleCopy`. The aria-label is "Copy server name" or "Copied".
  - P2-D3: no JSON link.
- **Screenshots viewed** (the builder's scratchpad `p2/desktop-developers.png` and `p2/phone-developers.png`, dark):
  - At 1440 the name line sits under the button.
  - At 390, "Search for" wraps above `io.llmexpert/transcription` and its copy icon, inside the card with no overflow. The
    config `<pre>` scrolls inside its own box, as it already did.
- **Builder-reported, not rerun by me:** tsc shows only the 1 pre-existing error; build 0. The `out/` greps: name 1, `?q=` 0,
  bare href 1, `$49`/`$149` 0. A stubbed-clipboard click test passes at both widths, and the config button is unaffected.
- **Not verified:** a real (unstubbed) clipboard copy in a browser, and the live deploy.

### §11.3 Reviewer clearance and artifacts (planner record)

- **Cleared by review-reviewer at `d719005`.** The artifacts are committed docs-only at `b142b42`: 6 files under
  `docs/review/issue-32-p2/`. `d719005` is an ancestor of `b142b42`, and nothing outside that folder changed.
- **Nothing is missing.** The report's evidence list names five files (gates, browser output, browser script, two PNGs);
  with the report itself that makes six.
- **Gates, run by the reviewer:**
  - tsc: exit 2, with only the pre-existing `final-cta.tsx:25` error;
  - build: 0;
  - `out/` facts: the name, the root href and the new label each appear once; there is no `?q=` URL and no `$49`/`$149`.
- **Headless Chrome, stubbed clipboard:**
  - the copy writes exactly `io.llmexpert/transcription`, and the config button is unaffected;
  - a rejected clipboard leaves both buttons in their default state;
  - there is no overflow at 390 (the name line's right edge is at 349).
- **Left for the lead's live check:** the real system clipboard and navigating/searching on the Registry itself.
- The deploy is the lead's (frontend image), on the owner's word already given.

## §12 P2 lead close and deploy (2026-10-21)

**Close:** at `d719005`, `developers.tsx` only. The reviewer cleared it (artifacts `b142b42`).
- **Lead's run** (throwaway worktree, real pnpm install): tsc shows the 1 pre-existing error, build 0. `out/index.html` has
  `io.llmexpert/transcription` ×1, `registry…/?q` ×0, `$49`/`$149` ×0.

**Deploy:** frontend from `d719005`, no build args; the node has `sha256:40909a66bc35…`. Rollback tag `frontend:pre-issue32p2` =
`sha256:e3325ed038f5…` (the #32 image). Live `/` has "Find us in the MCP Registry", the name, and the bare registry URL.

**Correction to §10.** The Registry UI *does* honour `?q=`.
- `?q=io.llmexpert%2Ftranscription` pre-fills the search box and shows "Showing 1 servers" with our listing.
- The search box and its results sit about 5,500 px down the page, below the "Recently Updated" grid. The lead's §10 check read
  only the top of the page.
- So the old link was not broken; its result was just far below the fold. The bare URL now shipped is a step backwards on that
  point: the visitor must type or paste the name.
- Proposed P3: put `?q=io.llmexpert%2Ftranscription` back on the button and keep the copyable name line. Owner decides.

**Not verified live:** the real clipboard copy. Not clicked, to avoid overwriting the owner's clipboard; the reviewer's
stubbed-clipboard test covers it.

**Docker hygiene:** before, images 30.71 MB and build cache 887 MB; after, 0 B. **About 0.9 GB reclaimed.** Build worktree removed.

## §13 Follow-up P3: put the search back on the registry link (owner's word 2026-10-21)

Owner: "yes do your suggestion about the search back into the buttons link".
- The button href becomes `https://registry.modelcontextprotocol.io/?q=io.llmexpert%2Ftranscription`. That pre-fills the search
  and filters to our listing; the results sit below the "Recently Updated" grid (§12).
- Keep the "Find us in the MCP Registry" label and the copyable name line.
- Base: `fix/issue32-registry-link` at `b142b42`, or a new branch `fix/issue32-registry-search` on it. `developers.tsx` only.
- **Done when:** `out/index.html` has the `?q=` URL ×1 and the name ×1; tsc baseline; build 0.
- **Deploy:** on the owner's word already given, after review and the lead's run.

### §13.1 Planner note (2026-10-21 23:0xZ)

No plan is needed beyond §13. Three specifics for the builder:
- **Branch:** a new `fix/issue32-registry-search` off `b142b42`. `components/developers.tsx` only.
- **The URL:** `REGISTRY_URL = \`https://registry.modelcontextprotocol.io/?q=${encodeURIComponent(REGISTRY_NAME)}\``. One source for
  the name. It renders exactly `?q=io.llmexpert%2Ftranscription`; a literal string is also fine.
- **Correct the comment** at `developers.tsx` lines 11-12 (from P2). It says the Registry UI "ignores query parameters", which is
  false (§12). New sense: `?q=` pre-fills the Registry search and filters to our listing (results are below its Recently Updated
  grid); the name is shown and copyable as well.

**Greps on `out/index.html`:** `registry.modelcontextprotocol.io/?q=io.llmexpert%2Ftranscription` ×1;
`href="https://registry.modelcontextprotocol.io/"` ×0; the plain name `io.llmexpert/transcription` ×1 (the href holds `%2F`, so
it doesn't count); `$49`/`$149` ×0.
**Gates:** tsc shows only the 1 pre-existing error; build 0. One phone screenshot is optional, since the layout doesn't change.

### §13.2 Planner verification of the P3 head `173dabc` (read-only)

- **Ancestry and scope:** `b142b42` is an ancestor of `173dabc`, which adds one commit and touches only `components/developers.tsx`
  (+3/−3).
- **The change:**
  - `REGISTRY_NAME` is declared first (line 13), then `REGISTRY_URL` is built from it with `encodeURIComponent` (line 14), so
    there is no use before declaration.
  - The P2 comment is corrected: `?q=` pre-fills the search and filters to our listing.
  - The label and the name line are unchanged.
- **Builder-reported, not rerun by me:** tsc shows only the 1 pre-existing error; build 0. `out/index.html`: the `?q=` URL ×1, the
  bare href ×0, the name ×1, `$49`/`$149` ×0.

### §13.3 P3 reviewer clearance and artifacts (planner record)

- **Cleared by review-reviewer at `173dabc`.** The artifacts are committed docs-only at `3484b84`: 2 text files under
  `docs/review/issue-32-p3/`. `173dabc` is an ancestor of `3484b84`, and nothing outside that folder changed.
- **Gates, run by the reviewer:**
  - tsc: exit 2, with only the `final-cta.tsx:25` baseline error;
  - build: 0;
  - `out/index.html`: the encoded `?q=` href ×1, the bare href ×0, the plain name ×1, the label ×1; no `$49`/`$149`.
- The screenshot was omitted; there is no layout change from P2.
- **Planner's own miss, on the record:** §11.1 took §11's "the UI has no search parameter" as given. I checked the Registry *API*,
  not the *UI*'s `?q=` behaviour, so P2 shipped a step backwards. Lesson: a premise that decides the fix gets checked at its
  source, all the way to the result. Here that meant scrolling the live page.
- **Left for the lead's live check:** the Registry navigation and search. The deploy is the lead's, on the owner's word already given.

## §14 P3 lead close and deploy (2026-10-21)

**Close:** at `173dabc`, `developers.tsx` only. The reviewer cleared it (artifacts `3484b84`).
- **Lead's run:** tsc baseline 1, build 0. `out/` has `registry.modelcontextprotocol.io/?q=io.llmexpert%2Ftranscription` ×1.

**Deploy:** frontend from `173dabc`; the node has `sha256:7787cfd819de…`. Rollback tag `frontend:pre-issue32p3` = `sha256:40909a66bc35…`.
- **Live `/`:** "Find us in the MCP Registry" plus the `?q=` URL ×1.
- **The `?q=` behaviour** (pre-fills, "Showing 1 servers") was verified live by the lead in §12.
- **Docker hygiene:** all images and build cache removed; build worktree removed.

The landing repo branches are not pushed: P2 `fix/issue32-registry-link` (`b142b42`) and P3 `fix/issue32-registry-search` (`3484b84`).
GitHub #32 is closed.
