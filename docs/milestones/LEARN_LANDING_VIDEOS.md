# LEARN_LANDING_VIDEOS — the shorts on llmexpert.io

Owner's word: 2026-12-13 23:18Z "Is there a way we can utilize these videos on the landing page?" and 23:36Z "go landing videos", choosing option A (self-host) with placements 1 (Learn cards) and 2 (hero loop). Placement 3 (Talks shorts beside the search) is a follow-up, not in this packet.

Repo: `llmexpert-platform/electric-landing-page-template` (public as `llmexpert-landing-page`), branch `feat/learn-videos` off `origin/master` (live site is 614e87e). Scope: `components/learn.tsx`, `components/hero.tsx`, a new `components/short-player.tsx`, `public/learn/` (new), nothing else. Static export served by nginx; no server routes.

## Outcome
A visitor sees the architecture-tour short playing (muted, looping, no controls) beside the hero copy, and each of the six Learn cards shows its short with a poster and a play button; clicking plays it inline with sound. Every card still links to its walkthrough on GitHub and, new, to its TikTok post.

## Assets (made by the lead, 2026-12-13, in `~/llmx-pilot/tiktok/488talks/renders/web/`, README there)
Ten 720x1280 h264 mp4s cut before "Links in the comments" plus a 3-second poster jpg each. Only the six `l*` files are in scope here; copy them into `public/learn/` under the same names:

| file | web length | mp4 | walkthrough | TikTok |
|---|---|---|---|---|
| l00-system | 50.3 s | 1.27 MB | 00-tour.md | /@mans.poor.ai/video/7718925652975537422 |
| l01-url-to-answer | 50.5 s | 1.30 MB | 01-url-to-answer.md | /@mans.poor.ai/video/7718920654489177358 |
| l02-mcp-metered | 49.3 s | 1.18 MB | 02-mcp-call-to-metered-query.md | /@mans.poor.ai/video/7718921789698624798 |
| l03-local-stack | 51.3 s | 1.33 MB | 03-run-it-locally.md | /@mans.poor.ai/video/7718926840806526221 |
| l04-deploy-k3s | 50.3 s | 1.24 MB | 04-deploy-one-vm-k3s.md | /@mans.poor.ai/video/7718922831182040334 |
| l05-agent-team | 47.7 s | 1.14 MB | 05-solo-project-agent-team.md | /@mans.poor.ai/video/7718924365449973005 |

Total about 7.5 MB of mp4 plus 240 KB of posters in the image. Posters are the only bytes loaded until a visitor plays.

