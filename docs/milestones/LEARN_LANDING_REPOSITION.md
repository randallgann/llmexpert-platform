# Landing page repositioning: from "buy" to "read, run, learn" (direction §5 week 2)

**Owner's word (2026-12-11 21:42Z):** "go both" to the landing repositioning and the local stack. Direction §6: not monetized; gates stay
enforced for now (choice A) and are described as a working demo.

## Why

`llmexpert.io/` still sells: hero, pricing card, "Try a sample channel", API/MCP as a product. The project's purpose changed on 2026-12-11.
A visitor should learn in one screen that this is an open, running RAG platform they can read, run and learn from, and be one click from
the tour.

## Outcome

1. **Hero** says what it is now (copy to be proposed by the planner, in the voice of the public READMEs: plain, first person singular, no
   hype): an open production RAG platform; read the code, follow the walkthroughs, try it live. Primary button → the learning index on
   GitHub (`docs/learn/00-tour.md`), secondary → "Try the talks search" (`/talks`).
2. **A "Learn" section** right after the hero (replacing or absorbing the current Talks section's position): the three published
   walkthroughs as cards with one line each, and "more weekly". Source of truth for the list is this repo's `docs/learn/`; the planner
   decides whether the landing hard-codes the three or reads a small JSON the lead maintains.
3. **Pricing section** becomes **"How the API is metered"**: the same numbers (10 free a day, $0.02 a search, x402 for keyless calls) presented
   as the live demonstration they are, with a link to LEARN-02. No plan tiers, no "buy" verbs.
4. **Nav:** Talks, Learn, Code (GitHub org), API. **Footer:** the four public repos, MIT.
5. **Keep:** the Talks section's example links and chips (move under Learn or keep as is, planner's call), the demo chat panel and sample
   channels (they are the "try it live" path), FAQ rewritten only where it talks about buying.
6. **Remove:** nothing that works; hide what sells (plan tiers, "start free trial" copy, the contact-for-sales framing).

## Facts first

`llmexpert-landing-page` `origin/master` @ f36c69d (= live). Components: `hero.tsx`, `talks-search.tsx`, `pricing.tsx`, `navbar.tsx`,
`footer.tsx`, `faq.tsx`, `final-cta.tsx`, `developers.tsx`. ISSUE_32/34/53 packets for the current copy's reasons and the regression greps
(no `$49`/`$149`, no "free during early access"). The public READMEs for voice.

## Bars

tsc baseline only (`final-cta.tsx:25`), `pnpm build` 0, built-output grep (the learn links present, the three walkthrough titles present,
`/talks` links kept, no plan prices, no "trial"), screenshots at 390 and 1440 of hero, Learn, metered section and nav, reviewer browser
proof, no horizontal overflow. Deploy = frontend image by the lead on the owner's word, rollback tag kept.

## Flow

Planner: facts + copy + plan (§1 in this file). Builder: branch `feat/learn-landing` off `origin/master`. Reviewer: cold read + browser.
Lead: deploy on the owner's word, record here. **Heavy-verify slot:** this packet's `pnpm build` and the local-stack packet's jest runs are
never concurrent; ask the lead for the slot.

## §1 Planner: facts, copy, decisions, files, bars (read-only at landing `origin/master` f36c69d = live, rag-widget `c3cbbbd`, platform `main` 7efb7a2; 2026-12-11 21:5xZ)

### 1.1 Facts

- **Repo and build.** `electric-landing-page-template` (GitHub `randallgann/llmexpert-landing-page`), Next.js 16.0.10 static export, React 19.2,
  pnpm 10.28.2 (Turbopack rejects a symlinked `node_modules`: install for real). tsc has one pre-existing error, `final-cta.tsx:25`
  (`borderDasharray` is not a CSS property). No eslint config runs in the bar. `pnpm build` writes `out/`.
- **Page order today** (`app/page.tsx:26-40`): Navbar, Hero, TalksSearch, HowItWorks, Developers, UseCases, Stats, Pricing, FAQ, Contact,
  FinalCTA, Footer. Anchor ids: `#talks`, `#how-it-works`, `#developers`, `#features` (use-cases), `#pricing`, `#contact`, `#faq-token-plans`
  (the FAQ pricing item).
