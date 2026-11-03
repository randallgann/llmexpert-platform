# Issue #53: landing page section and nav link pointing to /talks

**Owner's word (2026-11-03):** "/talks looks good" (browser-checked: a sample question, an answer, the link opened the video at the
exact moment). "Go ahead and do all three of the next steps in the order listed": this is the first.

## Why

`llmexpert.io/talks` (#51) is the human-facing door to the Conference Talks search, but the landing page at `llmexpert.io/` does not
mention it. Visitors who arrive from a listing, a thread or a search engine should see it within the first screen and be able to try a
question in one click.

## Outcome

1. The landing page has a **section about the Conference Talks search**: what it is ("Ask 488 talks from 9 conferences of 2026, answers
   open the video at the second it was said"), the nine conferences, and **three or four example questions as links** to
   `/talks?q=…` (plus filter params where it makes sense), so a click lands on a live answer. One primary button: "Search the talks".
2. The **nav gets a "Talks" link** to `/talks`.
3. Placement: high, right after the hero (the planner proposes exactly where, with reasons). The hero itself is not rewritten in this
   packet; the wider repositioning (publisher + agency workspace) is a later packet.
4. Copy stays true to the live product: free searches without an account, more with a free account, $0.02 after that. Match the
   numbers in ISSUE_51 §2 and the pricing card already on the page.
5. Works at 390 and 1440, dark theme, no overflow; the existing pricing, API/MCP and FAQ sections keep saying what they say.

## Facts first

- The repo is **electric-landing-page-template** (Next.js static export, nginx image = the `frontend` deployment). Branch off
  `origin/master` @ `fa1b80e` (= live). pnpm 10.28.2; Turbopack rejects a symlinked `node_modules`, so install for real. tsc has one
  pre-existing error (`final-cta.tsx:25`); no eslint.
- Confirm `/talks?q=…` pre-fills and runs the search on arrival (the #51 page supports shareable URLs; check the exact param names,
  including filters, in rag-widget `main` @ `3d5d310`).
- The landing site and the SPA are different deployments behind one host, so links are plain same-host paths.

## Bars

tsc (baseline error only), `pnpm build` 0, a built-output fact grep (the numbers and the `/talks?q=` links), screenshots at 390 and
1440 of the new section and the nav, reviewer browser proof. Deploy = frontend image, by the lead on the owner's word.

## §1 Planner: facts settled and the plan (read-only at rag-widget `main` 3d5d310 = live, landing `origin/master` fa1b80e = live; 2026-11-03 17:4xZ)

### 1.1 Facts

- **`/talks` URL parameters** (`src/views/talks/index.tsx:80-99` at 3d5d310): `q` (the question), `conference` (a slug), `year`, `speaker`.
  On arrival with `q` the page runs the search; filters are read with or without `q`, so `/talks?conference=kubecon-eu` opens the page
  with that filter preselected and no search run.
- **The page's own example questions** (the registry, `houseCollections.ts:81-86`): "How should you evaluate AI coding agents?", "What are
  the trade-offs of MCP versus plain function calling?", "How do teams run LLM inference on Kubernetes?", "What makes a good eval set for a
  RAG system?". The landing links reuse these exactly, so a click lands on an example the page itself offers.
- **The nine conferences** (slug → label, in the page's order): `ai-engineer-worlds-fair` AI Engineer World's Fair; `ai-engineer-europe` AI
  Engineer Europe; `kubecon-eu` KubeCon + CloudNativeCon EU; `google-cloud-next` Google Cloud Next; `microsoft-build` Microsoft Build;
  `pycon-us` PyCon US; `google-io` Google I/O; `code-with-claude` Code with Claude; `openai-devday` OpenAI DevDay. **488 talks.**
- **The numbers** (ISSUE_51 §2, live): 10 free searches a day per visitor without an account; a free account gets $5 of credit and 20
  free searches a day; $0.02 per search after that. The landing pricing card already says $0.02 for an API/MCP query and a chat answer.
- **Landing structure** (`app/page.tsx`): Navbar, Hero (`min-h-screen`), ProductWalkthrough, HowItWorks, Developers, UseCases, Stats, Pricing,
  FAQ, Contact, FinalCTA, Footer. Nav links are in-page anchors (`#features`, `#pricing`, `#how-it-works`, `#developers`) rendered by one list
  for desktop and the mobile menu (`navbar.tsx:11-14`, `:62-66`, `:137-142`). External links use a plain `<a>` (`developers.tsx:181-186`).
- **Two deployments, one host:** `/talks` is served by api-service, the landing by the `frontend` image. In a Next static export, `next/link`
  to `/talks` would try a client-side route that doesn't exist in the landing bundle; links to `/talks` must be plain `<a href="/talks…">`.

### 1.2 Decisions

1. **Placement: a new section `components/talks-search.tsx` (`id="talks"`) inserted between `<Hero />` and `<ProductWalkthrough />`**
   (`app/page.tsx:28-29`). The hero fills the first screen; the Talks section is the first thing a visitor scrolls into, before the widget
   story. The hero is untouched.
2. **Nav:** `{ href: "/talks", label: "Talks" }` **first** in the nav list, so it appears in both the desktop bar and the mobile menu. It is a
   path, not an anchor: render path links as `<a>`, anchors as today (the builder adds the one branch the list renderer needs).
3. **Section content** (copy as written; dark theme; the existing section rhythm and `motion` reveal):
   - eyebrow: `Conference Talks 2026`
   - h2: `Ask 488 talks from 9 conferences of 2026`
   - subline: `Answers cite each talk and open the video at the second it was said.`
   - the nine conference chips, each a link to `/talks?conference=<slug>` (labels as in §1.1);
   - **four example questions as links** (`<a href={`/talks?q=${encodeURIComponent(q)}…`}>`):
     1. "How should you evaluate AI coding agents?" → `&conference=ai-engineer-worlds-fair`
     2. "What are the trade-offs of MCP versus plain function calling?" (no filter)
     3. "How do teams run LLM inference on Kubernetes?" → `&conference=kubecon-eu`
     4. "What makes a good eval set for a RAG system?" (no filter)
   - one primary `Button asChild` → `<a href="/talks">Search the talks</a>`;
   - the allowance line: `10 free searches a day, no account needed. A free account adds $5 of credit and 20 free searches a day; $0.02 per
     search after that.`
4. **Nothing else changes:** hero, pricing, API/MCP, FAQ and the demo stay as they are. No new dependency.

### 1.3 Verify, scope, branch

- **Branch:** `feat/issue53-talks-section` off `origin/master` @ `fa1b80e`. **Files:** `components/talks-search.tsx` (new), `app/page.tsx`,
  `components/navbar.tsx`. Nothing else.
- **Bars** (the #32 bar; no test runner): `pnpm tsc --noEmit` shows only the pre-existing `final-cta.tsx:25` error; `pnpm build` 0.
- **Fact grep on `out/`:** `/talks?q=` ×4; `href="/talks"` ≥ 3 (desktop nav, mobile nav, the button); `/talks?conference=` ×9; `488`,
  `9 conferences`, `10 free searches`, `$0.02`, `$5` present; the nine labels present; the #34 regressions still hold (no `$49`/`$149`, no
  "free during early access"). Every example `q` is URL-encoded (no raw `?` or spaces in the href).
- **Screenshots, dark, 390 and 1440:** the nav (desktop; and the mobile menu open showing "Talks"), and the section. No horizontal
  overflow.
- **Reviewer's browser proof:** the links' `href`s resolve as above (the SPA isn't in the landing build, so the click-through is checked
  on the built hrefs, not a live answer). The lead's live check after deploy: an example link opens `/talks` with the answer running.
- **Deploy:** the frontend image, by the lead on the owner's word.

## §2 Builder head `8cf66b8`, reviewer clearance `3c4c23b` (planner record, read-only, 2026-11-03 18:2xZ)

- `fa1b80e` is an ancestor of `8cf66b8`: one commit, exactly the three planned files (`app/page.tsx`, `components/navbar.tsx`, the new
  `components/talks-search.tsx`; +157/−19). The report is docs-only at `3c4c23b`.
- **As planned:** the nav list starts with `{ href: "/talks", label: "Talks" }` and path links render as plain `<a>` (in-page anchors keep
  `next/link`); `exampleHref` builds `/talks?q=<encodeURIComponent(q)>[&conference=<slug>]`; the chips link `/talks?conference=<slug>`; the
  button links `/talks`; the h2 and the allowance line carry the §1.2 copy and numbers.
- **Reviewer (clear):** tsc shows only the `final-cta.tsx:25` baseline error; `pnpm build` 0; `out/index.html` has 4 question links (decoding to
  the §1.1 questions exactly), 9 conference links, the facts present, `$49`/`$149`/"free during early access" absent; two `/talks` anchors in
  the static HTML (desktop nav + the button) and the third in the client-rendered mobile menu, confirmed open in the browser; no horizontal
  overflow at 390/1440.
- **Not verified:** the live click-through to an answer (the lead's check after the frontend deploy). **Deploy:** the frontend image, on the
  owner's word.

## §2 Cleared; lead's independent run (2026-11-03 18:2xZ)

- Reviewer: no findings at `8cf66b8`; report committed docs-only at `3c4c23b` (branch head).
- Lead, throwaway worktree at `3c4c23b`, real pnpm install: tsc shows only `final-cta.tsx:25` (baseline); `pnpm build` 0; `out/` has `/talks?q=` ×4, `/talks?conference=` ×9, `href="/talks"` ×2 in static HTML (the mobile menu's link is client-rendered, shown in the builder's open-menu screenshot), "488 talks" present, no `$49`/`$149`, no "free during early access".
- Screenshots (builder): nav 1440/390, mobile menu 390, section 1440/390, in the lead's scratchpad `i53/`.
- Deploy = frontend image from `3c4c23b`. Waiting on the owner's word.

## §3 Deployed (owner's word "deploy both", 2026-11-03 18:27Z)

- Frontend image from `3c4c23b`; rollback `frontend:pre-issue53` = `sha256:f0544637b96a…` (the #34 P3 landing). Rolling restart.
- Live: `llmexpert.io/` serves "Ask 488 talks from 9 conferences of 2026", the four `/talks?q=…` example links (URL-encoded) and two static `href="/talks"` (nav + button; the mobile menu's link is client-rendered). The example links open `/talks` with `q` prefilled, which the #51 page runs on arrival (the owner clicked a sample question on 2026-11-03).
- Closed.
