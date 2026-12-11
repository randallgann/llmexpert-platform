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
