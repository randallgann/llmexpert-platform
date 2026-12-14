# LEARN_06_EVALS — walkthrough 06: "Evals: what we built, what the talks say, what we are changing"

Owner's word: 2026-12-13 23:49Z (search the talks for evals, combine before the video) and 2026-12-14 00:03Z "queue up all 3 in the order you mentioned": (1) this walkthrough, (2) EVAL_FIX_1 in rag-widget, (3) the LEARN short l06, last.

Repo: `llmexpert-platform`, branch `learn/06-evals` in a worktree off current `main`. Scope: `docs/learn/06-evals.md`, `docs/learn/diagrams/06-evals.mmd`, the viewer entry, the tour's reading map line, direction §7 at merge (lead). Nothing in rag-widget.

## Outcome
A developer who has never seen the system reads how widget evals work today (anchored to rag-widget `c3cbbbd`), what sixteen conference talks say good evals look like (anchored to timestamps), where ours falls short, measured against that, and what EVAL_FIX_1 changes. Honest about the gaps; no claim the fix has shipped until it has (the lead updates a status box at merge of the fix).

## Sources, all verified
- Code facts and anchors: `docs/review/EVAL_SYSTEM_SURVEY_2026-12-13.md` (lead's untracked survey; the planner re-verifies every anchor at `c3cbbbd` before citing it). Tables `eval_suites`, `eval_scenarios`, `eval_runs`, `eval_run_results` (migrations 004-007, init.sql 891-1001); routes `src/api/routes/evalRoutes.ts`; runner `src/services/eval/evalRunnerService.ts` (real widget pipeline via `widgetService.executeQuery`, `apiKeyId: 'eval-runner'`, one scenario at a time); scoring `src/services/eval/scoring/*` (keyword, semantic cosine on text-embedding-3-small, llm-judge gpt-4o temp 0 / Claude Sonnet, averaged, pass at `pass_threshold` 0.70); UI `src/views/widgets/components/Eval*.tsx`; no billing in the eval code.
- Talk facts and timestamps: `docs/review/EVALS_TALKS_RESEARCH_2026-12-13.md` (20 quotes lead-verified). Link form `https://www.youtube.com/watch?v=<id>&t=<s>` and, where the talk is in the Talks collection, the llmexpert.io/talks locator.

## Shape (about 2,500 words)
1. What a widget eval is today, in one screen (diagram: suite -> scenarios -> run -> per-scenario results; the three graders feeding one average).
2. One run, step by step, with anchors: trigger, health check, session, question through the real pipeline, the three graders, the average, the row, the trend chart.
3. What the talks say (the eight shared practices, each with one talk moment; the Voss correctness-vs-faithfulness story told in full; the disagreements in a short table).
4. The mirror: five things we do that the talks warn against, four things we lack, two things we got right. No softening.
5. What EVAL_FIX_1 changes and why (per-dimension pass/fail, judge reasoning stored and shown, faithfulness grader against the retrieved sources, N trials per case). Status box: "Fix status: in progress / shipped <date>".
6. Try it: create a suite on a widget in the dashboard, run it, read the per-strategy results; and the same against the local stack (links 03). Nothing paid.
7. Reading map and the talks to watch.

## Bar
Every code anchor opens at `c3cbbbd`; every talk timestamp lands within the segment that contains the quoted phrase (the reviewer checks ten at random against `~/llmx-pilot/tiktok/488talks/mine/corpus/<id>.json`); diagram renders in the viewer; scrub clean; reviewer reads cold.

## Flow
Planner writes it in a worktree and hands to the reviewer; lead merges, wires the viewer and reading map, records in direction §7, pushes.
