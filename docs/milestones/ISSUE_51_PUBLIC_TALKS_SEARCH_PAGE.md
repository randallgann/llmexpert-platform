# Issue #51: public Conference Talks search page

**Owner's word (2026-11-03):** after a week with zero outside users, the owner chose two directions: (2) we publish curated
knowledge products built from our collections, and (3) a research workspace for agencies. "Start with the public search page."

## Why (the plot)

Conference Talks search exists only as an API route and an MCP tool. A person who hears about it has no page to try it on. Every
piece of content we publish, every directory listing and every outreach email needs a human-facing door, and this is it.

## Outcome (what "done" looks like for a visitor)

1. A visitor opens **llmexpert.io/talks** on a phone or desktop, with no account and no key.
2. They see what it is in one glance: "Ask 488 talks from 9 conferences of 2026", the conference list, and a few example questions
   they can click.
3. They type a question, optionally filter by conference, year or speaker, and within ~10 s get the answer with citations:
   talk title, conference, speakers, a short excerpt, and a **link that opens the video at the cited second**. The result has a
   **shareable URL** (question + filters in the query string) so a thread or digest can link to a live result.
4. After the free allowance (today 3/day per IP for keyless callers), the page says so and offers **sign in / create a free
   account** (Auth0, $5 credit, 20 free searches a day). A signed-in visitor keeps searching on the same page; the sign-in is the
   email capture.
5. We can count: searches per day, free vs paid vs refused-for-allowance, sign-ups that followed a search. `collection_query_events`
   already records outcomes; the page must make them attributable (a `source=web` marker, or whatever the planner prefers, without a
   schema change if possible).

Out of scope: payments on the page beyond "sign in"; new ranking or model work; any change to pricing. The AI Career collection
reuses this page later with its own slug, so don't hard-code `talks` where a slug will do.

## Facts the planner must settle first (how big the dog is)

- **Where the page lives.** Two candidates:
  - the rag-widget dashboard SPA (api-service serves it; a new route needs `App.tsx`, the SPA fallback and **both** ingress files,
    per rag-widget/CLAUDE.md). It already has the Auth0 session, so "sign in for more" and keyed searches come for free;
  - the landing site (electric-landing-page-template, Next.js static export): better SEO and share previews, no session.

  Recommend one with reasons. The lead's lean: the SPA for the search itself (session + allowance), a static landing section that
  links to it; revisit SSR when content starts linking in.
- **How the browser calls the API.** Keyless calls go through the APISIX x402 route (`POST /v1/search/talks`) and get the 3-per-IP
  free tier, then a 402. Confirm same-origin fetch works from the page, how a 402 is shown (not as an x402 payment prompt), and how a
  signed-in user's search is keyed to their account (session → server-side call with the user's allowance, or an API key minted
  behind the scenes; the planner rules, the lead vetoes anything that exposes a key in the browser).
- **Allowance for the page.** 3/day per IP may be too few for a page meant to hook people; the planner proposes a number for
  web-origin keyless searches (the env defaults exist) and the lead brings it to the owner.
- **Thumbnails** via `img.youtube.com/vi/<id>/mqdefault.jpg` need no API; confirm it's fine to hotlink.

## Bars

The usual rag-widget bar (full jest 0 failed, lint 0 errors, warnings ≤ last count, tsc 0, build 0), screenshots at 390 and 1440 as
an anonymous visitor and as a signed-in user (search, filters, result with timestamps, the allowance-reached state), and the
reviewer's browser proof. Heavy verifies need the lead's slot. Hard stops per CLAUDE.md.

## §1 Planner: facts settled, recommendations and plan (read-only at rag-widget `origin/main` f1613b1 = live, 2026-11-03 15:4xZ)

### 1.1 Facts (verified)

