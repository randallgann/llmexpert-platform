# LEARN-05: "Running a solo project with an agent team" (week 6 of the learning-platform plan, pulled forward)

**Owner's word:** `docs/LEARNING_PLATFORM_DIRECTION.md` §6 (2026-12-11, "yes" to publishing the packets and the OpenRig culture) and §5 week 6.
Follows LEARN-00 §5 and the published culture file `docs/HOW_THE_AGENT_TEAM_WORKS.md`.

## Why

This repo holds 50+ packets written for a four-seat agent team (lead, planner, builder, reviewer) over 2026, with the bars, rulings, rework
and deploy records that came out of them. Nobody else publishes the paperwork. The useful lesson is not "agents wrote the code" but how one
person kept a production system honest while they did: named scope, a recorded bar, an independent reviewer who opens every anchor, hard
stops on push/deploy/secrets/money, and a lead who says "I was wrong" in the record when a fact check lands (LEARN-04, 2026-12-12).

## Three real packets to teach from (planner: read these fully; anchor every claim)

1. `docs/milestones/LEARN_LOCAL_STACK.md`: a feature packet end to end. Lead packet → planner §1 (emulators vs adapter table) → builder probe →
   planner rulings R1-R4 (a probe result changing the design; a conflict between the lead and the planner settled in the planner's favour) →
   §3 builder judgement calls accepted → §4 reviewer clear with the bar numbers and what was NOT run (P3 owner-attended). Shows the heavy-verify
   slot rule and why (`HOW_THE_AGENT_TEAM_WORKS.md`, host resource rule).
2. `docs/milestones/LEARN_LANDING_REPOSITION.md`: a small change through the same gate, then §3 the deploy on the owner's word with a rollback
   tag. Shows that the lead re-runs the builder's bar independently before asking the owner.
3. `docs/milestones/LEARN_01_URL_TO_ANSWER.md` and the direction doc §7 entry for LEARN-01: a reviewer block on the live site that the lead
   checked in a browser and ruled a false positive, and the precision finding that survived. Shows how a wrong finding is handled without
   blame. (The 2026-12-11 exchange is recorded in §7 of `LEARNING_PLATFORM_DIRECTION.md`; the planner cites that.)

Also cite: the LEARN-04 packet correction (`LEARN_04_DEPLOY_ONE_VM_K3S.md`, "Correction (planner fact check)") as the fact-check example.

## Outcome

`docs/learn/05-solo-project-agent-team.md` plus `docs/learn/diagrams/05-flow.mmd`, ~2,200-3,000 words, for a developer thinking of doing this:

1. **The shape.** Four seats, one human, one queue. Diagram: owner ↔ lead → planner → builder → reviewer → lead, with the hard stops drawn as
   gates on the lead→world edges (push, deploy, secrets, money). What a seat is (durable address, replaceable occupant) in one paragraph.
2. **A packet.** Anatomy using the LEARN_LOCAL_STACK packet: owner's word, why, outcome, facts the lead supplies, scope and bars. Why "facts the
   lead supplies" exists (agents must not reach production to learn them).
3. **The bar.** What "done" means here (tests at the recorded count, lint, tsc, migrations both ways, FULL jest before handoff) and why a number
   is better than "green". The host resource rule as the story of the kernel panic of 2026-10-18.
4. **Rulings and rework.** Builder question → planner ruling → lead ack. R2 (YouTube key optional) as the example of the lead being overruled on
   the record. The reviewer's three passes on LEARN-02 as ordinary rework.
5. **When the reviewer is wrong.** The LEARN-01 false positive: what the lead did (checked the live page itself), what it said, what stayed.
6. **What the human keeps.** Every push, deploy, payment, secret, and anything outward-facing; the decision list the owner actually answered
   ("both, later, free, yes, written+shorts, keep, keep") as the example of how little text that takes.
7. **Costs and failure modes.** Honest: compaction and handovers, the planner at 85% context, stale shared trees (the LEARN-01 branch mix-up
   and the worktree rule that came from it), stalled queue rows, and a lead that can state a wrong fact (LEARN-04).
8. **Try it.** Read one packet top to bottom with its direction §7 entry; then the published culture file. No tooling required.
9. **Where to read next:** the culture file; LEARN-00 §5; the OpenRig docs link only if the culture file already carries one (no new external
   links without the lead).

## Scope and bars

- Repo `llmexpert-platform`, branch `learn/05-solo-project-agent-team` off current `main` in a worktree (`../lp-learn05`). Files: the two above.
- Anchors: this repo's `main` at the head you branch from; name it in the doc's preamble. Every anchor resolves; the reviewer opens every one.
- No seat transcripts, no queue ids, no secrets, no personal emails, no server IP. Quote packet text only from tracked files.
- Name no vendor product beyond what the culture file already names. Describe the owner as "the owner".
- Reviewer reads cold and checks each story against the cited packet section; a story the record does not support is a block.
- At merge (lead): viewer DOCS entry, tour §3 reading-map link, direction §7 line.
