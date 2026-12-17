# WORKFLOW_EVALS — evals for the two agentic workflows

Owner (Slack 2026-12-17 22:45Z): "also on the plan should be to create evals for both of our agentic workflows - the social media video
creator and post pipeline and the channel/transcript ingest pipeline".

Exploration plan, not a build packet. Companion to LANGCHAIN_SERVICE_PLAN; same priority. Teach, don't sell: the result is a
walkthrough and shorts, like LEARN-06.

## §1 Plan (planner, 2026-12-17, read-only; anchors: pilot `~/llmx-pilot/tiktok/488talks` @ 3a088db, platform `main`)

### 1.1 What exists, per pipeline

**Shorts pipeline** (mine → plan → script → voice → build → gates → render → post → metrics; `NEW_SHORT.md:22-67`, `TEMPLATE_V1.md:12-20`):
- **Artifact evals exist and are the rule:** `evals/run.py` registers cases with `@case(id, name, tier)` (`run.py:13-21`), runs E01-E18
  fast and S01-S02 with `--slow`, appends one row per run to `evals/RESULTS.md` (`run.py:285-290`; latest 2026-12-17 18:26Z slow 20/20),
  exits 1 on any FAIL. `evals/CASES.md` is one row per correction (`| id | guards against | origin | how |`) with a fixture that must
  fail (`CASES.md:15-36`). AGENTS.md rule 6 (`:171-174`): "Every correction becomes an eval … `python3 evals/run.py` runs before every
  handoff and every post; `--slow` before any template tag … When you fix something, add its case in the same turn."
- **What they check:** voice lint fixtures (E01-E03), timing of the payoff line (E04), whisper read-back against a baseline (E05),
  film and caption invariants (E07-E13, E17), builder hygiene (E06, E14, E15), prompt-token drift (E16), tool preconditions (E18),
  the layout gate's own sensitivity (S01, a perturbation test), the frozen v1.2 rebuild (S02).
- **What they do not check:** the judged decisions. The moment choice (8 subagents score 75-s windows; only the output fields
  `score, type, claim, visual, entities, numbers, self_contained` are in the repo, `mine/judged/b0.json`; **the judging prompt is not**),
  the hook choice (`check/HOOK_REVIEW.md`, six lines 0-3, a fresh agent per short), the visual review (`check/VISUAL_REVIEW.md`, a fresh
  agent on snapshots), and the outcome. Outcome data exists once: `renders/METRICS.md` has one TikTok read of 13 shorts (2026-12-15:
  views, likes, avg watch, watched-full %, swiped-away %, hook type), and rule 4 says "measure retention, not likes" weekly
  (`AGENTS.md:161-162`; `social/POSTING.md:65-68`). Posting is manual in the owner's browser; the history is prose in
  `renders/CAPTIONS.md`; nothing captures metrics at a fixed age.

**Ingest pipeline** (TC2 tooling: curate → ingest → metadata; becoming the weekly agent, TALKS_INGEST_AGENT §1.3 steps 1-8):
- **Unit tests exist** for curate, ingest, metadata and the adapters (`tests/unit/scripts/talks/*`, `tests/unit/services/search/*`).
- **No workflow-level eval.** Nothing measures discovery recall, the rubric's precision (§1.4, 0-10 by subagents, "the lead spot-reads
  five a week"), quota adherence, or outcomes. This week's record is the evidence: 0/32 then 17/15 ready/failed on the LangChain
  batch (TALKS_REFRESH §1.5), the transcriber silent since October (TRANSCRIPTOR_YTDLP), a disabled Whisper pin (WHISPER_PIN), each
  found by a person reading a dashboard, not by a check.
- **Platform RAG evals** (EVAL_FIX_1, LEARN-06) grade answers, not pipelines; their shape (judge with reasons, faithfulness, trials,
  pass rate, `strategy_results`) is the pattern to copy for anything judged here.

### 1.2 The three levels, and what is deterministic vs judged

| level | shorts | ingest | kind |
|---|---|---|---|
| **L1 artifact** | exists: E01-E18, S01-S02 | new: the candidate CSV, selection CSV and digest have schemas; every row has a source, a score with a reason, a slug matching `eventPattern`; the dry-run total equals the sum of lines; no id already in `/v1` sources or the CSVs | deterministic |
| **L2 step** | new: (a) moment judge on a frozen 20-window fixture with the owner's labels, (b) hook review on the five c01 candidates with the recorded scores as the baseline, (c) visual review on a fixed film with a known 40 px defect (S01's sibling, judged) | new: (a) discovery recall on a frozen seed list + a hand-made "should find" list of 15 talks from the last 60 days, (b) rubric precision: 30 frozen candidates with the owner's 0-10 labels, agreement within ±2 and zero hard-zero misses, (c) selection under caps: fixtures that must trip each cap and floor | (a)(b) judged, with a recorded prompt and model; (c) deterministic |
| **L3 outcome** | new: per posted short at 48 h and 7 d: views, avg watch, watched-full %, swiped-away %, by hook type and series letter; the number that matters is **watched-full % at 48 h** against the running median | new: per weekly run: landed vs selected, failed by cause, captions vs Whisper mix, cost vs the week's cap, GB vs cap, time from wake to verified; the number that matters is **landed / selected** with every failure named | recorded, not judged |

Deterministic checks assert; judged checks are **regression** checks: a frozen fixture, a frozen prompt, a recorded baseline, and a
tolerance (agreement within ±2 points, same winner, same defect found). A judged check never says the judge is right; it says the
judge still agrees with the labelled set, so a prompt or model change that moves it is seen. Trials: 3, pass rate ≥ 0.67, the
EVAL_FIX_1 rule, because judges are nondeterministic.

