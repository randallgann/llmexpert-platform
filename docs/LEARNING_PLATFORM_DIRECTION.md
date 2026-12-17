# New direction: LLMExpert as a learning platform (planning draft)

**Owner (2026-12-11, Slack):** "rather than trying to make a money making thing I want to make it a learning platform … our goal should
be not to monetize but to teach … position this platform as something that will help me learn as a professional software developer and
I can share with the community to help them learn these technologies as well."

**Status:** draft for the owner's decisions (§4). Nothing below is built or changed yet.

## 1. What we actually have to teach

The honest inventory, from the repos as they stand on 2026-12-11:

| Area | What is real and running | Where it lives |
|---|---|---|
| Cloud hosting | Single-VM k3s, ingress-nginx, cert-manager, Kustomize overlays (production, k3s), image push without a registry, rollback tags, a recorded deploy per change | `rag-widget/kubernetes/`, `scripts/production/`, 49 milestone packets with deploy checklists |
| Service segregation | 5 services: Express API + dashboard, .NET Semantic Kernel chat, Python transcription worker, Next.js static landing, APISIX gateway + MCP shim; Postgres, Qdrant, Redis; Pub/Sub + GCS between them | `rag-widget`, `chat-copilot`, `video-processing-service`, `llmexpert-landing-page` |
| RAG | Ingest (yt-dlp, Whisper, chunking, embeddings), Qdrant collections with a strict name resolver, citations with timestamps, public collections, a growing talk corpus | `rag-widget/src/services`, `chat-copilot`, `SK_QDRANT_DATA_FLOW.md`, `WIDGETS_VS_CHANNELS.md` |
| AI integration | Semantic Kernel, Kernel Memory, an MCP server over a versioned REST API, agent-facing `/v1` with scopes and rate limits | `mcp-shim/`, `openapi/openapi-v1.yaml`, `M4_MCP_SHIM` |
| API product patterns | API keys, scopes, prepaid balance, repricing, x402 USDC pay-per-call on Base, Stripe test mode, APISIX 429 pregate | `TRANSCRIPTION_API_PLAN.md`, T1–T4 packets, ISSUE_16, ISSUE_34 |
| Auth | Auth0 PKCE, authenticated fetch passthrough, websocket scoping | `docs/PKCEImplementation.md`, ISSUE_6 |
| Process | A planner/builder/reviewer agent team with written packets, bars, rulings and deploy records for every change since October | `docs/milestones/`, `CLAUDE.local.md` |

Two things stand out. First, the richest teaching material is **not** the code, it is the paper trail: 49 packets that show how each change was
specified, built, verified and shipped. Nobody publishes that. Second, the corpus we already serve, conference talks about cloud, Kubernetes,
AI engineering and RAG, is **about the same technologies the platform is built with**. The product can be its own study guide.

## 2. Three ways to read "learning platform"

**A. The open production system (the code is the curriculum).** Position the repos as a real, running system you can read end to end:
an architecture tour, "follow one request" walkthroughs (a YouTube URL becomes a timestamped answer; an MCP tool call becomes a paid query),
ADRs for the decisions already made, and the packets as worked examples. Learners read, run it locally, and change it.

**B. The product as the study tool (the content is the curriculum).** Keep the Talks search and the channel RAG, aim them at learning:
curated collections per topic (Kubernetes, RAG, agents), "ask the talks" as the way to study a technology, your own notes as a collection.
The code stays mostly as it is.

**C. Learn in public (the journey is the curriculum).** You study one pattern a week on the live system, write or record what you learned,
link to the exact code and the exact talk. The TikTok series, a blog, GitHub Discussions. The repos are the reference, the posts are the
product.

These are not exclusive. The recommendation is **A as the spine, C as the cadence, B as the live example**: every week one pattern gets a
written walkthrough in the repo (A), a short post or video pointing at it (C), and a "what the conferences said about this" link from the
talks corpus (B). That uses everything already built and produces a durable artifact each week.

