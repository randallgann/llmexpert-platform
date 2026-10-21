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

## §1 Planner (read-only at rag-widget origin/main d10aa22, 2026-10-21)

### 1.1 Inventory: flat backgrounds that bypass the tokens

**Short answer: there are no hard-coded flat-black page backgrounds.** The flatness comes from the tokens themselves.
- **`main.css` retints the scales.** `@theme` at `public/css/main.css:~95-130` re-points Tailwind's **zinc** and **gray** scales at
  the chroma-0 neutrals: 950 = background 0.08, 900 = card 0.11, 800 = muted 0.18, 400 = muted text 0.6, …
  - So every `dark:bg-zinc-9xx`, `dark:bg-gray-8xx` and `dark:text-zinc-400` in views is already on-token.
  - Retinting the neutral tokens **and those two scales** reaches every page at once.
- **Grep** of `src/views` and `src/components` for `bg-black`, `bg-neutral-`, `bg-slate-`, `bg-stone-`, `bg-[#…]`,
  `bg-[rgb…]`, `bg-[oklch…]`, and for inline `background:` / `backgroundColor:` with hex, rgb or black, finds only **modal scrims**:
  - `bg-black/50` at `DeveloperApiKeys.tsx:300,373,409`, `userApiKeys/index.tsx:395`, `AddContentModal.tsx:264`,
    `ProgrammaticApiKeys.tsx:328,376,417`, `WidgetApiKeys.tsx:236,283,324`, `widgets/index.tsx:492,687,781`;
  - `bg-black/30` at `sidebar-layout.tsx:28`, `stacked-layout.tsx:28`.
  These dim the page behind a dialog. **Leave them**, as they are correct as black-alpha.
- There is no other CSS file (`public/css/main.css` is the only one).
- **What actually paints the page** (`sidebar-layout.tsx`, used by `DashboardLayout.tsx:140`):
  - root `:61`: `dark:bg-zinc-900 dark:lg:bg-zinc-950`;
  - sidebar column `:63`: `dark:bg-sidebar`;
  - the big content panel `:82`: `dark:lg:bg-card dark:lg:shadow-none dark:lg:ring-border`, opaque.
  The panel covers the whole main area at desktop width, so **any backdrop behind it is invisible** unless the panel becomes
  translucent (D2).
- **There is no Catalyst card primitive.** Cards are hand-rolled `div`s in views, e.g. `bg-white dark:bg-zinc-900 rounded-lg border
  …` at `settings/account.tsx:470-473`. Counts of `dark:bg-zinc-900|800` / `dark:bg-gray-800|900` in the five owner pages:
  - `dashboard/index.tsx` 12;
  - `settings/account.tsx` 9, `DeveloperApiKeys.tsx` 4, `billing.tsx` 2;
  - `channels/detail.tsx` 4, `channels/index.tsx` 2;
  - `collections/index.tsx` 1.
  The lit-edge treatment reaches them only by a class on each container (D3).
- **Popovers:** `dropdown.tsx:41` and `listbox.tsx:92` use `dark:bg-zinc-800/75 backdrop-blur-xl`; `dialog.tsx:41` has its own
  panel.
