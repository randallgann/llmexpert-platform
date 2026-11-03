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