- **Live surface:** since TC3 only the registry listing and a README line landed (`e1a479f..f1613b1`). The search path is unchanged.
- **The browser can call `/v1/search/talks` today:** from origin `https://llmexpert.io` the APISIX x402 route answers CORS (allow-origin
  llmexpert.io, credentials, preflight 204) and a bad body gets a 400 before any allowance is spent. A keyless call then gets 3/day per
  IP, and the 4th a **402 with an x402 `PAYMENT-REQUIRED`** document.
- **The free allowance** (`publicAllowance.ts`): Redis `v1:free:u:{userId}:{day}`, `v1:free:ip:{sha256(ip)}:{day}`, `v1:free:all:{day}`; defaults
  **20 per account, 3 per IP, 500 global per UTC day**; env `PUBLIC_FREE_QUERIES_PER_USER_DAY` / `_PER_IP_DAY` / `_GLOBAL_DAY`, **none set in
  prod**. `consumeFree` is an atomic Lua increment and fails closed.
- **The search pipeline is reusable without APISIX:** `prepareSearch` (no principal) → `authorizeSearch(principal, collection)` → `resolveSearch`
  → `runSearch(prepared, restriction, principal, caller)` → `v1QueryService.query`. The keyless x402 path already synthesizes a frozen
  anonymous principal (`x402Payment.ts:342-345`, `authMode:'x402'`, `scopes:['query']`) and a caller `{kind:'anon', ip, freeUnit}`. For a
  signed-in user, a synthesized principal with `ownerUserId = users.id` and `caller.kind = 'key'` makes `chargePublic` consume the
  **account** allowance first and then `chargeFlatFee` debit the wallet (`apiKeyId` is nullable). **Pre-gate needed** before the run:
  `freePublicQueryAvailable`, else `checkQueryBudget(principal, 20_000)`, or an empty wallet is answered and charged 0 (`v1SpendPreGate.ts:34-42`).
- **Events** (`collection_query_events`, migration 019): `caller_kind CHECK IN ('key','payer','anon')`, `outcome CHECK IN
  ('free','paid','uncharged','failed')`, `user_id`, `api_key_id`, `ip_hash`, `fee_usd_micros`. **No free-form column**, and **no outcome for
  "refused for allowance"**. A web row cannot be told from an x402 keyless row without a column.
- **The SPA has no public route:** `App.tsx` has `GuestRoute "/"` then a catch-all (`:888`) that sends an unauthenticated visitor to the landing
  page (`:897-899`). The `state_token` exchange runs on any path. `app.ts` has an explicit SPA fallback list (`:399`) plus a universal
  fallback (`:405-412`). **Both ingress files lack `/talks`**: prod `/talks` reaches the landing site today.
- **Login has no return path:** `initiateLogin` (`authController.ts:43-118`) accepts only `intent`/`plan`/demo fields; `handleCallback` always
  redirects to `/dashboard?state_token=…` (`:328-342`).
- **CSP** (`app.ts:270-283`): `img-src` allows **`https://i.ytimg.com`** but **not** `img.youtube.com`; `connect-src 'self'`; `frame-src` self +
  Stripe (no YouTube embed).
- **Thumbnails:** `img.youtube.com/vi/<id>/mqdefault.jpg` → 200 `image/jpeg`; `i.ytimg.com/vi/<id>/mqdefault.jpg` is the same CDN. Hotlinking
  YouTube thumbnails is standard and allowed for displaying YouTube content; no key, no quota.
- **Rate limiting on `/api`:** ingress 50 rps / 1,000 rpm / 200 connections per IP; `createCustomRateLimiter` (per IP, probably per-pod memory,
  1 replica). `req.ip` is the ingress-recorded client address (`trust proxy 1`).
- **Frontend reuse:** nothing in the dashboard renders v1 citations (`locator.url`, `start_seconds`); `ReactMarkdown` + `remark-gfm` from
  `channels/chat.tsx`, the Catalyst components and the Tailwind v4 theme are reusable. `public/index.html` has no OG/share metadata.
- **Landing site:** unchanged since #34; no mention of Talks.

