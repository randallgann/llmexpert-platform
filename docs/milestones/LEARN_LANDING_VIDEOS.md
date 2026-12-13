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
(planner)

## §2 Record
(lead)
