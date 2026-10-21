# Issue #33: Dashboard depth: tinted surfaces, glow, layered cards

GitHub: https://github.com/randallgann/llmexpert-platform/issues/33

The owner said (2026-10-21): "when I'm logged into the dashboard it is just a plain black background with white text, like there is
not depth or gradient to make the page look nice… this doesn't look good at all really… the other pages as well, they all follow
this pattern of looking really just flat black and white."

Given three directions, the owner picked "lets go with your recommendation": **direction 1, bring the landing page's depth in.**

## §0 Lead brief

**Repo / branch / base:**
- Repo: `/Users/rgann/source/llmexpert-platform/rag-widget`.
- Branch: `feat/issue33-dashboard-depth`, cut from `origin/main` at `d10aa22`.

**Cause** (lead read, `public/css/main.css`):
- `:root` neutrals are all chroma 0. Background `oklch(0.08 0 0)`, card 0.11, secondary/input 0.14, muted 0.18, border 0.2,
  sidebar 0.1.
- The only depth utility, `.hero-glow`, is used only on the guest sign-in cards.
- The authenticated shell (`src/components/DashboardLayout.tsx`, Catalyst components) renders flat surfaces. Blue (`--primary`,
  hue 250) appears only on buttons and links.
- Reference look: the live landing page, electric-landing-page-template `app/globals.css` (hero glow, blue text gradients) and
  its hero (dot field, blue corner gradient). It is the same design system's dark theme.

**Direction 1, what "done" looks like:**
1. **Tinted neutrals.** Give the neutral tokens a slight blue hue (around hue 250 at low chroma). Separate the surface ladder
   enough to read: background → sidebar → card → popover/raised.
   - Keep the token names. Every page picks it up through the tokens.
   - Text must keep WCAG AA contrast (4.5:1 body, 3:1 large and UI). Check `--muted-foreground` especially.
2. **Backdrop.** A fixed, non-interactive layer behind the main content area: a soft blue radial glow, top-weighted, plus a very
   faint dot or grid texture, in the landing page's vocabulary.
   - It must not scroll-jank or repaint on scroll; prefer `position: fixed` and pure CSS.
   - It must sit under content, so text is never placed on a busy area.
   - Respect `prefers-reduced-motion`. If anything animates, the default is no animation.
3. **Layered surfaces.** Cards, tables and panels get:
   - a hairline border lighter at the top (lit edge, e.g. an inset top highlight);
   - a soft dark shadow;
   - optionally a very subtle vertical gradient.
   The sidebar gets its own subtle gradient and edge, so it reads as a separate plane.
4. **Accent use.** A little more blue where it orients: active nav item, page headings or a header rule, and focus rings. Not on
   body text.
5. **Where to change:**
   - Tokens and a few utilities in `public/css/main.css`.
   - The shared shell and components: `DashboardLayout`, and the Catalyst card/table/heading primitives under `src/components`.
   - Avoid per-page edits unless a page hard-codes `bg-black`/`zinc-950`-style colours that bypass the tokens. The planner lists
     those.
   - No logic, route, API or data change.

**Out of scope:**
- The embeddable widget (`widget/`, `widget-vanilla/`).
- The landing site repo.
- A light theme (the app is dark-only).
- New fonts.

**Owner preview before the full rollout.** After the tokens, backdrop and card treatment land on the shell, the builder captures
screenshots of the Dashboard, the YouTube channels list, a channel detail page, API Transcriptions and Settings. The phone
(390 px) and desktop (1440 px) are both needed. The lead shows them to the owner before review continues. Adjustments are expected;
keep values in tokens so they are cheap to tune.

**Done when:**
- The five pages above show the layered look at both widths, with no horizontal overflow.
- AA contrast is held, and the planner lists the contrast pairs checked.
- No hard-coded flat-black page backgrounds remain in the authenticated app.
- Tests: existing tests stay green. Snapshot or class-assertion updates only where a test pins old classes; list them.
- The bar holds: full jest `--maxWorkers=2` with 0 failed, lint 0 errors with no new warnings over 1167, tsc 0, build.
- Stage named paths only.

**Hard stops:** as in culture. No deploy and no push. The owner sees screenshots before deploy.

## §1 Planner