- **What sells, by file and line.**
  - `hero.tsx:60` h1 "Turn your YouTube channel into an AI knowledge base" (a comment at :61 calls it frozen under an old TRUST-02 ruling;
    the owner's 2026-12-11 direction supersedes it); :70 the product subtitle; :11-16 four product badges; :120-123 "Now in early access …
    New accounts start with $5 of credit"; :132-134 "Get Started" to `config.signupUrl`; :143 "Learn More" scrolls to `#features`; :163 "Try a
    Sample Channel" opens the demo modal (keep: this is the try-it-live path, with `DemoModal` and `DemoChatPanel`).
  - `navbar.tsx:12-18` Talks, Features, Pricing, How It Works, Developers; :89-92 and :182-191 "Get Early Access".
  - `pricing.tsx:42-45` "Pay as you go … top up $10, $25 or $100; it never expires. New accounts start with $5"; :79-82 "Log In / Sign Up".
    The price table (:10-15) is already the live rate card (standard $0.01/min, Whisper $0.03/min, query $0.02, chat answer $0.02) and
    says so (:8-9).
  - `final-cta.tsx:35-42` "Be a founding customer … early access … $5 of credit, plus direct founder support … Get Early Access".
  - `faq.tsx:48-51` "Looking for usage-based pricing?"; :70 "Common questions from creators connecting their channel".
  - `footer.tsx:5-19` Product / Resources / Legal columns, :34 widget tagline, :62 "All rights reserved" (the repo is MIT).
  - `app/layout.tsx:17,22,39` title "llmexpert.io — AI widget, Transcription API and MCP server for YouTube knowledge".
  - `how-it-works.tsx`, `use-cases.tsx`, `stats.tsx`, `contact.tsx`: no buying copy (grep for early access, trial, founding, get started,
    sign up, $49, $149, buy, customer: no hits). Left as they are.
- **Stale facts in `developers.tsx`** (kept section, nav "API" points here): :205 "13 tools" (live `tools/list` on 2026-12-11 returns 14, the
  new one is `search_talks`); :175-178 x402 "transcribe and query_collection" (the live `/.well-known/x402` lists three resources, with
  `/v1/search/talks`). The MCP URL, bearer header, config snippet and registry name are current.
- **Talks section** (`talks-search.tsx`) is current (488 talks, 9 conferences, 10 free a day, 20 with an account, $0.02 after) and its links are
  the #53 ones. The numbers were re-confirmed live today (meta `count: 488`).
- **Where the walkthroughs live.** `docs/learn/00-tour.md`, `01-url-to-answer.md`, `02-mcp-call-to-metered-query.md` in this repo, public,
  all merged to `main`. Stable URLs: `https://github.com/randallgann/llmexpert-platform/blob/main/docs/learn/<file>`. The platform README is the
  entry point ("Since December 2026 this project exists to teach, not to sell").
- **Voice** (platform README, rag-widget README): plain, short sentences, first person singular where the author speaks ("I built and run it
  alone"), facts over adjectives, no exclamation marks.
- **Direction §6 as amended 21:26Z:** gates stay enforced (choice A) and are described as a working demonstration.
- **Links out of a static export.** Same-host paths served by api-service (`/talks`) and external URLs must be plain `<a>`; in-page anchors keep
  `next/link` (#53 §1). GitHub links open in the same tab unless the component already uses `target="_blank"` (the registry link does).

### 1.2 Decisions

- **D1 Hero.** Replace the h1, subtitle, badges, the early-access block and the two buttons. Keep the "Try a sample channel" button, the demo
  modal and the chat panel exactly as they are. Drop the TRUST-02 "frozen string" comment and the unused `useConfig` import.
- **D2 Learn section.** New `components/learn.tsx`, `id="learn"`, rendered between Hero and TalksSearch (`app/page.tsx`). The three walkthroughs
  are **hard-coded** in one `const walkthroughs = [...]` with a comment naming `docs/learn/` in llmexpert-platform as the source of truth. Not
  a JSON: the site is a static export with no same-deployment data path, so any change is a rebuild anyway, and three lines a week is less
  machinery than a feed. The lead adds one entry per merged walkthrough.
- **D3 Metered section.** `pricing.tsx` keeps `id="pricing"` (old links keep working) and `TOKEN_PLANS_ANCHOR_ID` in the FAQ stays. Heading
  becomes "How the API is metered". The rate table stays as is (it is the live rate card). The intro and notes lose the top-up and
  never-expires lines; the button becomes a link to walkthrough 02, with a ghost "Log in" beside it (keys are issued after sign-in; that
  is access, not a purchase).
- **D4 Nav.** Talks (`/talks`), Learn (`#learn`), Code (`https://github.com/randallgann/llmexpert-platform`, plain `<a>`), API (`#developers`).
  "Log in" stays; "Get Early Access" goes, desktop and mobile. Footer columns: Code (four public repos), Learn (tour, 01, 02, Talks), Site
  (Documentation, Changelog, Contact, Privacy, Terms). Tagline and the bottom line change; "All rights reserved" becomes an MIT line.
- **D5 Final CTA** becomes the reading invitation (copy below). Fixing the `borderDasharray` line while there is allowed and takes tsc to 0.
- **D6 FAQ.** Only the pricing item and the intro line change. The six product items stay.
- **D7 Developers.** Facts only: "14 tools", `search_talks` in a new "Talks" group, the x402 sentence names all three paid routes, and one line
  pointing at walkthrough 02. Everything else stays.
- **D8 Metadata.** `app/layout.tsx` title and description say what the site is now (copy below), in all three places.
- **D9 Talks section** stays where it is, after Learn, unchanged.

### 1.3 Copy (final unless the owner objects; the builder pastes it)

**Hero**
- h1: `An open, running RAG platform` / second line (gradient): `to read, run and learn from`
- Subtitle: `I built llmexpert.io alone and run it on one server: YouTube videos and documents in, answers with timestamps out, a versioned API
  and an MCP server for agents. Since December 2026 it exists to teach. The code is public, this site is the reference deployment, and the
  walkthroughs explain how each part was planned, built and shipped.`
- Three badges (replace the four): `Read the code` · `Follow the walkthroughs` · `Try it live`
- Primary button: `Start with the tour` → `https://github.com/randallgann/llmexpert-platform/blob/main/docs/learn/00-tour.md`
- Secondary button (outline): `Try the talks search` → `/talks`
- Third row, unchanged: `Try a sample channel` (demo modal)

**Learn section** (`id="learn"`)
- Kicker: `Walkthroughs` · h2: `One pattern a week, from the code that runs this site`
- Intro: `Each walkthrough is written for a developer who has never seen the system, and every code reference is a link to a line at a
  pinned commit. The reviewer reads it cold before it is published.`
- Cards (title, one line, link to the file on `main`):
  1. `00. The architecture tour` — `The system in one screen, the four request paths, and where to read next. Twenty minutes.`
  2. `01. A YouTube URL becomes a timestamped answer` — `Ingest, transcription, chunks and vectors, and the citation that opens the video
     at the second it was said.`
  3. `02. An MCP tool call becomes a metered query` — `The shim, the gateway, API keys, the prepaid balance, the free allowances and
     paying in USDC without an account.`
- Footer line: `More every week.` → `https://github.com/randallgann/llmexpert-platform/tree/main/docs/learn`

**Metered section** (`id="pricing"`)
- h2: `How the API is metered` (gradient on "metered")
- Intro: `Every call is priced before it runs, counted after, and refused when the money is not there. This is the live metering code the
  walkthroughs explain, not a plan to pick.`
- Rate table: unchanged four rows.
- Notes (replace the three): `10 talks searches a day with no account, 20 with a free one, $0.02 each after that` · `quote is free: the exact
  price before any transcription` · `No API key? transcribe, collection queries and the talks search take USDC on Base over x402` · `New
  accounts start with $5 of credit`
- Primary link: `Read how it works: walkthrough 02` → `…/docs/learn/02-mcp-call-to-metered-query.md`. Ghost button: `Log in` (`config.loginUrl`).

**Nav**: `Talks` · `Learn` · `Code` · `API`; button `Log in`.

**Footer**
- Tagline: `An open, running RAG platform. Read the code, follow the walkthroughs, try it live.`
- Code: `llmexpert-platform` (plans, packets, contract) · `rag-widget` (API, dashboard, widget, MCP shim) · `video-processing-service`
  (transcription worker) · `llmexpert-landing-page` (this site), each to `https://github.com/randallgann/<repo>`.
- Learn: `The architecture tour` · `01. URL to answer` · `02. MCP call to metered query` · `Talks search` (`/talks`).
- Site: `Documentation` (`/docs`) · `Changelog` (`/changelog`) · `Contact` (`#contact`) · `Privacy` · `Terms`.
- Bottom line: `MIT licensed. © <year> llmexpert.io.`

**Final CTA**
- h2: `Read it, then run it`
- Body: `Four public repos, the plans and packets behind every change, and this site to compare against. Start with the tour; a new
  walkthrough lands every week.`
- Buttons: `Start with the tour` (tour URL) · outline `Contact me` (`#contact`).

**FAQ**
- Intro line: `Common questions`
- Replace "Looking for usage-based pricing?" (keep `id: "faq-token-plans"`): question `If the project is free, why is the API metered?`,
  answer `Because the metering is part of what there is to learn. Every /v1 and MCP call is priced before it runs ($0.02 a query, $0.01 or
  $0.03 a transcribed minute), counted against a prepaid dollar balance or a daily free allowance, and payable in USDC over x402 without an
  account. The gates stay on so the walkthroughs describe running code, not a diagram. Walkthrough 02 follows one call through all of it.`

**Developers**: `14 tools`; new group `Talks: search_talks`; the no-account line: `No account? transcribe, query_collection and search_talks
can be paid per call in USDC on Base via x402.`; add under the config block: `Walkthrough 02 follows one tool call through the gateway,
the key checks and the charge.` (link).

**Metadata** (`app/layout.tsx`, title and description, all three places): title `llmexpert.io — an open, running RAG platform to read, run
and learn from`; description `A production RAG platform (YouTube and document ingest, vector search, timestamped answers, a /v1 API and an
MCP server) with its code, plans and weekly walkthroughs public. Try the conference talks search live.`

### 1.4 Files (builder; branch `feat/learn-landing` off `origin/master` f36c69d)

`app/page.tsx` (render `<Learn />` after `<Hero />`), `app/layout.tsx`, `components/hero.tsx`, `components/learn.tsx` (new), `components/navbar.tsx`,
`components/footer.tsx`, `components/pricing.tsx`, `components/faq.tsx`, `components/final-cta.tsx`, `components/developers.tsx`. Nothing else;
`talks-search.tsx`, the demo components, `how-it-works`, `use-cases`, `stats`, `contact` untouched. One commit is fine; stage named paths.
Reuse the existing section skeleton (`motion.div` with `useReducedMotion`, `max-w-6xl`, `border-t border-border`, `bg-card/50` cards) so the
Learn section matches its neighbours; no new dependencies.

### 1.5 Bars

- `pnpm tsc --noEmit`: the `final-cta.tsx:25` baseline or 0. `pnpm build` exit 0 (ask the lead for the heavy-verify slot first).
- **Fact grep on `out/index.html`:** `docs/learn/00-tour.md` ≥ 3 (hero, Learn card, footer, final CTA); the three card titles present;
  `02-mcp-call-to-metered-query.md` ≥ 3 (card, metered section, FAQ or developers); `href="/talks"` ≥ 4 (nav ×2, hero, button); `/talks?q=` ×4
  and `/talks?conference=` ×9 unchanged; `How the API is metered`, `14 tools`, `search_talks`, `MIT licensed`, `github.com/randallgann/`
  present. **Absent:** `$49`, `$149`, `free during early access`, `early access`, `trial`, `founding`, `Get Started`, `Get Early Access`,
  `Pay as you go`, `top up`, `All rights reserved`, `13 tools`.
- **Screenshots, dark, 390 and 1440:** hero, Learn, metered section, nav (desktop; mobile menu open showing Talks, Learn, Code, API). No
  horizontal overflow at 390 (`document.documentElement.scrollWidth <= window.innerWidth`).
- **Reviewer browser proof** on the built `out/` served statically: every GitHub href resolves (HTTP 200 on the blob URLs), `/talks` hrefs as
  above, the demo modal still opens, the FAQ item still carries `id="faq-token-plans"`, `#pricing` still scrolls to the metered section.
- **Deploy:** the frontend image by the lead on the owner's word, rollback tag kept; the lead's live check after deploy is the hero's two
  buttons and one Learn card.

### 1.6 Open points (none block the build)

- "Code" in the nav points at the platform repo, not a GitHub organization: the repos live under the `randallgann` account and the
  platform README is the reading guide. If the owner creates an org later, one constant changes.
- The $5 signup credit is stated as a fact in the metered notes, not as an offer. If the owner would rather not mention it, delete that
  note; nothing else depends on it.

### 1.7 Rulings during the build (planner, 2026-12-11 21:5xZ)

- **"Try a Sample Channel"** keeps its original capitalisation. D1 said to keep that button exactly as it is; the lower-case form in §1.3 was
  the planner's slip. Builder's reading accepted.
- **Footer path links** (`/docs`, `/changelog`, `/privacy`, `/terms`, `/talks`) are plain `<a>`, not `next/link`, for the reason in §1.1 (a
  static export has no client routes for them). In-page anchors keep `next/link`. Accepted; it is the #53 rule applied consistently.

## §2 Cleared; lead's independent run (2026-12-11 21:5xZ)

- Reviewer: clear at `614e87e` (one commit off `f36c69d`, exactly the ten §1.4 paths; browser proof on the built `out/`: 8 GitHub hrefs 200,
  demo modal opens, `#pricing` lands on the metered section, no overflow at 390, no page errors).
- Lead, throwaway worktree at `614e87e`, real `pnpm install --frozen-lockfile`: `tsc --noEmit` **0 errors** (the `final-cta.tsx:25` baseline is
  gone), `pnpm build` 0. `out/index.html`: the three walkthrough URLs present (5/3/5), "How the API is metered" heading present (split by a
  gradient span), `href="/talks"` ×4, `/talks?q=` ×4, the three public repo links present; `$49`, `$149`, "free during early access",
  "Get Early Access", "Start free trial" all 0.
- Deploy = frontend image from `614e87e`, rollback tag `frontend:pre-learn-landing`. **Waiting on the owner's word.** Open points for the
  owner (§1.6): "Code" in the nav points at the platform repo (no GitHub org); the $5 sign-up credit is mentioned as a fact in the metered
  notes.

## §3 Deployed (lead, 2026-12-12)

Owner's word: "deploy landing" (Slack, 2026-12-12 19:18Z). Owner did not veto the two §1.6 copy points, so both shipped.

- Image: `llmexpert.local/frontend:latest` built `--platform linux/amd64` from landing `614e87e` (Docker 29.7.2), digest `sha256:0127e31e0362…`.
  Local smoke on the image before push: three `docs/learn/0N` links present, "How the API is metered" present, "Get Early Access" and
  "Start free trial" at 0.
- Rollback tag on the node: `frontend:pre-learn-landing` = `sha256:8af944aa046d…` (the pre-deploy `latest`).
- Push: `k3s-push-image.sh llmexpert.local/frontend:latest frontend`; rollout complete; pod `frontend-86cf54895c-h5frw` Running.
- Live check: `https://llmexpert.io/` title is "llmexpert.io — an open, running RAG platform to read, run and learn from", three
  walkthrough links present, "Get Early Access" at 0; `/` and `/talks` 200, `/docs` 301 (unchanged). `/developers` was never a
  route (the section lives on the index page).
- Landing repo: `master` fast-forwarded to `614e87e` and pushed to `origin` so the public repo matches the live site.
- Local Docker cleanup: built tags removed, builder prune reclaimed 890.7 MB. A stray dev container `rag-widget-api-service-1`
  auto-started with Docker Desktop again; stopped and set `--restart=no`.

Rollback: `ssh root@llmexpert.io 'k3s ctr -n k8s.io images tag llmexpert.local/frontend:pre-learn-landing llmexpert.local/frontend:latest'`
then `kubectl -n rag-widget rollout restart deployment/frontend`.
