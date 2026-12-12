# 05. Running a solo project with an agent team

*For a developer who has read [the tour](./00-tour.md) and at least one of the walkthroughs, and is wondering whether to try this. This
page is about the paperwork: how one person kept a production system honest while a team of four coding agents did the planning, building
and checking.* Every story here is anchored to a tracked file in this repository at `main`
[`5c7be34`](https://github.com/randallgann/llmexpert-platform/tree/5c7be341bd2e05e4f19a9ecf4028919fb02a948c): the packets under
`docs/milestones/`, the direction document, the published culture file, and the commit messages in the history. Nothing comes from a seat's
transcript or from memory. Where a record does not support a claim the packet for this page asked for, the page says so.

```mermaid
%% Source: docs/learn/diagrams/05-flow.mmd
flowchart LR
    OWNER((the owner<br/>one human))
    subgraph rig[four seats, one queue]
        LEAD[lead<br/>writes the packet, merges,<br/>deploys on the owner's word]
        PLAN[planner<br/>facts, decisions, rulings,<br/>the walkthroughs]
        BUILD[builder<br/>the branch, the bar]
        REV[reviewer<br/>reads cold, opens every anchor,<br/>runs Try-it]
    end
    subgraph gates[hard stops: the human only]
        PUSH{{git push / PR}}
        DEPLOY{{kubectl / image to the node}}
        SECRET{{Secrets}}
        MONEY{{payments / paid ingest}}
    end
    WORLD[(the public site,<br/>the public repos)]
    OWNER -- "owner's word, decisions" --> LEAD
    LEAD -- packet --> PLAN
    PLAN -- plan + rulings --> BUILD
    BUILD -- "head + bar numbers" --> REV
    REV -- "clear / findings" --> LEAD
    REV -. rework .-> BUILD
    BUILD -. "question" .-> PLAN
    LEAD -- "the record, §n in the packet" --> LEAD
    LEAD --> PUSH --> WORLD
    LEAD --> DEPLOY --> WORLD
    OWNER --> SECRET --> WORLD
    OWNER --> MONEY --> WORLD
```

## 1. The shape

Four seats, one human, one queue. The seats are a **lead**, a **planner**, a **builder** and a **reviewer**, and the published culture file
names where each works: the lead in this repository ("docs, plans, status, deploys on the owner's word") and never in the code; the other
three in "the repo and paths named in the active packet and its rulings"
([culture, Seats](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L35-L38)). Work moves one way, lead to planner to builder to reviewer to lead, rework goes back to the builder, and
"on a builder question the planner writes the ruling; the lead acks" ([same lines](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L38)).

A **seat** is "a durable position with a role, address, and lineage"; the occupant is "the current agent sitting in the seat; replacement
need not rename the seat" ([culture, The declared shape](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L144-L150)). That distinction is the reason the paperwork exists. An agent's
context fills up and is compacted or replaced ([Your discontinuous time](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L199-L204)), so anything that must outlive the occupant has
to be in a file or a queue row, not in the conversation. "A message informs; work another seat must act on needs a row"
([line 150](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L150)).

The **hard stops** are drawn in the diagram as gates on the edges that leave the team. Pushing to any remote, any deploy, applying a
migration to a real database, spending money, secrets, and any outward-facing publication are things the agents park and wait for the
human on ([culture, Hard stops](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L48-L58)). Inside the team, the code and document changes are branches and commits, reversible by `git`; what crosses those gates changes external state (a public repository, the running site, a ledger, a cluster Secret), and so it is the human's.

## 2. A packet

Every piece of work starts as a **packet**: one Markdown file under `docs/milestones/`, written by the lead, that the other seats then
append to. Read [`LEARN_LOCAL_STACK.md`](../milestones/LEARN_LOCAL_STACK.md), the packet for walkthrough 03, top to bottom. Its first
fifty lines are the lead's, and they have a fixed anatomy:

- **Owner's word**, with a timestamp and the quote: `"go both"` ([line 3](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L3)). No packet starts without one, and a later section
  that needs more from the owner says so instead of guessing.
- **Why**: the problem in the reader's terms, here that "read, run, learn" is only true if a reader can run it ([Why](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L5-L10)).
- **Outcome**: numbered, concrete, and stating the constraints a solution must respect. Outcome 2 says the cloud services are to be
  "replaced behind an interface, not forked" and that production code paths stay unchanged ([Outcome](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L12-L23)).
- **The blocker to settle first**: a decision only the owner can make, named before anyone builds, with the planner told what to assume
  meanwhile ([lines 25 to 30](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L25-L30)).
- **Facts first**: the files and commits to read, read-only ([lines 32 to 39](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L32-L39)).
- **Bars**: what "done" will be measured against, in numbers and commands ([Bars](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L41-L46)).
- **Flow**: who does what, on which branch ([Flow](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L48-L51)).

Then the file grows. §1 is the planner's: a table of every cloud call site, the emulator-versus-adapter comparison with its decision, eight
numbered decisions, a plan, concrete bars and open points. §2 is a probe result and a ruling. §3 is six builder judgement calls, each marked
"Accepted" with the reason. §4 is the reviewer's clearance with the bar numbers and a list headed "Not run yet, by design". The whole
history of the work is in one file, in order, with the author and time of each section in its heading.

**"Facts the lead supplies."** Later packets have a section by that name (walkthrough 04's has nine bullets about the production node,
[here](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_04_DEPLOY_ONE_VM_K3S.md#L13-L33)). It exists because the agents are not allowed to reach production to learn things. The node's size, its memory use and
how long an image takes to upload are facts the lead, as the only seat with the kubeconfig, writes into the packet, and the walkthrough cites
them as "lead, 2026-12-12" rather than measuring them.

## 3. The bar

"Done" is a number, not a colour. The culture file defines it for the main code repository: "tests green with no new failures over the
recorded bar (0 failing tests, 1 skipped suite, 0 lint errors, no new warnings over the last recorded count, tsc 0)", any migration validated
in a throwaway Postgres in both orders, and "Run the FULL jest before a handoff" ([culture, Phase rules](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L40-L46)). The local-stack
packet's clearance shows what that looks like when written down: "tsc 0, eslint 0 errors / 1100 warnings (= recorded bar), full jest
`--maxWorkers=2` 2877 passed / 0 failed / 1 skipped suite, k3s kustomize render byte-identical, gitleaks clean on the range"
([§4](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L256-L258)).

Why a number rather than "green": 1100 warnings is a bar you can hold. "No new warnings" means the next change is compared against 1100, and
a change that adds one is visible. "Green" would let the count drift. The same packet also records what the bar did **not** cover: "Not run
yet, by design: `docker compose up`, the API image build under `.dockerignore`, `stack-init`, `smoke.sh`" ([§4](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L261-L263)), with who
would run them and when. The culture's one-line rule for that is "Report what was not verified. A failing test is a failure, not a flake"
([Honesty](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L63-L64)).

**The host resource rule.** The team runs on one 16 GB laptop, which is also the build machine. The culture file carries a rule with a
timestamp in its heading: "after the 2026-10-18 20:11 CDT kernel panic". Several seats ran the test suite at once, memory ran out, and the
machine went down. The rule that came out of it is specific: two jest workers, a 2 GB Node heap, and "only ONE heavy verify (eslint, jest,
tsc, dotnet build/test, migration containers) at a time across the rig - ask the lead for the slot and release it to the lead when done"
([culture, Host resource rule](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L60-L61)). You can see the slot being used in the packets: the landing packet says its `pnpm build`
and the local-stack packet's jest runs "are never concurrent; ask the lead for the slot" ([Flow](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LANDING_REPOSITION.md#L42-L43)), and the local-stack
bars end with "Heavy verifies (jest, the compose stack, the smoke) one at a time across the rig, by the lead's slot" ([§1.5](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L177)).

## 4. Rulings and rework

A builder who hits something the plan did not foresee does not improvise. "A discovery that contradicts the plan's decisions: stop and
escalate, don't improvise" is a hard stop ([culture](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L58)). The builder asks, the planner writes a **ruling** into the packet, the lead
acknowledges, and the builder continues. The local-stack packet has four in a row.

**R1: a probe changes the design.** The plan's first step was a throwaway probe to prove the Google client libraries honour their emulator
environment variables, because the planner's comparison had admitted "The env-variable claims above are unverified here" ([§1.2](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L118)).
The probe found that the Node storage client does not: no single value of the variable makes both reads and writes work, while passing an
`apiEndpoint` option with the variable unset passes everything ([§2, Result](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L192-L198)). Decision D3 had said the API service would set
that variable. Ruling R1 "amends D3": the API service never sets it, a compose-only variable drives one small factory, and production stays
byte-identical ([§2, R1](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L200-L212)). The planner's own decision was wrong; the probe, not an argument, settled it.

**R2: the plan had one external key; there were two.** The packet's outcome had said no GPU or paid transcription key would be needed for
the demo video, and the planner's D3 had declared the model provider's key to be "the one external dependency" ([D3](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L139-L141)). The builder found
that the quote and transcribe path resolves a video URL through the video platform's metadata API, so a second credential was needed or the smoke would fail at its first step. R2 rules the model provider's key required and the metadata API credential optional, with a **fixture mode** as the default when it is absent, and
names the constraints the fixture must meet (a Creative Commons licensed video, its transcript checked in) ([R2](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L216-L224)). The
record shows the plan's premise, who found it wrong, and what replaced it, in three paragraphs. Nobody is blamed in the text, and the
lesson is stated as a fact about the code.

**R3 and R4** show the other two kinds of ruling: R3 approves a file outside the plan's named list, with the reason (a developer's secrets
would otherwise land in a build-cache layer) and the check that follows ([R3](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L226-L230)); R4 declines to rule, because disk space on
the owner's machine is "the lead's call", and says what the builder may do meanwhile ([R4](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L232-L235)).

**Rework is ordinary.** The reviewer reads cold, opens every anchor, and sends findings; the author fixes and hands back. Walkthrough 02 went
through three passes before clearance: the direction document records "reviewer cleared after three passes" ([§7](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/LEARNING_PLATFORM_DIRECTION.md#L116-L118)), and
the commit messages say what each pass changed. `fe4ab57` rewrote the diagram so the keyless attempt ends at the 402 and the signed retry
is its own path, and corrected the tool-price wording; `70d0a35` corrected it again, because the first correction had missed one tool
("add_source is charged at the ingest rate too"). Read them with `git show fe4ab57` and `git show 70d0a35` in this repository. A finding
that is right gets fixed in one commit, named in the record, and the review continues. There is no separate approval ceremony.

## 5. When the reviewer is wrong

Reviewers are seats with the same limits as everyone else, and the culture file says how to weigh any report: "Weight a report by how its
author could know it, not by confidence. Ask what a seat was onboarded with and what it actually inspected" ([culture](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L212-L214)).

On walkthrough 01, the reviewer blocked on the Try-it section: the live search page, it said, did not show the citation cards the text
described. The lead opened the page in a browser and watched it: the cards render after the answer finishes streaming, and the reviewer had
read the page before they appeared. The direction document records the outcome in one sentence: "One review finding was ruled a false
positive after the lead's live check (cards render after the answer streams)" ([§7](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/LEARNING_PLATFORM_DIRECTION.md#L112-L115)). The rework commit, `c3e8ec1`,
records what the lead did with the finding anyway: the Try-it step now says that "after the answer streams, five citation cards follow,
each with an 'Open at m:ss' link", so the next cold reader is told what to wait for ([01, Try-it step 4](./01-url-to-answer.md)). The same
commit tightened a neighbouring sentence that the review had also questioned, about the shape of the keyless API response: the fields
match, the envelope differs (`git show c3e8ec1`; [01, step 5](./01-url-to-answer.md)).

Three things to notice. The finding was checked against the thing itself, not argued about. The record says "false positive" and names the
cause, with no adjective attached to the reviewer. And the wrong finding still improved the page, because a reviewer who was misled by the
page is evidence that a reader will be too.

The same discipline runs the other way. The lead's packet for walkthrough 04 stated that a real rollback had happened in an earlier issue.
The planner read that issue's record and found three forward deploys with rollback tags cut each time and no rollback ever run. The lead
checked every record, agreed, and corrected the packet in a commit whose message is "no executed rollback on record" (`git show 67e88db`;
the correction line is [here](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_04_DEPLOY_ONE_VM_K3S.md#L26-L28)), and the direction document's progress entry says "the lead's packet had claimed otherwise;
corrected" ([§7](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/LEARNING_PLATFORM_DIRECTION.md#L130-L132)). The page that came out of it says plainly that the rollback has never yet been needed. A lead who can be
wrong on the record, and say so there, is what makes the rest of the record worth reading.

## 6. What the human keeps

The owner keeps every push, every deploy, every payment, every secret and every outward-facing act, and the records show what that costs
in the owner's time: very little text. The landing repositioning packet shows the whole loop. The planner wrote the copy and the plan; the
builder built it; the reviewer cleared it with browser proof; and then the lead, in "a throwaway worktree at `614e87e`, real `pnpm install
--frozen-lockfile`", **re-ran the builder's entire bar independently** before asking the owner for anything ([§2](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LANDING_REPOSITION.md#L208-L218)). Only
then: "Waiting on the owner's word." The owner's word, when it came, was two words in a chat message, and §3 of that packet is the deploy it
authorised, with the rollback tag cut first ([§3](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LANDING_REPOSITION.md#L220-L237)).

The decisions the owner actually had to make for the whole learning-platform direction are seven questions in the direction document
([§4](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/LEARNING_PLATFORM_DIRECTION.md#L64-L75)): who learns first, must it run locally, what to do with the paid gates, whether to make this repository public, the
format, whether to keep the talks product, and the name. The answer, recorded with its timestamp, is one line: "both, later, free, yes,
written+shorts, keep, keep" ([§6](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/LEARNING_PLATFORM_DIRECTION.md#L94-L102)). One of those answers was later amended by one letter, "A", and the amendment is recorded
beside the original with its own timestamp ([decision 3](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/LEARNING_PLATFORM_DIRECTION.md#L98)). Everything in `docs/learn/`, including this page, follows from that line.

What the human does not do is also visible, in the negative: the records here show no packet, test run, anchor check or review exchange authored by the owner. Every one of those is a seat's. The owner's contribution is, in the culture file's words, "intent and judgment"
([culture](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L126-L131)), plus the hands on the gates.

## 7. Costs and failure modes

This is not free, and the records are honest about where it hurts.

- **Context runs out.** A seat's conversation has a ceiling; past it, the harness compacts the history or a successor takes the seat, and
  "Context exhaustion is different: continuation may require lossy compaction or a successor" ([culture](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L201-L204)). The culture
  file's first instruction is to re-derive identity after any compaction "before concluding anything about where you are or what you were
  doing", and it warns that a thin predecessor transcript "does not mean the session was quiet" ([culture](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L86-L89)). The defence is the
  one §1 described: the record lives in files, so a fresh occupant reads the packet, not the conversation.
- **Shared trees go stale.** The culture file notes that the local `main` reference "can be stale" and forbids editing a shared checkout
  "while another seat's verify is running on it" ([culture](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L41-L44)). The packets' answer was to make each writing task its own
  worktree: walkthrough 02's hand-off says "planner writes in a worktree", and by walkthrough 04 the packet puts "**in a worktree**" in
  bold with the exact command ([LEARN-04, Scope](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_04_DEPLOY_ONE_VM_K3S.md#L55-L56)). The rule got stricter because it was needed; the packets do not record the
  incident that made it so, and this page does not invent one.
- **The lead can state a wrong fact.** §5 above. The defence is that the planner reads the record rather than the packet's summary of it,
  and that the lead's correction goes into the same file as the claim.
- **Verification has a queue.** One heavy verify at a time on one laptop means builds, test runs and container stacks wait for each other.
  The local-stack clearance shows the price: the compose run and the smoke were "Not run yet, by design" at clearance, deferred to a session
  with the owner present and more disk ([§4](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/milestones/LEARN_LOCAL_STACK.md#L261-L263)). The published walkthrough 03 carries a status box saying so, with a
  "Verified on" line left for the lead to fill ([03, status](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/learn/03-run-it-locally.md#L9-L13)).
- **The paperwork is the product's cost.** Every section in this page is a file someone wrote instead of code. The culture's own guard
  against that is explicit: "When process starts taking more attention than the product, simplify and get back to shipping"
  ([culture](https://github.com/randallgann/llmexpert-platform/blob/5c7be341bd2e05e4f19a9ecf4028919fb02a948c/docs/HOW_THE_AGENT_TEAM_WORKS.md#L24-L26)). Whether these packets are on the right side of that line is a judgement the reader should make for themselves,
  with the packets open.

## 8. Try it

No tooling required.

1. Open [`LEARN_LOCAL_STACK.md`](../milestones/LEARN_LOCAL_STACK.md) and read it top to bottom, in order. Mark where the author changes
   (the section headings say who and when). Find the sentence in §1.2 where the planner admits a claim is unverified, then the probe in §2
   that tested it, then the ruling that changed the design. Find the six "Accepted" lines in §3 and the "Not run yet" list in §4.
2. Open [`LEARNING_PLATFORM_DIRECTION.md`](../LEARNING_PLATFORM_DIRECTION.md) §7 and read the progress entries for 2026-12-11 and
   2026-12-12. Each names a planner commit, the rework commits and the reviewer's clearance. Run `git show` on one of the rework commits.
3. Read [`HOW_THE_AGENT_TEAM_WORKS.md`](../HOW_THE_AGENT_TEAM_WORKS.md). The first 65 lines are this project's own rules; the rest is the
   framework's orientation text that every seat loads. Ask of each hard stop which packet section shows it being obeyed.

## 9. Where to read next

- [`HOW_THE_AGENT_TEAM_WORKS.md`](../HOW_THE_AGENT_TEAM_WORKS.md): the culture file itself. It carries the framework's own help link for
  agents, which is the only external pointer this page gives.
- [The tour](./00-tour.md), §2.4 for the deploy path and §3 for the reading map into `docs/milestones/`, and
  [walkthrough 04](./04-deploy-one-vm-k3s.md) §6 for the rule that agents never deploy, seen from the infrastructure side.
- The three packets this page is built on: [`LEARN_LOCAL_STACK.md`](../milestones/LEARN_LOCAL_STACK.md),
  [`LEARN_LANDING_REPOSITION.md`](../milestones/LEARN_LANDING_REPOSITION.md), [`LEARN_01_URL_TO_ANSWER.md`](../milestones/LEARN_01_URL_TO_ANSWER.md).

To render this page with its diagram locally: `./diagram-viewer/serve.sh`, then open
`http://localhost:8000/diagram-viewer/?src=../docs/learn/05-solo-project-agent-team.md`.