## 3. What changes if we go that way

- **Positioning.** llmexpert.io stops selling "AI chat widget" and "pay per call" and says what it is: a production RAG platform you can
  read, run and learn from. Landing page rewritten around the tour, not pricing.
- **Monetization code stays as teaching material, not as a gate.** x402, prepaid balances, API keys and APISIX rate limits are some of the
  best material we have ("how to meter and bill an API", "micropayments for agents"). Decision needed on whether any paid gate stays on.
- **The platform repo goes public** (currently private). It holds the plans, packets, contracts and deploy records, which is the part
  worth reading. Needs the same scrub the three service repos got on 12-10/11 (secrets, emails, the server IP, internal folders), plus a
  decision on `CLAUDE.local.md` and the OpenRig culture file (either published as "how the agent team works" or kept out).
- **Runnable locally.** For "run it" to be true we need one `docker compose up` (or a k3d script) that brings up Postgres, Qdrant, Redis, the
  API, the chat service and the worker. The blocker is GCP Pub/Sub and GCS between services. Options: the Pub/Sub emulator, or a small
  local-queue adapter. This is the one real engineering project in the plan and should be the first packet.
- **Docs reshaped, not rewritten.** `rag-widget/docs` has 76 files, many describing earlier versions (GKE, Minikube, the old VKE). A curated
  `docs/learn/` index with the tour, the walkthroughs and the ADRs, and the rest marked historical.
- **Cost.** Teaching does not need the VM to shrink, but it should stop needing Auth0, Stripe and GCP for a reader. Keep the live site as the
  reference deployment while the local path exists; revisit the $40/mo VM and GCP spend after.
- **The agent-team process becomes a topic.** The packet format, bars, rulings and deploy records are a reproducible way to run a solo
  project with agents. That is a learning track of its own, and the one nobody else can offer.

## 4. Decisions only the owner can make

1. **Who learns first.** You, by studying your own system one pattern a week, or the community, by reading a finished tour? This sets
   whether we start with walkthroughs (for you) or with a polished landing and index (for them).
2. **Must it run locally?** If yes, the Pub/Sub replacement is the first packet and a month of work. If "read and watch" is enough for now,
   it moves later.
3. **Paid gates.** Switch everything to free (keep the code, drop the enforcement), or keep x402 live as a working demo of agent
   micropayments?
4. **Make `llmexpert-platform` public?** Including packets, `CLAUDE.local.md` and the OpenRig culture, or packets only?
5. **Format and cadence.** Written walkthroughs in the repo, TikTok/YouTube shorts, a longer blog, or all three? How many hours a week?
6. **Keep the Talks product?** As the "ask the conferences" companion to each walkthrough (recommended), or retire it?
7. **Name.** LLMExpert reads as a vendor. Keep it, or rename the learning track (the domain can stay).

## 5. First six weeks, if the answers are roughly "both, yes later, free, yes, written + shorts, keep, keep"

| Week | Deliverable | Who |
|---|---|---|
| 1 | Architecture tour (`docs/learn/00-tour.md`): the request paths, one diagram per service boundary, links into code | lead + planner |
| 1 | Platform repo scrub and go-public checklist (same bar as the service repos) | lead, owner flips visibility |
| 2 | Walkthrough 1: "A YouTube URL becomes a timestamped answer" (ingest → chunks → Qdrant → citation) | planner writes, builder adds code anchors |
| 2 | Landing page: hero and nav say "read, run, learn"; pricing section becomes "how the API is metered" | builder (landing repo) |
| 3 | Walkthrough 2: "An MCP tool call becomes a paid query" (gateway, scopes, balance, x402) | planner + builder |
| 3–4 | Packet: local stack without GCP (Pub/Sub emulator or queue adapter), `docker compose up` to a working chat | builder + reviewer |
| 5 | Walkthrough 3: "Deploying to one VM with k3s, and rolling back" from the deploy records | lead |
| 6 | Walkthrough 4: "Running a solo project with an agent team": packets, bars, rulings, with three real packets as examples | lead |
| each week | One short (TikTok/YouTube) per walkthrough, "what the conferences said" link from the talks corpus | owner + lead |