- **Reference correction.** The landing page's depth is not a dot field. It is a masked `bg-primary` corner radial (opacity 0.75)
  plus a `grade.png` texture (`electric-landing-page-template/app/page.tsx`), and `.hero-glow`. `hero.tsx` has no dot or grid code.
  - Don't copy `grade.png`. A new root asset would route to the **frontend** service in prod: the ingress sends only listed static
    paths to api-service (#32 §1.1).
  - Do the texture in pure CSS.

### 1.2 Decisions

- **D1 Tokens: tinted ladder, hue 255, low chroma.** Starting values, tuned at the owner checkpoint. Token names unchanged.
  - Surfaces:
    - `--background` 0.12 0.014
    - `--sidebar` 0.145 0.016
    - `--card` 0.165 0.018
    - `--popover` 0.19 0.018
    - `--secondary` and `--input` 0.20 0.016
    - `--muted` and `--sidebar-accent` 0.23 0.016
    - `--border` and `--sidebar-border` 0.30 0.022
  - Text:
    - `--foreground` and the card, popover and sidebar foregrounds 0.95 0.006
    - `--secondary-foreground` 0.86 0.01
    - `--muted-foreground` **0.70** 0.018 (up from 0.6)
  - Blue tokens: `--primary`, `--accent` and `--ring` stay as they are.
  - The `@theme` zinc and gray retint follows the ladder, same hue:
    - 950 = background, 900 = card, 800 = muted, 700 = border (0.30), 600 ≈ 0.40;
    - **500 = 0.60** (up from 0.5: it is used as text, see 1.3), 400 = muted-foreground (0.70), 300 0.80, 200 0.88, 100 0.95,
      50 0.985;
    - chroma about 0.016 for ≤ 600, about 0.008 for 500–300, about 0.004 above.
  - These are the first knobs to tune at the checkpoint.
- **D2 Backdrop.**
  - Add one `aria-hidden` `div.app-backdrop` as the first child of the `relative isolate` root in `sidebar-layout.tsx:61`, styled in
    `main.css`:
    - `position: fixed; inset: 0; z-index: -10; pointer-events: none`;
    - a top-weighted radial of `--primary` at **≤ 0.15** alpha at its peak (the 1.3 contrast cap);
    - a dot texture `radial-gradient(oklch(1 0 0 / 0.035) 1px, transparent 1px)` at about 24px, faded downward with a
      `mask-image` linear gradient.
  - No animation at all (so nothing to gate on `prefers-reduced-motion`), no image, no `backdrop-filter` on the page panel (it
    repaints on scroll).
  - The root's `dark:bg-zinc-900 dark:lg:bg-zinc-950` becomes `dark:bg-background` so the layer sits on the background.
  - The content panel (`:82`) becomes **translucent**, e.g. `dark:lg:bg-card/70` or a `color-mix` utility, so the glow reads through
    at the top. On phone there is no panel, so the backdrop shows behind content directly.
  - `stacked-layout.tsx` is not used by `DashboardLayout`. Leave it.
- **D3 Layered surfaces: one `.surface` utility in `main.css`.**
  - It sets:
    - the `--card` background with a very subtle top-to-bottom gradient (card to about −0.01 L);
    - `1px solid var(--border)`;
    - an inset top highlight, `inset 0 1px 0 0 oklch(1 0 0 / 0.06)` (the lit edge);
    - a soft shadow, `0 1px 2px oklch(0 0 0 / 0.4), 0 12px 32px -16px oklch(0 0 0 / 0.7)`.
    Values live as custom properties (`--surface-highlight`, `--surface-shadow`) for cheap tuning.
  - A `.surface-raised` variant uses `--popover`.
  - Apply it:
    - the desktop content panel (`sidebar-layout.tsx:82`);
    - the hand-rolled card containers in the **five owner pages** (`dashboard/index.tsx`, `channels/index.tsx`,
      `channels/detail.tsx`, `collections/index.tsx`, `settings/account.tsx` + `settings/components/DeveloperApiKeys.tsx`);
    - `.surface-raised` on the dropdown, listbox and dialog panels (`dropdown.tsx:41`, `listbox.tsx:92`, `dialog.tsx:41`).
  - Class additions only, with no layout change. Other pages get the tint from D1 now and can take `.surface` later.
  - This is the "per-page edit" §0 allows, because those cards are not a shared primitive.
- **D4 Sidebar plane.** The sidebar column (`sidebar-layout.tsx:63`) gets:
  - a subtle vertical gradient (`--sidebar` to about +0.015 L at the top);
  - a right edge, `border-r` `--sidebar-border`, plus a 1px inner highlight.
  The mobile drawer panel (`:34`) gets the same.
- **D5 Accent.** The active nav already has a blue indicator bar (`sidebar.tsx:110-113`, `dark:bg-primary`).
  - Add a faint blue tint to the active item's background: `--sidebar-accent` mixed with about 12% `--primary`, as its own token
    `--sidebar-accent-active` or similar.
  - Focus rings already use `--ring` (blue).
  - **Page-heading accent is deferred to the owner checkpoint.** Don't add one before the owner sees the rest.
  - No blue on body text.

### 1.3 AA contrast pairs (computed in OKLab → linear sRGB, WCAG relative luminance; D1 values)

| Pair | Ratio | Need |
|---|---|---|
| foreground on background / sidebar / card / popover / muted | 17.6 / 17.1 / 16.7 / 16.0 / 14.6 | 4.5 |
| muted-foreground (= zinc-400) on background / card / popover / muted | 7.6 / 7.2 / 6.9 / 6.3 | 4.5 |
| secondary-foreground on secondary | 11.8 | 4.5 |
| zinc-500 text (`dark:text-zinc-500` ×7, `dark:text-gray-500` ×8) on card / background | 4.50 / 4.74 | 4.5 |
| primary-foreground on primary (buttons; unchanged) | 4.52 | 4.5 |
| blue-400 links on card / background | 6.0 / 6.3 | 4.5 |
| ring on card / background (focus, UI) | 5.3 / 5.6 | 3 |
| foreground / muted-foreground / zinc-500 on background + glow peak at 0.15 | 16.1 / 7.0 / 4.36 | 4.5 |
| border on card / background (hairlines) | 1.4 / 1.5 | see note |

**Today's values for comparison:** muted-foreground on card 5.18, on muted 4.76; **zinc-500 text on card 3.41 (fails AA today)**;
border on card 1.13.

Notes:
- **zinc-500 as body text is marginal** even at D1 (4.50 on card, 4.36 at the glow peak).
  - Its uses: `dark:text-zinc-500`/`gray-500` ×15 and `dark:text-zinc-600` ×4 (fails; probably disabled text). The builder lists
    them.
  - Where one is body text sitting over the glow area, move it to `zinc-400`. Where it is disabled or placeholder text it is exempt.
  - The builder re-runs the table on the final tuned values.
- **Hairline borders are decorative** (1.4:1), as today. Controls are identified by their fill and the blue focus ring (≥5.3:1),
  not their border.
  - Raising every border to 3:1 would make the UI bright-lined, against the brief.
  - **Lead's call** whether WCAG 1.4.11 must hold for input borders here. If yes, only `--input`'s border becomes about 0.45 L.
- The builder adds `scripts/contrast-check` **only if trivial**. Otherwise they paste this table recomputed with the same formula in
  the hand-off. The planner's script is in the planner's scratchpad and can be pasted on request.

### 1.4 Tests, bar, checkpoint, files

- **Tests that pin classes:** `widgetsChannelFilter.test.tsx:162,181,194` and `widgetsEmptyState.test.tsx:135` pin
  `border-blue-500`, which is untouched by D1–D5. No test pins `bg-zinc-*`, `bg-card` or `bg-sidebar` (grep of `tests/`). Expect no
  test edits; list any that turn up.
- **Bar:**
  - full jest `--maxWorkers=2` with `NODE_OPTIONS=--max-old-space-size=2048`, 0 failed;
  - lint 0 errors, no new warnings over 1167;
  - tsc 0;
  - `npm run build` 0.
  Heavy-verify slot via the lead. Stage named paths only.
- **Owner checkpoint (from §0).** After D1, D2, D4 and the D3 panel treatment land on the shell, **stop before the per-page `.surface`
  pass**:
  - capture Dashboard, YouTube channels, one channel detail, API Transcriptions and Settings at 390 px and 1440 px;
  - hand them to the lead and wait.
  - Capture method: the builder's choice. The local dev server needs auth, so use the existing compose or dev recipe without real
    secrets (memory `compose-without-real-secrets`), or a mocked-auth harness. Say which.
- **Files:**
  - `public/css/main.css`;
  - `src/components/sidebar-layout.tsx`, `sidebar.tsx` (D5 only if the token is not enough), `dropdown.tsx`, `listbox.tsx`,
    `dialog.tsx`;
  - the five owner pages' card containers (class additions).
  Not `stacked-layout.tsx`, `widget/`, `widget-vanilla/`, chat-copilot, the landing repo, or any logic, route or API code.

**Not verified by the planner:**
- No visual check. The values are computed, not seen.
- Whether every hand-rolled card in the five pages is a single container.
- The zinc-500/600 uses' roles (body vs disabled).
- How the translucent panel looks over the glow at 1440 px.


## §2 Rulings

**R1 (lead's call 2026-10-21 19:52Z, recorded and specified by the planner): form-input borders meet WCAG 1.4.11 (3:1).**
Decorative hairlines on cards and dividers stay at about 1.4:1 (`--border`).
- **The lead's "about 0.45 L" is not enough.** Computed with the §1.3 formula at hue 255, chroma 0.02, a border at
  0.45 / 0.48 / 0.50 / 0.52 L gives:
  - 2.44 / 2.77 / 3.02 / about 3.2 against the input fill (`--input` 0.20);
  - 2.59 / 2.95 / 3.22 / about 3.4 against card;
  - 2.73 / 3.11 / 3.39 / about 3.6 against background.
  The binding pair is border vs the input's own fill.
- **New token `--input-border: oklch(0.52 0.02 255)`** (≥3:1 against `--input` and every surface in D1).
  - `@theme inline` exposes it as `--color-input-border`.
  - Hover is about 0.60.
  - Disabled controls are exempt under 1.4.11 (inactive components) and keep their current, dimmer border.
- **Where today's input borders come from.** Not from the tokens: Catalyst's own alpha white, `dark:border-white/10` (hover `/20`),
  at:
  - `input.tsx:79`;
  - `textarea.tsx:39`;
  - `select.tsx:42`;
  - `listbox.tsx:58` (button).
  Replace those dark classes with the token (`dark:border-input-border`, hover a lighter step). Keep the light-mode classes as they
  are.
- **Hand-rolled inputs** (`<input`, `<select`, `<textarea` with their own border classes) in the five owner pages get the same token.
  The builder greps them and lists them.
- Re-run the 3:1 check on the final values (with the tuned `--input`) in the hand-off.

**Also accepted by the lead (no change to §1):**
- D2's translucent content panel;
- D3's `.surface` class;
- the pure-CSS texture with no asset;
- moving body text over the glow to zinc-400 (§1.3).

## §3 Owner checkpoint (lead, 2026-10-21)

The owner looked at the shell-state screenshots of `62abb76` (in Finder) and said: "yes more glow and depth, about double sounds
good".
- **Glow:** about double the desktop `--backdrop-glow` alpha cap (0.15 → about 0.30). Make the content panel more translucent, so
  the glow reads through on desktop as it already does on phone.
- **Depth:** then the planned `.surface` pass on the five owner pages (lit top edge plus soft shadow), and `.surface-raised` on
  popovers.
- **Keep AA:** recheck the contrast pairs for text over the brighter glow.
- Fresh screenshots of the five pages at both widths go to the owner again before review.

## §4 AA recheck for the doubled glow (planner, 2026-10-21 20:2xZ)

- **Method correction.** §1.3's glow row mixed colours in OKLab. Browsers composite alpha layers in **gamma-encoded sRGB**, so this
  recheck composites that way (encode, blend by alpha, decode, then WCAG luminance).
- **Inputs:**
  - the D1 tokens (background 0.12, card 0.165, hue 255);
  - glow = `--primary` over background at the given alpha;
  - the panel = `--card` at the given opacity over that.

| Text | glow 0.15 | glow 0.30 | 0.30 under card/70 panel | 0.30 under card/50 panel |
|---|---|---|---|---|
| foreground (0.95) | 15.8 | 13.2 | 15.8 | 15.1 |
| muted-foreground / zinc-400 (0.70) | 6.8 | **5.7** | 6.9 | 6.6 |
| zinc-500 (0.60) | 4.6 | **3.9 ✗** | 4.6 | **4.4 ✗** |

**R2 (planner): the doubled glow (peak alpha about 0.30) keeps AA under these conditions.**
- **No body text in `zinc-500` (or `gray-500`, `zinc-600`) over any glow area at any width.** That is the §1.3 move to
  `zinc-400`, now required, not "where it sits over the glow". Placeholder and disabled text stay exempt.
  - With the panel at 50% or less opacity, zinc-500 fails even inside the panel (4.4).
  - So if the builder takes the panel below about 60% opacity, every zinc-500/gray-500 body-text use in the five pages moves to
    zinc-400.
- `foreground` and `muted-foreground` pass everywhere (≥5.7).
- If the owner later wants more than about 0.35 alpha, muted-foreground over bare glow drops toward 5:1. Recheck before going past
  0.35.
- The builder re-runs this table on the final values in the hand-off. The script is at the planner's scratchpad
  `contrast33.py`; the sRGB compositing step is described above.

**R3 (planner, on the builder's proposal, 2026-10-21 20:2xZ): R2 is implemented by a token tune, not per-use moves.** Accepted.
- **The tune.** `--color-zinc-500` goes 0.60 → **0.65** (chroma 0.008). Gray-500 follows it.
- **Builder's settings:** glow 0.30, panel `bg-card/55`.
- **Planner recompute** (sRGB compositing, §4 method): zinc-500 at 0.65 is **4.71** on the bare glow peak, **5.47** on the panel over the
  peak, and **5.96** on card. Every pass is at or above 4.5.
- **Hierarchy.** zinc-400 stays at 0.70, so the hierarchy holds but is closer. The owner judges it in the next screenshots.
- **Why this over per-use moves:** about 85 uses app-wide are covered by one line, on every page and not just the five.
- **Non-text uses of the 500 step** (planner grep at d10aa22) get slightly lighter:
  - `dark:hover:border-zinc-500` ×2 and `dark:hover:border-gray-500` ×1 (hover borders, fine);
  - unprefixed `bg-gray-500` ×9 (e.g. the inactive status dots, which render in this dark-only app);
  - `stroke-zinc-500` ×2 (icons).
  None carries text, so no contrast concern. Watch the status dots in the screenshots.
- **zinc-600/gray-600 text:** 2 uses, both icons (upload-zone disabled, home-view-settings empty state), exempt.
- **Builder-reported at glow 0.30 / panel 0.55:** fg 15.3, muted-fg 6.6 (5.71 bare), blue-400 5.5 (4.72 bare), input-border 3.22.
  Not all recomputed by the planner; zinc-500 was.

## §5 Owner round 2 (lead, 2026-10-21)

The owner looked at the round-2 screenshots of `2c1475b` and said: "approve but make the cards pop more and add the pending chips
and cut off delete".
1. **Cards pop more.** Strengthen `.surface`: a more visible lit top edge, a stronger soft shadow and a slightly lighter card fill
   or gradient, so cards clearly lift off the panel at desktop screenshot size. Keep the values in tokens, keep AA, and give
   `.surface-raised` matching proportions. One more screenshot round goes to the owner before the full bar.
2. **"Pending" chips** (added to #33, follows #30 R1).
   - The YouTube channels list video-count chips still read "Pending: N" (seen in `desktop-channels-top.png`).
   - Apply the owner's rule: "pending" must not suggest selected-for-processing for videos nobody selected.
   - The planner confirms what the count includes (stats query): if it counts all `pending`, the chip reads "Not processed: N".
     If it can separate `waiting_cache`, show "Queued: N" separately.
   - Same label source as `video-processing-status.tsx` where practical. Also check the channel detail stats (`pending` in
     `detail.tsx` stats) for a visible "Pending" label.
3. **Delete clipped.** On the channels table at 1440 px, the Actions column's Delete button is cut off at the table's right edge.
   This is pre-existing and more visible now that the table has a border. Fix the layout so all actions are fully visible at
   desktop width without horizontal page overflow at 390 px: wrap or stack the actions, or let the table scroll inside its card.

## §6 Rulings for owner round 2 (planner, 2026-10-21 21:3xZ, read-only at rag-widget `2c1475b`)

### R4: the "Pending: N" chip reads "Not processed"

**What the count includes today.** Both stats queries in `src/api/controllers/channelController.ts` group only by
`processing_status`:
- `getAllChannels` (`GET /api/channels`, the list chips), around line 105;
- `getChannelStats` (`GET /api/channels/:id/stats`, the detail page), around line 882.

So `pending` is every `pending` row. That includes the `pending` + `processing_stage = 'waiting_cache'` waiters, which
`videoProcessor.ts:116` sets on the dashboard path too, and which `video-processing-status.tsx` already labels "Queued".
The split needs no migration: `processing_stage` is already on `videos`.

**Ruling (corrected: the first version of R4, at `b10d0ed`, split the query. That broke §0's "No logic, route, API or data
change", which the builder caught. It is withdrawn.)**
1. **Frontend only.** The chip at `channels/index.tsx:40` reads **"Not processed: N" in zinc**, shown only when N > 0, which
   matches #30's badge. Use the same label string as `video-processing-status.tsx`. Export it as a constant if that is a
   one-line change; otherwise use a literal with a comment that points at it. No refactor of that component. The `pending`
   field and the type stay as they are.
2. **Known, accepted:** a transient `pending` + `waiting_cache` video is counted under "Not processed" until its cache
   fills, although its own row badge reads "Queued". It is rare and short-lived.
3. **Follow-up (the lead opens it if the owner wants it):** separate a "Queued: N" chip. That needs both stats queries to
   separate `processing_stage = 'waiting_cache'` (no migration; the column exists), a `queued` field on `VideoStats`, and
   counts that **accumulate** (`+=`). Today's code assigns `= count`, which would let split groups overwrite each other.

**Test.** A component assertion, in `tests/unit/components/channelsWidgetsColumn.test.tsx` (it already renders the channels
page) or a sibling: "Not processed: N" renders and no "Pending:" text appears.

### R5: the detail-page stats label

`detail.tsx` fetches the `pending` stat but **never renders it**: no visible "Pending" label. Its header shows only
`Status: {channel.status}` and **"Videos: N" in green**. Green reads as "done" next to a total that includes unprocessed
videos. So the badge goes to **zinc**, matching the list's "Total" chip, and the label stays the same. No other detail-page change.

### Item 3 (Delete clipped) and item 1 (cards pop)

These are layout and token work with no open question. The builder works from §5. If a value choice conflicts with the §1.3/§4 AA
numbers (a lighter card fill under muted-fg or zinc-500 text), ask, and I recompute.

## §7 Owner approval (lead, 2026-10-21)

The owner looked at the round-3 screenshots of `720cd08` and said: "this is good, go ahead and deploy".
- **The deploy word is given.** It applies once the remaining gates pass: the builder's full bar, reviewer clearance and the lead's
  independent run.
- No further owner check is needed unless a gate fails or the code changes visually.

## §7b Planner verification of the builder head `ba36933` (read-only, 2026-10-21 21:4xZ)

- **Ancestry:** `d10aa22` is an ancestor of `ba36933`. There are four commits: `62abb76`, `2c1475b`, `720cd08` and `ba36933`.
- **Scope:** 17 files, +211/-76. `git diff d10aa22 ba36933 -- src/api src/services database` is empty, so there is no
  logic, route, API or data change (§0). Files: `main.css`, the §1.4 components (dialog, dropdown, input, listbox, select,
  sidebar-layout, sidebar, textarea), the owner pages (dashboard, channels list and detail, settings/account,
  DeveloperApiKeys), and the new test `channelsPendingChip.test.tsx`.
- **R6, files outside the §1.4 list, accepted:** `model-selector.tsx` and `system-description-settings.tsx`. Both are
  class-only: card `dark:bg-zinc-900` → `dark:surface`, and the description textarea gets `dark:bg-input
  dark:border-input-border`, which is R1. The channel detail page renders both cards, and it is one of the screenshot pages,
  so leaving them flat would contradict D3 and R1. No logic changed.
- **R4 as ruled:** `channels/index.tsx` now shows "Not processed: N" in zinc, with a comment naming the waiting_cache
  caveat. The test asserts "Not processed: 18" and no `Pending:` text. **R5 as ruled:** the detail "Videos: N" badge is zinc.
- **Item 3:** the description cell is `min-w-0 max-w-xs whitespace-normal` and the chip cell is `max-w-64 flex-wrap
  whitespace-normal`, so the cells wrap and the Actions column is no longer pushed past the edge. I checked this in the
  source only; the screenshots are the evidence.
- **Item 1, AA recomputed on the new card** (`--surface-fill` oklch(0.185 0.02 255), sheen from white 2.5% at the top to
  black 8% at the bottom, gamma-encoded compositing), at its lightest point (top) / flat fill / bottom:
  - fg: 15.27 / 16.11 / 16.30
  - muted-fg and zinc-400: 6.62 / 6.98 / 7.07
  - zinc-500: 5.47 / 5.76 / 5.83

  All pass 4.5:1. This matches the builder's "all pairs pass".
- **Not verified by me:**
  - the jest, lint and tsc bar, which are the builder's and the reviewer's runs;
  - the screenshots at 390 and 1440 px, which go to the owner;
  - Catalyst badge text-on-tint contrast for the zinc "Not processed" and "Videos" badges (that pair is unchanged from #30);
  - the `--surface-edge` top border (non-text, decorative).

## §8 R7: input border corrected (planner, 2026-10-21 22:0xZ; the reviewer's R1 concern)

**The error is mine (R1, §2).** I proved `--input-border` oklch(0.52 0.02 255) against the `--input` fill. But Catalyst
Input, Textarea, Select and Listbox fill with `dark:bg-white/5` (input.tsx:81, textarea.tsx:41, select.tsx:44,
listbox.tsx:60), a translucent white over whatever surface is behind them. The reviewer flagged it, and the builder
confirmed it. I recomputed it the same way (sRGB-encoded compositing, white/5 over each base); the builder's figures match mine to the second
decimal.

The border against the white/5 fill, on each base:

| border L (C 0.02, h 255) | bare glow peak | + backdrop dot | panel (card/55) over glow | surface top | surface fill | popover | card |
|---|---|---|---|---|---|---|---|
| 0.52 (R1) | 2.41 ✗ | — | 2.84 ✗ | 2.82 ✗ | 3.02 | 2.98 ✗ | 3.16 |
| 0.58 (builder's proposal) | 3.10 | **2.81 ✗** | 3.65 | 3.63 | 3.88 | 3.83 | 4.06 |
| **0.60 (ruled)** | 3.37 | **3.05** | 3.96 | 3.94 | 4.21 | 4.16 | 4.40 |

"Bare glow peak" is the phone layout: below lg there is no panel, so an input sits on the backdrop. "+ backdrop dot" adds the
`.app-backdrop` dot texture (white 3.5%, masked to the top 60%), which shows through the translucent white/5 fill. At
0.58 that pixel is 2.81:1, so 0.58 passes everywhere except where a dot lands next to the border.

**Ruling R7.** `--input-border: oklch(0.6 0.02 255)` and `--input-border-hover: oklch(0.68 0.02 255)`. The hover keeps the
0.08 step it had (0.52 → 0.60), and hover is lighter, so it passes wherever the rest state does. This is a token-only change in
`main.css`, with no class change. Disabled stays exempt (`dark:group-data-disabled:border-white/15`, unchanged). The owner
sees it in the next screenshot round. The border is a little more visible than at 0.52, which is the point of 1.4.11.

**Not covered:** the light theme (dark-only per #33 D-rules), the invalid state (red borders, unchanged), and focus rings
(unchanged).

**R7 verified (planner, read-only):** `b8d0d54` has `ba36933` as an ancestor, adds one commit and changes only `public/css/main.css`
(+5/−4): the two tokens as ruled (0.6 and 0.68, C 0.02, h 255) and the comment. No class changes. Not verified by me: the
jest/lint/tsc bar (the reviewer holds the slot) and the screenshots.

## §9 Reviewer clearance and artifacts (planner record, 2026-10-21 22:1xZ)

- **Cleared by review-reviewer at `b8d0d54`.** The artifacts are committed docs-only at `4bcc50e`: 10 files, all under
  `docs/review/issue-33-p1/`. Checked: `b8d0d54` is an ancestor of `4bcc50e`, and no path outside that directory changed.
- **Bar,** run on the baseline `ba36933` in a detached worktree, sequentially:
  - lint: 0 errors / 1167 warnings (the recorded count);
  - jest `--maxWorkers=2`: 2185 passed / 13 skipped / 0 failed, 128 suites passed / 1 skipped;
  - `tsc --noEmit`: 0;
  - build: 0 (three existing webpack size warnings).
  The token-only R7 delta was proven by a rendered fixture instead of a full rerun, on the lead's instruction.
- **Rendered proof:** the real Input, Textarea and Select over `.surface` read 2.921:1 at `ba36933` (the R1 failure). At
  `b8d0d54` they read 4.058, 4.198 and 4.250. The worst-case layering (glow peak plus a dot under the white/5 fill) reads 3.062:1,
  which matches R7's computed 3.05.
- **Not verified, by the reviewer or by me:** the live backend, real authentication, cross-browser rendering, and the jest/lint/tsc
  bar on `b8d0d54` itself (one CSS token change on top of the run at `ba36933`). Page layout rests on the owner's approved screenshots (§7).
- The deploy is the lead's, on the owner's word.

## §10 Lead close and deploy (2026-10-21)

**Close:** at code `b8d0d54`. The reviewer cleared it (artifacts `4bcc50e`).
- **Lead's independent run at `b8d0d54`** (throwaway worktree, NODE_OPTIONS 2048): lint **0 / 1167**, tsc **0**, jest **128 suites passed
  / 1 skipped, 2185 passed / 13 skipped / 0 failed**.
- **Diff `d10aa22..b8d0d54`:** CSS tokens, utilities and class changes in 15 components and views, plus one new test. No API, service,
  data or route change.

**Deploy:** on the owner's "this is good, go ahead and deploy" (round 3). R7's only visible delta, brighter input borders, was told
to the owner in chat. No new screenshot round was requested.
- `api-service` built from `b8d0d54`; the node has `sha256:eddde5649946…`.
- Rollback tag `api-service:pre-issue33` = `sha256:b619a13b3c7d…` (the #30 image).

**Live checks** (owner's Chrome, gannhometech):
- `/dashboard` computes `--background` `oklch(0.12 0.014 255)`, `--backdrop-glow` `oklch(0.55 0.18 250 / 0.3)` and `--input-border`
  `oklch(0.6 0.02 255)`. The layered look is visible, with no horizontal overflow.
- `/channels`: 0 "Pending:" and 3 "Not processed: N" chips (60, 1177, 221). Every Delete button's right edge (1655) is inside its
  table container (1659), so none is clipped.
- **Not checked live:** phone width; the popover and dialog raised surfaces.

**Docker hygiene:** before, images 208.4 MB and build cache 2.111 GB; after, 0 B. **About 2.3 GB reclaimed.** Build worktree removed.
