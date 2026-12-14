# EVAL_FIX_1 — widget evals: per-dimension results, judge reasoning, faithfulness grader, N trials

Owner's word: 2026-12-14 00:03Z "queue up all 3 in the order you mentioned" (this is item 2; it follows LEARN_06_EVALS and precedes the l06 short).

Repo: `/Users/rgann/source/llmexpert-platform/rag-widget`, branch `feat/eval-fix-1` off `origin/main` (`c3cbbbd`). Scope: `src/services/eval/**`, `src/types/eval.ts`, `src/db/models/EvalRunResult.ts`, `src/db/models/EvalScenario.ts`, `src/api/middlewares/validate.ts` (eval schemas only), `src/api/controllers/eval*.ts`, `src/views/widgets/components/Eval*.tsx`, one numbered migration mirrored into `database/init.sql`, tests under `tests/unit/services/eval/**` and `tests/unit/api/controllers/evalRun*`. Nothing else; nothing in the widget chat pipeline beyond reading what `executeQuery` already returns.

## Why (from the talks research, docs/review/EVALS_TALKS_RESEARCH_2026-12-13.md)
Averaging three graders into one 0.70 scalar hides which dimension failed ("god evaluator", Voss 4526); scalar judge scores are noise (Voss 4163, v9 2050); the judge's reasoning is what makes a failure actionable (v9 2108); for RAG the grader that worked was faithfulness to the retrieved context, not correctness against an expected answer (Voss 3567); one run per case cannot be told from variance (mWvt 542/1084, Schmid six trials).

## Outcomes
1. **Per-dimension pass/fail.** A scenario's result stores each strategy's own score and pass/fail against its own threshold, and the scenario passes only if every selected strategy passes. The single `score` column stays for the trend chart (now the mean of per-strategy scores, labelled as such) but `passed` is the AND. Run detail shows the per-strategy table first; the average is secondary.
2. **Judge reasoning stored and shown.** `strategy_results.llm-judge.reasoning` persisted; the judge prompt asks for reasoning before the label; the detail view shows it under each failed scenario.
3. **Binary judge label.** The judge returns `pass` / `fail` (plus reasoning), not a 0-1 score; score is 1 or 0. The default rubric is rewritten to the Voss shape (role, observable criteria, two labelled examples, one-word output). Custom `judge_prompt` still allowed; its placeholders `{question}`, `{expectedAnswer}`, `{response}` are now validated present.
4. **Faithfulness grader** (`faithfulness`, fourth strategy): judge model, input = the answer and the retrieved sources that `executeQuery` returned for that scenario (`queryResult.sources`), question "is every claim in the answer supported by these passages?", binary with reasoning. Sources are stored on the result row (new JSONB column) so the verdict is auditable. No expected answer needed, so a scenario may have an empty `expected_answers` when faithfulness is its only strategy (validation relaxed for that case only).
5. **N trials.** `eval_runs.trials` (1-5, default 1 for compatibility; UI offers 1/3/5). Each scenario runs N times; the scenario's pass rate is `passes/N`; it passes if the rate is at or above the suite-level `min_pass_rate` (default 1.0 means every trial). Result rows store each trial's answer and verdict. Run totals and the trend chart use the per-scenario pass.
6. Judge failure after retry is an **error**, excluded from the average and counted in `error_count`, the same as a semantic failure today (not a 0).

## Not in scope
Metering eval runs; generating scenarios from traces; regression gating between runs; cancel button; selecting a subset of suites. Each is a later packet.

## Migration
One numbered migration `023_eval_fix_1.sql` (+ `.down.sql`) mirrored into `database/init.sql`: `eval_run_results.sources JSONB`, `eval_run_results.trial SMALLINT DEFAULT 1`, `eval_run_results.reasoning TEXT` (or inside strategy_results, planner rules), `eval_runs.trials SMALLINT DEFAULT 1`, `eval_suites.min_pass_rate NUMERIC(3,2) DEFAULT 1.00`, scoring_strategy enum/values gain `faithfulness`. Validated in a throwaway Docker Postgres in both orders (fresh init.sql; previous init + migration). Never applied to a real database by a seat.

## Bar
Full jest `--maxWorkers=2` with no new failures over the recorded bar; eslint 0 errors, no new warnings; tsc 0; migration both orders; `nameGuardrail.test.ts` green; new unit tests for the AND rule, the binary judge parse, the faithfulness scorer (mocked provider), the trials aggregation, and the placeholder validation. Reviewer runs one real eval against a seeded widget on the local stack or a dev DB if available, otherwise reads the tests cold. Heavy verifies need the lead's slot.

## Flow
Planner writes §1 facts and rulings (confirm `queryResult.sources` shape, where reasoning lives, UI changes), routes to the builder; builder; reviewer; lead merges to main only on the owner's word for merge, deploys on the owner's word for deploy, and updates walkthrough 06's status box.