Each walkthrough is a packet with its own bar: code anchors verified at a named commit, a reader can follow it without us, and the reviewer
reads it cold.

## 6. Owner decisions (2026-12-11 20:25Z, Slack): "both, later, free, yes, written+shorts, keep, keep"

1. Both learn: walkthroughs written for the owner's own study, published for the community as they land.
2. Local-without-GCP stack: later (weeks 3–4 in §5), not first.
3. Paid gates: all free. Metering, x402 and billing code stays as teaching material; enforcement off. **Amended 2026-12-11 21:26Z (owner: "A"):** enforcement stays on for now and the walkthroughs describe it as a working demo; switching it off is deferred, no packet.
4. `llmexpert-platform` goes public, packets and OpenRig culture included, after the scrub (§5 week 1).
5. Format: written walkthroughs in the repo plus shorts (TikTok/YouTube), one pattern a week.
6. Talks product stays as the "what the conferences said" companion.
7. Name stays LLMExpert.

§5 is now the plan. Week 1 packets: the architecture tour and the go-public scrub.

## 7. Progress

- **2026-12-11** Repo scrubbed, pushed and made public (`docs/milestones/GO_PUBLIC_PLATFORM_REPO.md`). **LEARN-00 architecture tour** merged:
  `docs/learn/00-tour.md` + `docs/learn/diagrams/00-system.mmd` (planner 0d648c4, review rework 66a0663, reviewer cleared: 82 anchors
  resolve at the four current repo heads, diagram renders, 2,157 words). In the viewer as the first entry. LEARN-01 packet written, starts
  now.
- **2026-12-11** **LEARN-01 "A YouTube URL becomes a timestamped answer"** merged: `docs/learn/01-url-to-answer.md` + `diagrams/01-url-to-answer.mmd`
  (planner 1c72161, rework c3e8ec1/b56f42a, reviewer cleared: 106 anchors resolve, sequence diagram renders, Try-it steps run live without an
  account, 2,225 words). One review finding was ruled a false positive after the lead's live check (cards render after the answer streams). In
  the viewer as the second entry; linked from the tour's reading map. Next: LEARN-02, an MCP tool call becomes a metered query (direction §5 week 3).
- **2026-12-11** **LEARN-02 "An MCP tool call becomes a metered query"** merged: `docs/learn/02-mcp-call-to-metered-query.md` + its sequence
  diagram (planner a1299ed, reworks fe4ab57/70d0a35, reviewer cleared after three passes: 86 anchors at c3cbbbd, price inventory matches
  `mcp-shim` tools.ts, Try-it runs keyless, nothing paid, 2,6xx words). §4 states the owner's choice A: gates stay enforced as the live demo.
  Week 3's walkthrough is done; the local-without-GCP stack (direction §5 weeks 3–4) and the landing repositioning (week 2) remain, both
  waiting on the owner's go.
- **2026-12-11** **LEARN-03 "Run it locally, no cloud account"** merged: `docs/learn/03-run-it-locally.md` (planner a0e1c7b, rework 607f77e,
  reviewer cleared: 46 anchors at rag-widget `feat/local-stack` 68321a2, 1,855 words). Its status box says the compose run and smoke are not
  yet executed; P3 (owner-attended) updates it. The code branch is cleared for review but **not merged or pushed** until P3 passes, so the
  doc's GitHub links to it 404 until then. Landing repositioning: reviewed, lead run passed, waiting on the owner's deploy word.
  chat-copilot going public: audit done (`GO_PUBLIC_CHAT_COPILOT.md`), waiting on the owner's key rotation and go.