## Decisions (lead)
- D1 One `ShortPlayer` component: `<video>` with `poster`, `preload="none"`, `playsInline`, 9:16 box, rounded, border like the cards. Two modes: `loop` (hero: `autoPlay muted loop`, no controls, respects `prefers-reduced-motion` by showing the poster only) and `click` (cards: poster + play button; on click, `controls` on, unmuted, plays; only one card plays at a time).
- D2 Learn cards: six entries (add 03, 04, 05 with one-line summaries taken from each walkthrough's first paragraph), grid 1/2/3 columns at phone/tablet/desktop, the player above the title. Two links per card: "Read the walkthrough" (GitHub, as now) and "On TikTok" (the post). The card itself is no longer one big `<a>`, so the player is clickable.
- D3 Hero: l00 as a `loop` player on the right at desktop (max 320 px wide), below the copy at phone widths. Hero copy unchanged. A visible caption under it: "The whole system in 50 seconds" with a link to walkthrough 00.
- D4 No third-party scripts, no TikTok embed, no analytics on play.
- D5 `l03`'s short says its end-to-end run is still pending; that is correct and stays.
- D6 Nothing in `next.config.mjs` or `nginx.conf` changes; nginx serves mp4 with the right type by default. If the builder finds it does not, add `video/mp4` to `types` and record it.

## Bar
`pnpm build` 0, `tsc --noEmit` 0 (baseline is 0), screenshots at 390 and 1440 with no overflow and the hero player visible without scrolling at 1440, every poster and mp4 returned 200 from the static server, the six walkthrough links and six TikTok links present. Reviewer opens the built site in a browser, plays one card with sound, confirms the hero loop plays muted and that only one card plays at a time. Lint, build and screenshot are heavy: ask the lead for the slot.

## Flow
Planner: fill §1 (facts: current `hero.tsx` layout, where the three new summaries come from, any `<video>` typing issue in this Next version), rule on anything above that does not fit the code, then route to the builder. Builder: build, bar, hand to the reviewer. Reviewer: bar + browser. Lead: independent build run, then deploy on the owner's word with a `pre-videos` rollback tag, and record here in §2.

## §1 Planner facts and rulings
(planner, 2026-12-13, read-only: no build, lint or tsc was run; the heavy slot stayed with the lead)

### 1.1 Facts

- **Landing repo state.** `origin/master` is `614e87e` (the live site, LEARN_LANDING_REPOSITION §3); the shared tree is clean on `master`; no worktree exists yet. Next 16.0.10, React 19.2.0, TypeScript 5, `@types/react` 19. `next.config.mjs` sets `output: 'export'`, `trailingSlash: true` and `typescript.ignoreBuildErrors: true`, so `pnpm build` passes over type errors and only the bar's `tsc --noEmit` catches them.
- **`hero.tsx` today** (161 lines): one centred column, `max-w-5xl mx-auto text-center`, inside `min-h-screen flex flex-col`; h1, paragraph, three badges, the ornament row, two `<a>` buttons (tour, `/talks`), then the "Try a Sample Channel" button that opens `DemoModal`, and the `DemoChatPanel` below the column once a channel is chosen. Every block is a `framer-motion` element gated on `useReducedMotion()`. There is no second column and no media.
- **`learn.tsx` today** (83 lines): three hard-coded entries `{file, title, line}`, `grid grid-cols-1 md:grid-cols-3`, and each card is one `<a>` to the GitHub blob. Links are plain `<a>` (static export, D1 of the reposition).
- **The three new summaries** come from each walkthrough's opening italic paragraph on platform `main` `f53a484`:
  - 03 `# 03. Run it locally, without a cloud account`: "the same system as 01, on your laptop: one `docker compose up`, a short YouTube video in, a timestamped answer out, and no Google Cloud project anywhere."
  - 04 `# 04. Deploying to one VM with k3s, and rolling back`: "This page is about the other machine: the one the public reaches." (the manifests, the push script and the deploy ritual; nobody who wrote it logged into the VM).
  - 05 `# 05. Running a solo project with an agent team`: "how one person kept a production system honest while a team of four coding agents did the planning, building and checking."
- **`<video>` typing and SSR in this React.** `@types/react` 19 types `autoPlay`, `muted`, `loop`, `playsInline`, `poster`, `preload` and `controls` on `VideoHTMLAttributes`; nothing needs a cast. The old React defect where `muted` was never written into server HTML (so a static page could not autoplay before hydration) is fixed in 19.2: `react-dom-server` pushes `muted` as a boolean attribute (`react-dom/cjs/react-dom-server.browser.production.js`, the `case "muted"` beside `autoFocus` and `multiple`). The exported HTML will carry `autoplay muted loop playsinline`.
- **Assets** at `~/llmx-pilot/tiktok/488talks/renders/web/`: the six `l*` pairs exist with the packet's names; `ffprobe` gives h264 yuv420p 720x1280 + aac, durations 47.7 to 51.3 s, 1.17 to 1.36 MB each (7.64 MB of mp4, 248 KB of jpg). The four `s*` pairs stay out of scope.
- **nginx.** `nginx:alpine`'s stock `/etc/nginx/mime.types` line 89 is `video/mp4 mp4;`, so D6 holds and `nginx.conf` stays as it is. Two side facts, not changes: the long-cache `location` regex lists `jpg` but not `mp4`, so posters get `Cache-Control: immutable` and the mp4s get nginx's default (no explicit cache header); `gzip_types` does not include video, which is right. `X-Content-Type-Options: nosniff` is harmless with the correct type.
- **Image size.** The Dockerfile copies the repo then `pnpm build`, and `public/` lands in `out/`; `.dockerignore` excludes `*.md`, not media. The image grows by about 7.9 MB.
- **`lucide-react`** ships `Play` and `Pause` icons; `Button` from `components/ui/button` and `useReducedMotion` from `framer-motion` are already in use in both files.

### 1.2 Rulings (where a decision above meets the code)

- **R1 Hero layout.** Below `lg` nothing moves: the column stays centred and the `loop` player sits after the sample-channel button, centred, `w-48` (192 px, so it does not push the fold). From `lg` the column becomes a two-column grid, `lg:grid lg:grid-cols-[minmax(0,1fr)_320px] lg:gap-12 lg:items-center lg:text-left`, with the badge and button rows getting `lg:justify-start`; the player fills the 320 px column. The copy's words are unchanged (D3); only its alignment changes at desktop, because centred copy beside a right-hand video reads as a mistake. `max-w-5xl` becomes `max-w-6xl` so the copy keeps its measure. The `DemoModal` and `DemoChatPanel` are untouched.
- **R2 Caption.** Under the hero player: `<p>` "The whole system in 50 seconds" and an `<a>` "Read the tour" to `TOUR_URL`, `text-sm text-muted-foreground`, centred under the player at every width.
- **R3 `ShortPlayer` props.** `{src, poster, title, mode: 'loop' | 'click', active?, onActivate?, onEnded?}`. It renders a `div` `aspect-[9/16] rounded-2xl border border-border bg-card/50 overflow-hidden` with the `<video>` inside at `w-full h-full object-cover`, `aria-label={title}`, `preload="none"`, `playsInline`. Nothing else from `components/ui` is needed except `Button` for the play control.
- **R4 Loop mode and reduced motion.** Read `useReducedMotion()`; while it is `true` render the same `<video>` with `poster` and without `autoPlay`/`loop` (the poster shows, nothing moves, no bytes beyond the jpg). Otherwise `autoPlay muted loop`, no `controls`. Do not call `play()` from an effect; the attributes are enough now that `muted` is in the HTML (1.1).
- **R5 Click mode and "one at a time".** `Learn` owns `const [playing, setPlaying] = useState<string | null>(null)` and passes `active={playing === file}` and `onActivate={() => setPlaying(file)}`. The player shows the poster with a centred round `Button` (`Play` icon, `aria-label` "Play {title}") until `active`; on click it calls `onActivate`, then in an effect on `active`: `true` sets `controls`, `muted = false` and calls `play()` (inside the click gesture chain, so sound is allowed); `false` calls `pause()`, resets `currentTime = 0` and drops `controls`, so the poster returns. A seventh prop `onEnded?: () => void` is wired to the video's `onEnded`; `Learn` passes `() => setPlaying(null)` so a finished card returns to its poster.
- **R6 Cards.** The `<li>` becomes a `div` with the card classes (no outer `<a>`), children in order: `ShortPlayer` (click mode), `BookOpen` icon, title, line, then a `div` with two `<a>` links: "Read the walkthrough" to `${LEARN_BASE}${file}` and "On TikTok" to `https://www.tiktok.com/@mans.poor.ai/video/<id>`, both plain `<a>` with the `text-primary hover:underline` treatment of the index link. The grid is `grid-cols-1 sm:grid-cols-2 lg:grid-cols-3`. Entry shape gains `short` (slug) and `tiktok` (id).
- **R7 Titles for the three new cards**, from the h1s: "03. Run it locally, without a cloud account", "04. Deploying to one VM with k3s, and rolling back", "05. Running a solo project with an agent team". Lines (from 1.1, trimmed to one sentence each):
  - 03: "The same system as 01 on your laptop: one docker compose up, a short video in, a timestamped answer out, no cloud project anywhere."
  - 04: "The other machine, the one the public reaches: the manifests, the push script, the deploy ritual and the rollback that has not yet been needed."
  - 05: "How one person kept a production system honest while four coding agents did the planning, building and checking."
- **R8 Asset copy.** `cp` the twelve `l*` files from the renders directory into `public/learn/` unchanged; no re-encode. `src="/learn/<slug>.mp4"`, `poster="/learn/<slug>.jpg"` (absolute paths work under `trailingSlash`).
- **R9 Not in scope, left as found.** No mp4 cache header in `nginx.conf` (D6); no `<track>` captions (the shorts carry burned-in captions per the lead's renders; the builder should confirm on one poster and say so in the hand-off); no change to `app/page.tsx`.

### 1.2a Amendments (builder findings, 2026-12-13 23:42Z)

- **R5a Returning to the poster.** `currentTime = 0` does not bring the poster back: a video that has played shows its current frame, not the poster. When a card stops, the player calls `pause()` then `load()`; with `preload="none"` the reload fetches nothing and the poster returns. Accepted, replaces the `currentTime = 0` step in R5.
- **R4a Reduced motion in loop mode.** The static HTML autoplays before hydration knows the visitor's `prefers-reduced-motion`, so the loop player applies the same `pause()` + `load()` reset once `useReducedMotion()` reports `true`. Accepted as the one effect allowed by R4; it stops motion, it never starts it.
- **R9 confirmed.** The `l02` poster shows a burned-in caption (builder).

### 1.2b Ruling R4b: no video bytes for reduced-motion visitors (reviewer hold, 2026-12-13 23:53Z)

The reviewer's Chrome run at `dcc3cc2` with `prefers-reduced-motion: reduce` saw the hero end on its poster, but two requests for `/learn/l00-system.mp4` went out before hydration ran the R4a reset. The Assets section's "posters are the only bytes loaded until a visitor plays" and D1's poster-only promise stand; R4 and R4a are the part that bends.

- **R4b.** The loop player's markup carries no `autoPlay` and no `loop`: `<video preload="none" poster muted playsInline>` only, so the exported HTML fetches nothing. One effect, keyed on `useReducedMotion()`, runs when the value is exactly `false` (not `null`, which is the pre-hydration state): it sets `loop = true` and calls `play()`, catching a refusal and leaving the poster. A muted `play()` from script is allowed by every autoplay policy. When the value is `true` the effect does nothing, and the R4a reset is no longer needed and is removed.
- **Cost accepted.** A visitor with scripts off sees the poster, not the loop; the site already renders its hero through client-side motion, so that visitor is not worse off. A visitor who allows motion sees the poster for the hydration interval before the loop starts; the poster is the 3-second frame, so the hand-off is quiet.
- **Bar addition.** The reviewer's reduced-motion run must show zero requests for any `/learn/*.mp4` with no click, and the motion-allowed run must show the hero playing muted with no controls, as before.
- R5a is unchanged: click mode still uses `pause()` + `load()` to return to the poster.

### 1.3 Not verified here
- `tsc --noEmit` baseline 0 is the packet's figure; I did not run it (heavy slot). Any new error the builder meets in `short-player.tsx` is theirs to fix within scope.
- Whether the shorts have burned-in captions (R9).
- Browser behaviour of `autoPlay` with `preload="none"`: the HTML spec lets autoplay override the preload hint, and that is what the reviewer's browser check proves or disproves.

## §2 Record
- 2026-12-13 23:45Z builder head dcc3cc2; reviewer held on R4 (reduced-motion visitors fetched the hero mp4 before hydration). Ruling R4b: loop starts from an effect, no autoplay markup. Rework adcbd46.
- 23:59Z reviewer clear at adcbd46: build + tsc pass; reduced-motion context fetches zero mp4s (poster only); no-preference fetches the hero once, muted and looping; card click plays unmuted with controls, switching cards resets the previous one; no overflow at phone width. Evidence docs/review/learn-landing-videos/ (untracked).
- 00:0xZ lead independent run at adcbd46: tsc 0, pnpm build 0, out/index.html has 6 /learn/*.mp4, 6 TikTok links, 6 walkthrough links, 0 "autoplay"; out/learn has 12 files (7.6 MB mp4 + 248 KB jpg). Deploy: waiting on the owner's word.

## §3 Deployed (lead, 2026-12-14)

Owner's word: "deploy landing" (Slack, 2026-12-14 00:39Z).

- Image: `llmexpert.local/frontend:latest` built `--platform linux/amd64` from landing `adcbd46` (the reviewed head; the worktree's extra commit 4d011ba was a review note only, code byte-identical), digest `sha256:fadd3644da6a…`. Local smoke on the image: 6 `/learn/*.mp4` links, 6 TikTok links, 0 `autoplay`, 0 "Get Early Access"; mp4 and jpg served with the right types.
- Rollback tag on the node: `frontend:pre-videos` = `sha256:0127e31e0362…` (the previous `latest`, the 2026-12-12 repositioning build).
- Push: `k3s-push-image.sh llmexpert.local/frontend:latest frontend`; rollout complete; pod `frontend-7d476f7884-jjmzf` Running; node `frontend:latest` digest matches the build.
- Live check: `https://llmexpert.io/` has 6 video sources, 6 TikTok links, 6 walkthrough links, 0 `autoplay`, the hero caption present; `/learn/l00-system.mp4` 200 video/mp4 1,301,824 bytes, range request 206; `/talks` 200.
- Landing repo: `master` fast-forwarded to `adcbd46` and pushed to `origin`; gitleaks clean over 614e87e..adcbd46; worktree and branch removed.
- Local Docker cleanup: built tag removed, builder prune 819 MB, unused volumes and `postgres:15` (pulled by the EVAL_FIX_1 migration check) removed. The Docker VM disk file (3.5 GB) does not shrink on its own; disk free on the Mac is tight and is the owner's to widen.

Rollback: `ssh root@llmexpert.io 'k3s ctr -n k8s.io images tag llmexpert.local/frontend:pre-videos llmexpert.local/frontend:latest'`
then `kubectl -n rag-widget rollout restart deployment/frontend`.