### 1.3 Where results live, how they run, how a failure feeds back

- **Shorts:** everything stays in the pilot repo. L2 cases join `evals/run.py` as `J01-J0n` (judged tier, `--judged`, costs tokens,
  so not in the fast tier) with fixtures under `evals/fixtures/judged/` and the prompt files copied verbatim into `evals/prompts/`
  (the moment-judging prompt must first be **recovered and committed**; today it is nowhere in the repo). L3 is a new table in
  `renders/METRICS.md` with an `age` column (48h | 7d) and `read/metrics.py` that prints the running medians; the read is manual (the
  owner's browser) at the weekly wake, as POSTING.md says, but at fixed ages. Results: `evals/RESULTS.md` as now (one row per run,
  judged runs marked `judged`). Feedback: rule 6 unchanged; a judged miss becomes a rubric line or a fixture label, and an L3 short
  under the median for two reads becomes a storyboard rule candidate, logged in `CASES.md` "rubric lines" (`CASES.md:38-40`).
- **Ingest:** the evals live in rag-widget beside the scripts (`tests/evals/talks/` with `npm run evals:talks`), fixtures as yt-dlp
  JSON and labelled CSVs under `tests/evals/talks/fixtures/`, judged cases calling the same judge client as the platform evals
  (`judgeClient.ts`, provider by env). L3 lives in the platform repo: `docs/evals/INGEST_LEDGER.md`, one row per weekly run (wake,
  selected, landed, failed by cause, captions/Whisper, $ and GB vs cap, wake-to-verified), written by the lead's wake as step 8's
  report (TALKS_INGEST_AGENT §1.3). Runs: L1 and deterministic L2 on every builder hand-off of P2/P3 (the bar); judged L2 weekly
  on the wake before the judge runs on real candidates (a drifted judge parks the row); L3 after every run. Feedback: a landed/selected
  below 0.9 or any unnamed failure opens a packet (the WHISPER_PIN pattern), and the cause becomes a named phrase in the watch
  (OBSERVABILITY R2) and, where a check could have caught it, a fixture.
- **One ledger shape for both**, so the walkthrough can show them side by side: `when | run | checks passed/total | judged agreement |
  outcome metric | note`.

### 1.4 Phases

- **P0 Recover and freeze (pilot, lead + planner, no code):** commit the moment-judging prompt and model; label 20 windows and the
  five c01 hooks (the owner's scores are the labels); write the 15-talk "should find" list and label 30 ingest candidates on the
  §1.4 rubric. This is the only step that needs the owner's time: about an hour of labelling.
- **P1 Shorts L2 + L3 (pilot):** J01 moment judge, J02 hook review, J03 visual review, `--judged` tier, `read/metrics.py`, the aged
  metrics table; CASES.md rows; RESULTS.md. Bar: fast + slow + judged green.
- **P2 Ingest L1 + L2 (rag-widget, with TALKS_INGEST_AGENT P2/P3, same branches):** schema checks, recall on the frozen seeds, rubric
  agreement, cap fixtures; `npm run evals:talks`. Bar: the usual plus the evals.
- **P3 Ingest L3 (lead, no code):** the ledger file and the wake's step 8 writing it; backfill this week's runs (0/32, 17/15, the two
  Whisper failures) as the first rows, because they are the best teaching examples there will be.
- **P4 Teaching piece:** walkthrough `docs/learn/08-evals-for-workflows.md` (07 is LangChain's) + diagram (three levels, two
  pipelines), two shorts: "an eval for a judge is a regression test, not a truth test" and "measure the workflow by what landed".

### 1.5 Owner decisions

- **D1 Budget for judged evals:** J01-J03 ≈ 60 judge calls a run; ingest L2 ≈ 50; weekly, 3 trials: under $5 a week at gpt-4o prices,
  about $1 on gpt-4o-mini. Recommended cap: **$10 a month**, gpt-4o for the shorts judges (the same model that judges for real),
  gpt-4o-mini acceptable for the ingest rubric check.
- **D2 Which outcome metrics count:** recommended **watched-full % at 48 h** for shorts and **landed / selected** for ingest; views,
  likes and cost are reported, not targeted.
- **D3 Publish raw results:** recommended **yes** for both ledgers (they are already in public repos' shape and the walkthrough is
  worth nothing without them), with the labelled fixtures published too; the only redaction is nothing (no personal data in either).

**Owner (Slack 2026-12-17 23:03Z): "EV1-3 as recommended"**: D1 $10/month judged-eval cap, gpt-4o for the shorts judges, gpt-4o-mini for the ingest rubric check; D2 watched-full % at 48 h (shorts) and landed/selected (ingest) are the metrics that count; D3 raw results and fixtures published.

### 1.6 Risks and limits
- A judged eval with an unpublished prompt is unreproducible: P0 fixes that for the moment judge, and every judged case commits its prompt.
- Labels are the owner's taste; the evals measure drift from that taste, not quality. Say so in the walkthrough.
- L3 for shorts depends on manual metric reads; if they lapse, the table shows it. No scraping of platform analytics (terms).
- The ingest L3 is only as honest as step 8's report; the OBSERVABILITY watch is the independent check.
- Token spend is real money; the judged tier never runs in the fast tier or on a builder's bar without the lead's slot.

### 1.7 Not verified here
- That the moment-judging prompt can be recovered (it may exist only in a past session); if not, P0 writes it fresh from the output
  fields and §1.4's rubric and says so.
- Pricing arithmetic in D1 (order of magnitude).
- Nothing was run in either repo.