- **2026-12-12 — Landing repositioned, live.** Owner said "deploy landing"; frontend from landing `614e87e` deployed with rollback
  tag `frontend:pre-learn-landing`; landing `master` pushed to match. Record: `docs/milestones/LEARN_LANDING_REPOSITION.md` §3.
  Owner also decided: local-stack P3 run waits until they say they are ready; TikTok renders wait (owner wants to try a new OpenAI
  model for them, groundwork requested); agent seats stay on the Mac, no separate VM.
- **2026-12-12 — LEARN-04 published:** `docs/learn/04-deploy-one-vm-k3s.md` + `diagrams/04-deploy.mmd`. Planner 07b1603, reviewer rework
  51b1272 (LEARN-03 service count), cleared, lead merge. 49 anchors at rag-widget `c3cbbbd`; §5 states plainly that the rollback has never
  yet been run (the lead's packet had claimed otherwise; corrected 67e88db). Next: LEARN-05, the agent-team walkthrough.
- **2026-12-12 — Incident record (lead), so later pieces can cite them.** Three things that happened while writing LEARN-00..05 and were not
  in any tracked file until now: (a) 2026-12-11, the planner checked out `learn/00-tour` in the shared llmexpert-platform tree, so the lead's
  LEARN-01 packet commit landed on that branch and a `git push origin main` pushed nothing; merged with the tour, nothing lost, and the
  worktree rule in every later packet came from it. (b) 2026-12-11 22:00Z, the planner reported 74% context and announced a planned handover
  at ~85%; it was not needed that day. (c) 2026-12-11 21:57Z, the daemon flagged a planner row as stalled 13 minutes after pickup; the work was
  done, the row had been left open; closed with a handoff target. Also: the LEARN-05 packet mis-described ruling R2 as a lead-vs-planner
  overruling; it was a one-key premise (lead Outcome 1, planner D3) the builder found wrong. The planner wrote LEARN-05 to the record and
  not to the packet, which is the rule.
- **2026-12-12 — LEARN-05 published:** `docs/learn/05-solo-project-agent-team.md` + `diagrams/05-flow.mmd`. Planner c661d9e, rework 6d816dc,
  cleared, lead merge. 48 anchors into this repo at 5c7be34. The planner wrote to the record over four unsupported packet asks (see the
  incident record above). This completes the six-week plan's five written walkthroughs in two days; the shorts are the owner's cadence.
- 2026-12-13: the chat service is public as `llmexpert-chat-service` (history rewritten: keys, internal notes and personal addresses removed; Microsoft lineage kept). All five platform repos are now public. Record: `docs/milestones/GO_PUBLIC_CHAT_COPILOT.md`.
- 2026-12-13: LEARN-02 §1 gains the fourteen-tool table (name, `/v1` request, scope, price) after the owner could not find the list in the learn docs; checked against live `tools/list` (14) and the shim README at `c3cbbbd`. Lead commit 7992748.
- **2026-12-14 — LEARN-06 published:** `docs/learn/06-evals.md` + `diagrams/06-evals.mmd`, 2,812 words. Owner asked (2026-12-13) how evals work, then to search the talks before any video. Sixteen talks read, twenty quotes lead-verified at their timestamps; the page states plainly that our three-grader average, scalar threshold and expected-answer grading are what the talks warn against. Planner aaf769b, cleared, lead merge. Fix packet `EVAL_FIX_1` with the builder; its status box on the page says in progress. The l06 short is held until the fix merges (owner: all three, in order).
- **2026-12-14 — landing videos deployed:** the six LEARN shorts on the Learn cards (click to play, one at a time) and the architecture-tour short as the hero loop (muted; poster only under reduced motion). Landing `adcbd46`, rollback tag `frontend:pre-videos`. Record in `LEARN_LANDING_VIDEOS.md` §3.
- **2026-12-14 — EVAL_FIX_1 deployed:** rag-widget `80dafb7`, migration 023, rollback tag `api-service:pre-eval-fix-1`. Per-grader verdicts, judge reasoning first-class, faithfulness grader, N trials. Walkthrough 06's status box says shipped. Record in `EVAL_FIX_1.md` §3.