### 1.2 Recommendations (the lead brings 1–3 and 5 to the owner)

1. **Where: the rag-widget SPA at `/talks`**, as the lead leans. The page is dynamic (results come from a POST), the session gives
   "sign in for more" and account-keyed searches for free, and it's one deploy. SEO/share previews are the cost: `index.html` has no
   OG tags, so a shared `/talks?q=…` link previews as "llmexpert.io — Dashboard". **v1 accepts that**, with a minimal fix: a `/talks`-specific
   `<title>`/`og:title`/`og:description` set by the page at runtime (helps browsers and some unfurlers; not server-rendered). The landing
   site gets a **section that links to `llmexpert.io/talks`** (a separate small landing packet, owner's word). Revisit SSR when content links in.
2. **How the browser calls the API: a new same-origin api-service route, not the `/v1` x402 route.** `POST /api/public/search/:slug`
   (`{question, filters?}`) plus `GET /api/public/search/:slug/meta`. Reasons: the x402 route's 402 is a payment document and its
   allowance is shared with API callers; a signed-in search can't go through `/v1` without a key, and no key goes to the browser
   (session/Bearer only); and web attribution needs the server to know it's the web. The route reuses `searchService` unchanged.
3. **Allowance for the page: 10 anonymous searches per IP per day, and 1,000 web searches per day globally, both new env values
   (`PUBLIC_FREE_QUERIES_WEB_PER_IP_DAY`, `PUBLIC_FREE_QUERIES_WEB_GLOBAL_DAY`) on their own Redis keys (`v1:free:web:…`),** independent of
   the API's 3 / 500. Why 10: 3 is one question and two follow-ups; 10 lets a visitor try filters and example questions and still hit the wall
   inside an engaged session, so sign-in happens on the hook, not at the door; shared office NATs also argue for ≥10. The global 1,000 bounds
   the worst day at ≈$10 of model cost. Signed-in stays **20/day per account**, then $0.02 from the $5 credit (≈250 searches).
4. **Thumbnails: hotlink `https://i.ytimg.com/vi/<youtube_id>/mqdefault.jpg`** (already in CSP; `loading="lazy"`). No CSP change, no embed
   (frame-src would block a player; the cited-second link opens YouTube).
5. **Attribution needs a small migration (022), despite the packet's "if possible":** `collection_query_events` gains `source TEXT NOT NULL
   DEFAULT 'v1' CHECK (source IN ('v1','web'))`, and the `outcome` CHECK adds `'refused'` so allowance refusals are counted at all. Without it,
   anonymous web rows are indistinguishable from x402 keyless rows and refusals aren't recorded. Idempotent, mirrored in `init.sql`, with a
   `.down.sql`; validated three ways (fresh `init.sql`; previous + 022; fresh `init.sql` + full replay per #45, using the validate-021
   pattern that records 001..021 first). The metrics then are plain `GROUP BY source, outcome, date`; "sign-ups that followed a search"
   is a SQL join of `users.created_at` to a web `anon` row with the same `ip_hash` in the prior hour (documented in the plan, no schema).

### 1.3 Plan

**Branch:** rag-widget `feat/issue51-talks-page` off `origin/main` @ `f1613b1`. One repo. The landing section is a separate packet.

**Server**
1. **`src/api/routes/publicSearchRoutes.ts`**, mounted at `/api/public/search` (no API key; same-origin): `createCustomRateLimiter(20, 60_000)`
   per IP, then **optional auth**: if a valid Bearer is present → `req.user` + `resolveUserFromAuth0` → signed-in; otherwise anonymous. A
   present-but-invalid token is 401 (never silently anonymous).
2. **`GET /:slug/meta`** → `{slug, title, tagline, talk_count, conferences:[{slug,label,count}], years:[…], example_questions:[…],
   allowance:{kind:'anon'|'account', remaining, limit}}`. `talk_count`/conferences from `talk_metadata` for the registry's collection (the
   adapter exposes `filterFields` + a `summary()`); example questions from a small per-slug config in the registry entry. Cache 60 s in memory.
3. **`POST /:slug`** (`{question, filters?}`; unknown fields 400 as `/v1`):
   - `prepareSearch` → 400s before anything;
   - **anonymous:** web allowance check+consume (`v1:free:web:ip:{hash}:{day}` ≤ 10, `v1:free:web:all:{day}` ≤ 1,000; the API's keys untouched);
     on refusal **402 problem+json** `type …/web-allowance`, `code:'web_allowance_reached'`, `{limit, resets_at, sign_in_url:'/api/auth/login?returnTo=…'}`,
     **no `PAYMENT-REQUIRED` header, no `accepts`**; record an event `source:'web', caller_kind:'anon', outcome:'refused'`;
     on success run with the frozen anonymous principal and caller `{kind:'anon', ip, freeUnit}`, event `source:'web'`;
   - **signed-in:** synthesized principal `{authMode:'web', keyId:'web', publicKeyId:'web', ownerUserId: users.id, scopes:['query'],
     allChannels:true, allowedChannelIds:[], rateLimitPerMinute, budgetUsdMicrosPeriod:null}`, caller `{kind:'key', ip}`. **`authMode:'web'`
     is added to the union and treated like `'x402'` everywhere that is special-cased** (`attributedKeyId` → null, the `recordSpendInRedis`
     skip, `recordUsage` skip); the builder greps every `'x402'` comparison and lists them. Pre-gate: `freePublicQueryAvailable` else
     `checkQueryBudget(principal, 20_000)` → on failure **402 `insufficientBalance`** (existing copy) with `top_up_url:'/settings/billing'`.
     Then run; `chargePublic` consumes the account unit or `chargeFlatFee` debits $0.02. Event `source:'web', caller_kind:'key', user_id`.
   - Response = the `/v1` search shape (`answer`, `citations[{title, snippet, locator:{url,start_seconds}, facets}]`, `matched`, `usage`)
     plus `allowance:{remaining, limit, kind}` and, per citation, `youtube_id` and `thumbnail_url`.
   - An empty filter match: 200 `answer:null`, no unit consumed (as `/v1`).
4. **Migration `022_query_events_source.sql`** (§1.2.5) + `init.sql` + `.down.sql` + `scripts/validate-migration-022.sh`; `publicQueryEvents`
   writes `source` (default `'v1'` for every existing caller, `'web'` here) and the new `'refused'` outcome.
5. **Login return path:** `initiateLogin` accepts `returnTo`, allowlisted to a **same-origin path** matching `^/(talks|ai-career)(\?[^#]*)?$`
   (no scheme, no host, no `//`), stored in the session like `demoIntent`; `handleCallback` redirects there with `state_token`. Anything
   else falls back to `/dashboard`.
6. **`app.ts`:** mount the route; add `/talks` (and `/ai-career`, for later) to the explicit SPA list. **Both ingress files** get a `/talks`
   Prefix rule to api-service **above** the `/` catch-all (edited in the repo; **applied by the lead at deploy**, `kubectl diff` first).

**Page (`src/views/talks/`, slug-parametrized; the `/talks` route passes `slug='talks'`)**
7. `App.tsx`: a plain `<Route path="/talks">` **before** the catch-all, rendering for anonymous and signed-in alike (no redirect). Lazy at
   module scope. It uses `authenticatedFetch` when signed in, plain `fetch` otherwise.
8. **Layout** (Catalyst + the theme; dark; 390 and 1440): header with the brand and **Sign in / Dashboard**; the tagline from `meta`
   ("Ask 488 talks from 9 conferences of 2026"); the conference chips (from `meta`, clickable = filter); 4 example questions (click = run);
   the question box; filters: conference (select), year, speaker (text); a result card: the answer (`ReactMarkdown`) and citations, each with
   thumbnail, title, conference · year · speakers, excerpt, and **"Open at m:ss"** linking to `locator.url` (new tab); `matched` when filtered;
   remaining allowance ("7 free searches left today").
9. **Shareable URL:** `/talks?q=…&conference=…&year=…&speaker=…`; `pushState` on each search; on load with `q`, run it. **Runtime meta:** set
   `document.title` and `og:title`/`og:description` meta for the page.
10. **Allowance-reached state** (402 `web_allowance_reached`): "You've used today's 10 free searches. Sign in or create a free account: $5 of
    credit and 20 free searches a day." → the login link with `returnTo` = the current URL. **Signed-in, no funds** (402 insufficient balance):
    "Your balance is $0.00" → Top up (`/settings/billing`). Errors: a plain line, retry.
11. **No key, no token in the page.** The page sends only the question/filters and, when signed in, the existing Bearer the dashboard already
    uses.

**Tests (jest `--maxWorkers=2`)**
- route: anonymous free → event `web/anon/free`; 11th anonymous → 402 `web_allowance_reached` with no `PAYMENT-REQUIRED`, event `refused`;
  the API's `v1:free:ip` key untouched; global web cap; signed-in free unit → `web/key/free`; signed-in paid → `$0.02` debit, `web/key/paid`;
  signed-in empty wallet → 402 insufficient balance, nothing debited; invalid Bearer → 401; unknown slug 404; unknown field 400; empty
  match free; rate limiter 429; `authMode:'web'` never records key spend;
- meta: counts and conferences from fixtures; cached;
- `returnTo` allowlist: accepts `/talks?q=x`, rejects `https://…`, `//evil`, `/dashboard`, `/talks#…`;
- migration 022 in the three orders; events default `source='v1'` for existing writers;
- App: `/talks` renders without a session (no redirect); the catch-all still redirects elsewhere;
- component: result rendering with `locator.url`, thumbnail URL shape, the 402 states.

**Bars:** full jest 0 failed; lint 0 errors, warnings ≤ last count (1100); tsc 0; build 0; migration validated; screenshots at 390/1440 as
anonymous (landing state, a result with timestamps, the allowance-reached card) and signed-in (search, filters, result, remaining
allowance); the reviewer's browser proof.

**Deploy (the lead, owner's word):** image + migration 022 + both ingress files (`/talks` rule) + the two new env values in the production
overlay. Live checks: anonymous search, 11th → sign-in card, sign-in returns to `/talks?q=…`, signed-in search, events rows by `source`.

### 1.4 Owner decisions (via the lead)

1. SPA `/talks` (§1.2.1), landing section later.
2. Web allowance **10/day per IP, 1,000/day global**; signed-in unchanged.
3. Migration 022 (`source`, `refused`) for attribution.
4. The sign-in return path on `/talks`.
5. A landing-page section linking to `/talks` (separate packet).

### 1.5 Lead ack (2026-11-03 15:19Z)

- Accepted: the SPA at `/talks` (1), the same-origin `/api/public/search/:slug` route with no key in the browser (2), the `returnTo` (5).
- To the owner: the allowance numbers (3) and migration 022 (4). **The builder proceeds with everything, 022 included, on the branch;**
  022 only ships at deploy, on the owner's word. The §1.3 "stop if vetoed" note is replaced by this.

## §2 Owner decisions (2026-11-03, via the lead)

- **Allowance approved:** 10 anonymous web searches per IP per day and 1,000 web searches per day globally, on their own Redis keys; signed-in accounts keep 20/day then $0.02. The API's 3/500 stay as they are.
- **Migration 022 approved:** `collection_query_events` gains `source` ('v1' | 'web') and the `refused` outcome, so web searches and refusals are counted. It ships with the #51 deploy.

## §3 Builder head `c404be4`: planner verification (read-only, 2026-11-03 15:5xZ)

- `f1613b1` is an ancestor of `c404be4`, which is one commit with 36 files (+2284/−38): `src/api` (9), `src/services` (6), `src/views` (2, the
  page), `src/types`, `src/db`, `app.ts`, migration 022 + `.down` + `init.sql` + `validate-migration-022.sh`, both ingress files, the production
  overlay (`gcp-config` + `kustomization` for the two env values), `CLAUDE.md`, and 7 test files. All inside §1.3.
- **Migration 022** adds `source TEXT NOT NULL DEFAULT 'v1'` with `CHECK (source IN ('v1','web'))`, widens the `outcome` CHECK with `'refused'`,
  adds an index on `(source, created_at)`; idempotent (`IF NOT EXISTS` / `DROP … IF EXISTS` before re-adding); mirrored in `init.sql`; the
  validator runs convergence (fresh, baseline + 022 by psql, baseline + compiled runner) and the **full replay (#45, informational)**.
- **`authMode: 'web'`** is in the union; the special-casing moved to `isSynthesizedPrincipal()` (`programmaticApi.ts:36-45`, used in the five v1
  controllers, `ingestJobService` and `v1QueryService`). The remaining literal `=== 'x402'` sites are the right ones to keep: caller kind
  `payer` vs `key` (a web session is `key`, which is what makes `chargePublic` use the account allowance), ingest and collection-token
  checks (a web session never reaches them).
- **The web allowance** lives on its own keys `v1:free:web:ip:{hash}:{day}` / `v1:free:web:all:{day}` (env `PUBLIC_FREE_QUERIES_WEB_PER_IP_DAY` 10,
  `_WEB_GLOBAL_DAY` 1000); the API's `v1:free:ip` / `all` keys are untouched.
- **The refusal** is 402 `web_allowance_reached`, documented as "never an x402 payment document (no PAYMENT-REQUIRED, no `accepts`)"; the
  signed-in no-funds case is `budgetDenialProblem` + `top_up_url`.
- **`safeReturnTo`**: a string ≤ 2000 chars, no backslash, no leading `//`, no control characters, and the `RETURN_TO` allowlist regex; the state
  token is appended to the query.
- **The SPA route** `/talks` is declared at `App.tsx:891`, **before** the catch-all (`:904`); `/talks` is in both ingress files above the `/`
  catch-all (`ingress.yml:80` vs `:191`; `ingress-prod.yaml:208` vs `:310`).
- **No key or token in `src/views/talks`** (grep clean).
- **Builder's three calls, accepted:** (1) a signed-in empty-wallet refusal also writes `outcome:'refused'` (`caller_kind:'key'`), which is the
  refusal metric; (2) `meta` returns a generic `count` with `tagline`, `conferences`, `years`, so `ai-career` reuses it; (3) the `/v1` event writers
  never name `source`, so they don't depend on 022.
- **Not verified by me:** the bar, the three-order validation run, the screenshots and the browser proof (the reviewer's); and the live
  `req.ip` on a direct `/api` route (the ingress-recorded client address; the lead's live check after deploy).

## §4 Reviewer clearance and artifacts (planner record, 2026-11-03 16:0xZ)

- **Cleared by review-reviewer at `c404be4`.** The report is docs-only at `3d5d310` (`docs/review/issue-51-p1/01-review-reviewer.md`); ancestry
  holds and nothing outside `docs/review/` changed.
- **Gates, run by the reviewer:** lint 0 errors / 1100 warnings; jest 2845 / 13 / 0 (180 suites, 1 skipped); tsc 0; build 0.
- **Migration 022** validated in a disposable Postgres: fresh init, previous release + 022, the compiled runner; convergence and pg_dump
  parity; seeded rows, default and web inserts, invalid values rejected, rollback refused with web rows present, clean rollback and
  re-apply. The #45 full replay is parity-only (baseline and tree both fail the replay; 022 doesn't change that).
- **Confirmed:** anonymous → web allowance; a present-but-invalid Bearer fails closed; signed-in → account metering; empty matches free;
  a failed anonymous search refunds its unit; the two 402s are distinct (sign-in vs top-up); web events carry `source`, `/v1` rows keep the
  default; `safeReturnTo` checked at login start and at the callback; the page waits for auth state and uses the same-origin API.
- **Browser proof:** the built bundle at 390 and 1440 against a local mock API: the landing state, a shared-link answer with citations,
  the allowance-reached card; no horizontal overflow. UI only.
- **Not verified:** a real Auth0 round trip, live Postgres/Redis/chat-copilot, and `req.ip` on the live route. **The lead's live checks after
  deploy:** anonymous search; the 11th → the sign-in card; sign-in returns to `/talks?q=…`; a signed-in search; event rows by `source`.
- **Deploy (the lead's, on the owner's word):** image + migration 022 + both ingress files (`/talks` above `/`) + the two env values in the
  production overlay. The landing-site section linking to `/talks` is a separate packet.

## §5 Lead's independent run at `c404be4` (2026-11-03 ~16:1xZ)

- eslint 0 / 1100; tsc 0; jest 180 + 1 skipped suites, 2845 passed / 13 skipped / 0 failed; build 0.
- `validate-migration-022.sh`: ALL CHECKS PASSED (fresh, baseline+psql, baseline+compiled runner, pg_dump, shape, seeded, writers, rollback, full-replay parity). The #45 fresh-replay defect is unchanged by 022 (parity only); #45 stays open.
- Deploy from `3d5d310` (= `c404be4` plus the review report): api-service image, migration 022 via the init container, both ingress files' `/talks` rule, and the two `PUBLIC_FREE_QUERIES_WEB_*` env values. Waiting on the owner's word.

## §6 Deployed (owner's word "deploy 51", 2026-11-03 16:19Z)

- Image from `3d5d310`; rollback `api-service:pre-issue51` = `sha256:8ffa82457c45…`; DB backup `/root/backups/pre-issue51.dump`. Migration 022 applied by the init container (`schema_migrations` max 022; `collection_query_events.source` present). `gcp-config` gained the two web values and the deployment reads them; `rag-widget-ingress` gained `/talks → api-service` as its first path (the k3s overlay file in the branch matches).
- **Live checks:**
  - `GET /talks` 200 (the SPA).
  - From the Vultr host's IP: searches 1–10 free (`allowance.remaining` 9 → 0), the 11th → 402 `web_allowance_reached` with `sign_in_url=/api/auth/login?returnTo=%2Ftalks` and the sign-in copy. From the lead's IP, a separate counter (distinct `ip_hash`; remaining 9 after one search), so `req.ip` is the real client address.
  - A KubeCon-filtered search returns KubeCon talks with `&t=` locators. Events are recorded with `source` and the `refused` outcome.
  - `/api/auth/login?returnTo=%2Ftalks` → 302 to Auth0 with PKCE.
- **Found:** my first search, 30 s after the pod started, got the allowance-exhausted card because the Redis client was not yet connected (fail-closed, as designed, but the wrong message). Follow-up: https://github.com/randallgann/llmexpert-platform/issues/52.
- **Not verified by the lead:** the signed-in flow (sign-in returning to `/talks?q=…`, a signed-in search keyed to the account, the out-of-credit card) and whether an off-site `returnTo` is dropped after the callback. Covered by tests and the builder's screenshots; the owner checks it in a browser.
- Local Docker hygiene: build cache 2.1 GB and 1.25 GB of volumes pruned; 32 GB free.

## §7 Owner's browser check (2026-11-03): PASSED. Closed.

"It looks good; I asked one of the sample questions, got a response and was able to click the link to take me to the exact moment in that particular YouTube video." Branch pushed; rag-widget `main` = `3d5d310` = live. Next, in the owner's order: #53 (landing section), #52 (the transient-error message), then content pieces linking to /talks.
