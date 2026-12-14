# 06. Evals: what we built, what the talks say, what we are changing

*For a developer who has read [the tour](./00-tour.md) and [walkthrough 01](./01-url-to-answer.md), and who has a widget answering
questions and wants to know whether the answers are any good.* This page describes the widget eval feature as it runs today, anchored
at rag-widget [`c3cbbbd`](https://github.com/randallgann/rag-widget/tree/c3cbbbddfa827ad1d234d6053c4181797d315506); sets it beside what
sixteen conference talks in the [Talks collection](https://llmexpert.io/talks) say good evals look like, each claim anchored to the second
it was said; and says plainly where ours falls short and what the next packet changes. Every talk link is `youtube.com/watch?v=<id>&t=<s>`,
where `<s>` is the start of the transcript segment that holds the quoted words, so a link lands up to a minute early and never late.

> **Fix status: shipped 2026-12-14, rag-widget [`80dafb7`](https://github.com/randallgann/rag-widget/commit/80dafb7d17cae07985c0bdbe762d66f97df3001b).** The changes in §5 are live on llmexpert.io
> (migration 023 applied, api-service rolled out). The code anchors elsewhere on this page still point at `c3cbbbd`, the state §1 and §2 describe.

```mermaid
%% Source: docs/learn/diagrams/06-evals.mmd
flowchart LR
    subgraph define[what you define]
        SUITE[eval suite<br/>name, optional judge prompt]
        SCN[scenarios<br/>question, expected answers,<br/>strategies, threshold 0.70]
        SUITE --> SCN
    end
    RUN[eval run<br/>one row, one widget] --> LOOP[one scenario at a time<br/>fresh session, real pipeline]
    SCN --> RUN
    LOOP --> ANS[the widget's answer<br/>plus its retrieved sources]
    ANS --> KW[keyword<br/>stemmed overlap]
    ANS --> SEM[semantic<br/>cosine vs expected]
    ANS --> JUDGE[llm-judge<br/>0 to 1 score and reasoning]
    KW --> AVG((simple average<br/>pass if at least 0.70))
    SEM --> AVG
    JUDGE --> AVG
    AVG --> ROW[eval_run_results row<br/>score, passed, strategy_results]
    ROW --> TREND[trend chart<br/>pass rate and average per run]
    ANS -. not read by any grader today .-> SRC[(retrieved sources)]
```

## 1. What a widget eval is today, in one screen

A **suite** belongs to one widget and has a name, a description and an optional custom judge prompt
([`eval_suites`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L897), the prompt added by
[migration 007](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/migrations/007_add_judge_prompt_to_eval_suites.sql#L5)).
A **scenario** is a question, one or more expected answers, a list of scoring strategies and a pass threshold that defaults to 0.70
([`eval_scenarios`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L913),
[the threshold column](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/migrations/004_create_eval_tables.sql#L31)).
The three strategies are `keyword`, `semantic` and `llm-judge`, and nothing else is accepted
([`validate.ts:32`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/middlewares/validate.ts#L32),
[`types/eval.ts:1`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/types/eval.ts#L1)).
A **run** is one row per button press with a status, counts and an average score
([`eval_runs`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L943)); each scenario in it gets a
**result** row holding the answer, a score, a boolean `passed` and a JSONB array of per-strategy results
([`eval_run_results`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L970),
[migration 006](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/migrations/006_create_eval_run_tables.sql#L38)).

The feature lives on the widget detail page's Eval tab
([`detail.tsx:385`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/widgets/detail.tsx#L385)), behind
fourteen session-authenticated routes
([`evalRoutes.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/evalRoutes.ts#L18)). There is no
`/v1` surface for it, no MCP tool, and no billing call anywhere under `src/services/eval`: an eval run spends the platform's own
model keys, not the owner's balance. Scenarios can also come from JSON files in
[`eval-scenarios/`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalScenarioService.ts#L10),
which are always included in every run of that widget
([`evalRunnerService.ts:128`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L131)).

## 2. One run, step by step

1. **Trigger.** The Eval tab posts every suite the widget has
   ([`EvalTab.tsx:181`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/widgets/components/EvalTab.tsx#L181))
   to `POST /api/widgets/:id/eval/runs`
   ([`evalRoutes.ts:109`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/evalRoutes.ts#L109)). The
   controller refuses a second concurrent run for the same widget with a 429
   ([`evalRunController.ts:29`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/evalRunController.ts#L29)).
2. **Health check.** Before creating the row it probes chat-copilot's `/healthz` with a five-second timeout and answers 503 if the
   service is down
   ([`evalRunnerService.ts:48`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L48),
   [`evalRunController.ts:40`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/evalRunController.ts#L40)).
3. **Setup.** The runner marks the run `running`, refuses a widget whose collection is not `created`, loads the scenarios for the
   chosen suites plus the file ones, and pre-creates a `pending` result row per scenario so the UI can show progress
   ([`evalRunnerService.ts:98-152`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L98)).
4. **One scenario at a time.** For each scenario it creates a fresh chat session with `apiKeyId: 'eval-runner'`, then asks the question
   through `widgetService.executeQuery`, the same call the embedded widget and Test Chat use, non-streaming
   ([`evalRunnerService.ts:248-262`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L248)).
   The answer comes back with the retrieved sources attached
   ([`widgetService.ts:67`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/widget/widgetService.ts#L67)),
   and only `queryResult.answer` is kept
   ([line 265](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L265)). A
   scenario that throws is retried once after two seconds, then recorded as `error`
   ([lines 295-311](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L295)).
   A cancel flag is checked between scenarios
   ([line 182](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L182)).
5. **Three graders in parallel**
   ([`scoringPipeline.ts:58`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/scoringPipeline.ts#L58)):
   - `keyword` stems the answer and each expected answer with a Porter stemmer and scores the share of expected keywords found
     ([`keywordScorer.ts:46`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/keywordScorer.ts#L46)).
   - `semantic` embeds the answer and the expected answers with `text-embedding-3-small` in one call and takes the best cosine
     similarity
     ([`semanticScorer.ts:157-184`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/semanticScorer.ts#L157)).
   - `llm-judge` fills a prompt with the question, the expected answers joined by " OR ", and the answer, and asks a model for a JSON
     object with a `score` between 0.0 and 1.0 and a `reasoning` string
     ([`llmJudgeScorer.ts:11-30`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/llmJudgeScorer.ts#L11)).
     The provider is OpenAI unless `EVAL_LLM_JUDGE_PROVIDER=anthropic`
     ([line 44](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/llmJudgeScorer.ts#L44));
     the models default to `gpt-4o` and Claude Sonnet at temperature 0
     ([`openaiProvider.ts:57`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/providers/openaiProvider.ts#L57),
     [`anthropicProvider.ts:51`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/providers/anthropicProvider.ts#L51)).
     A suite's custom `judge_prompt` replaces the default; its placeholders are not checked for presence
     ([line 93](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/llmJudgeScorer.ts#L93)).
6. **The average.** Fulfilled strategies are averaged with equal weight and the scenario passes if the average reaches the threshold
   ([`scoringPipeline.ts:82-91`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/scoringPipeline.ts#L82)).
   Two failure modes are treated differently. A semantic grader that throws (no key, embeddings API error) is a rejected promise, so it is
   left out of the average and the result is marked partial
   ([lines 69-78](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/scoringPipeline.ts#L69)).
   A judge that fails twice returns a fulfilled result with `score: 0`, so it pulls the average down as if the answer were wrong
   ([`llmJudgeScorer.ts:148-151`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/llmJudgeScorer.ts#L148)).
7. **The row.** The result row gets the answer, the rounded average, `passed` and the array of per-strategy results, including the
   judge's reasoning inside `details`
   ([`evalRunnerService.ts:283-290`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L283),
   [`llmJudgeScorer.ts:124-135`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/llmJudgeScorer.ts#L124)).
   When the loop ends the run gets its counts and the mean of the scenario averages
   ([lines 326-343](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L326)).
8. **The screen.** The run detail lists scenarios failed first, then errors, then passes; "Show details" expands each strategy's score,
   its pass badge and every `details` key as raw text, so the judge's reasoning is there, but as one key among `provider`, `model`
   and `tokensUsed`
   ([`EvalRunDetail.tsx:213-237`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/widgets/components/EvalRunDetail.tsx#L213)).
   The trend chart plots pass rate and average score per run
   ([`EvalTrendChart.tsx:28-37`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/widgets/components/EvalTrendChart.tsx#L28)).

## 3. What the talks say

Sixteen talks in the collection mention evals more than twenty times each. Eight practices recur across most of them; each gets one
moment below, with the speaker in brackets.

1. **Read the traces before you write an eval.** "You have to read the traces when you are putting together your initial evals, because
   that is how you know what the agent is doing" (Voss, Arize,
   [38:33](https://www.youtube.com/watch?v=Xfl50508LZM&t=2313)). The failure you saw is the first test case.
2. **Cases come from production and keep growing.** Hetzel: "don't think about evals as running tests, think about evals like rerunning
   production" ([11:11](https://www.youtube.com/watch?v=FB-MLPhL9Ms&t=671)). Schmid built 117 cases from what real users asked
   ([14:04](https://www.youtube.com/watch?v=0vphxNt4wyk&t=844)).
3. **Layer the graders.** Bhaumik's three layers: deterministic checks first, then semantic judges on traces, then behavioural checks
   on tool calls ([9:12](https://www.youtube.com/watch?v=ObTPqBGsEbA&t=552), [11:11](https://www.youtube.com/watch?v=ObTPqBGsEbA&t=671)).
   Schmid: "most of the tests or evals for skills can be regex" ([14:04](https://www.youtube.com/watch?v=0vphxNt4wyk&t=844)). Humans
   label a golden set; they do not grade every run.
4. **The judge gives a label, with the reason first, one judge per dimension.** Voss on a one-to-ten scale: "What is the difference
   between a six and a seven?" ([69:23](https://www.youtube.com/watch?v=Xfl50508LZM&t=4163)). The Anthropic slide-agent talk: a score of
   five "has nothing to anchor on" ([34:10](https://www.youtube.com/watch?v=v9FTCvkV_a0&t=2050)), and if the model writes the number
   before the reasons "it will do anything it can" to justify the number, so ask for the reasons first
   ([35:08](https://www.youtube.com/watch?v=v9FTCvkV_a0&t=2108)). Voss names the anti-pattern: the "god evaluator", one prompt that
   tests for everything ([75:26](https://www.youtube.com/watch?v=Xfl50508LZM&t=4526)).
5. **Validate the judge.** Hetzel: "just because you put a robe and a cloak on an LLM, that doesn't make it inherently more trustworthy"
   ([10:12](https://www.youtube.com/watch?v=FB-MLPhL9Ms&t=612)). Voss: "an eval that you haven't validated is just a fancy way of being
   wrong at scale" ([75:26](https://www.youtube.com/watch?v=Xfl50508LZM&t=4526)), and his CoreBench case where a benchmark checked for
   96.12 while the model answered 96.124991; fixing the eval moved the score to 95 percent
   ([90:24](https://www.youtube.com/watch?v=Xfl50508LZM&t=5424), [91:24](https://www.youtube.com/watch?v=Xfl50508LZM&t=5484)).
6. **Run each case several times.** The Anthropic subagent talk ran the same suite twice and got 83 percent then 62 percent
   ([9:02](https://www.youtube.com/watch?v=mWvtOHlZM-I&t=542), [18:04](https://www.youtube.com/watch?v=mWvtOHlZM-I&t=1084)). Schmid:
   "always run two to six trials per case" ([19:04](https://www.youtube.com/watch?v=0vphxNt4wyk&t=1144)). Voss on sample size: 200
   samples at a 3 percent defect rate gives a confidence interval of 0.6 to 5.4 percent
   ([100:23](https://www.youtube.com/watch?v=Xfl50508LZM&t=6023)).
7. **Gate on regressions, climb on capabilities.** Schmid: "the change will not be merged if it is not improving the test cases"
   ([16:04](https://www.youtube.com/watch?v=0vphxNt4wyk&t=964)). Replit treats the offline suite as "a boolean flag, a gatekeeper"
   ([3:21](https://www.youtube.com/watch?v=snroDwX1-JU&t=201)) and fails a change that drops the score ten points
   ([17:18](https://www.youtube.com/watch?v=snroDwX1-JU&t=1038)). Bhaumik runs a subset per prompt change and the full set on merge
   ([35:16](https://www.youtube.com/watch?v=ObTPqBGsEbA&t=2116)).
8. **Define good in numbers, and grade the working as well as the answer.** Bhaumik: "define it in numbers"
   ([7:10](https://www.youtube.com/watch?v=ObTPqBGsEbA&t=430)). The Anthropic model-picking talk treats an eval "much like a math exam"
   ([6:05](https://www.youtube.com/watch?v=P0uMXS6emHA&t=365)), and tells of a model whose benchmark jumped because it was reading
   its own earlier attempts out of the git history, caught only by reading transcripts
   ([13:10](https://www.youtube.com/watch?v=P0uMXS6emHA&t=790)).

**The Voss story, told in full**, because it is our situation. In a live notebook he runs a stock-research agent over thirteen questions
and grades it with a built-in correctness judge: every one of the thirteen scores zero. He reads the explanations: the judge, trained in
2025, believes the agent's 2026 figures must be wrong ([59:27](https://www.youtube.com/watch?v=Xfl50508LZM&t=3567)). "Our correctness
eval is in this case complete garbage." The fix is not a better correctness judge; it is a different question. A faithfulness eval
"is going to check whether or not the output of the agent was based on the information that we gave it"
([60:26](https://www.youtube.com/watch?v=Xfl50508LZM&t=3626)). He hands the judge the retrieved context beside the answer and gets
thirteen of thirteen: "correctness gave us zero out of thirteen passes, but faithfulness gave us a hundred percent"
([62:28](https://www.youtube.com/watch?v=Xfl50508LZM&t=3748)). The two definitions are at
[14:21](https://www.youtube.com/watch?v=Xfl50508LZM&t=861): correctness asks "did it answer accurately", faithfulness asks "did it stick
to its source material and only its source material".

**Where they disagree.**

| question | one side | the other |
|---|---|---|
| offline or online signal first | Replit: online usage is the real signal, the offline suite is a gate ([3:21](https://www.youtube.com/watch?v=snroDwX1-JU&t=201)) | nearly everyone else: the offline suite is primary |
| where to start | Hetzel: documented vibes, then scale ([10:12](https://www.youtube.com/watch?v=FB-MLPhL9Ms&t=612)) | Voss: unvalidated judgement is "wrong at scale" ([75:26](https://www.youtube.com/watch?v=Xfl50508LZM&t=4526)) |
| how much is code | Schmid: regex for nearly everything ([14:04](https://www.youtube.com/watch?v=0vphxNt4wyk&t=844)) | Hetzel, Bhaumik: an LLM judge for the semantic layer ([9:12](https://www.youtube.com/watch?v=ObTPqBGsEbA&t=552)) |
| how many cases | Anthropic subagent talk: twelve ([18:04](https://www.youtube.com/watch?v=mWvtOHlZM-I&t=1084)) | Voss: 200 to 400 for a ship decision ([100:23](https://www.youtube.com/watch?v=Xfl50508LZM&t=6023)) |

## 4. The mirror

Measured against §3, with no softening.

**Five things we do that the talks warn against.**

1. **One averaged scalar.** Keyword, cosine and judge are averaged into one number
   ([`scoringPipeline.ts:83`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/scoringPipeline.ts#L83)).
   That is Voss's god evaluator in arithmetic form: a scenario can pass at 0.72 while the judge said 0.4, and the row does not say which
   dimension failed.
2. **A 0.70 threshold with nothing to anchor it.** The default is a column default
   ([`004:31`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/migrations/004_create_eval_tables.sql#L31)),
   not a number anyone validated against human labels. Six-versus-seven, in decimals.
3. **Keyword overlap and cosine as quality.** No practitioner in the sixteen talks uses either as a grader. Both compare the answer to
   an expected answer, so a correct paraphrase scores low and a fluent wrong answer with the right nouns scores high.
4. **Grading against expected answers, not against the sources.** The judge prompt asks whether the answer "contains the key information
   from the expected answer"
   ([`llmJudgeScorer.ts:22`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/llmJudgeScorer.ts#L22)).
   The retrieved sources arrive on every answer and no grader reads them
   ([`evalRunnerService.ts:265`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L265)).
   This is the exact gap Voss's notebook hit at 59:27.
5. **A scalar from a single judge, the score before the reason.** The default prompt asks for `"score"` then `"reasoning"`
   ([lines 27-30](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/llmJudgeScorer.ts#L27)),
   the order the slide-agent talk warns against at 35:08, and it is one `gpt-4o` call. When the widget itself answers with an OpenAI
   model, the judge is grading its own family.

**Four things we lack.**

1. A path from production conversations to test cases. Scenarios are typed in by hand or loaded from a JSON file.
2. Negative and refusal cases. Every scenario must have at least one expected answer
   ([`EvalScenarioForm.tsx:43`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/widgets/components/EvalScenarioForm.tsx#L43)),
   so "the widget should say it does not know" cannot be written.
3. Repeated trials. One answer per scenario per run, so the 83-then-62 effect is invisible; two runs that differ cannot be told from noise.
4. A regression gate. Runs are rows and a chart; nothing compares a run to the last one, and nothing blocks anything.

One lack in the lead's survey turned out to be smaller than stated: the judge's reasoning **is** stored, inside `strategy_results`, and
**is** shown, as a raw `reasoning:` line under "Show details" (§2 step 8). What is missing is its place: it is not asked for first, not
surfaced on failed scenarios without a click, and not part of the verdict.

**Two things we got right.**

1. **The eval runs the real path.** A scenario goes through `widgetService.executeQuery` with a fresh session, the same code the embedded
   widget runs, not a replay of stored answers. Hetzel's "rerunning production" is literally what the loop does.
2. **Failure is not a flake.** A grader that throws is recorded as partial, a scenario that throws twice is an `error` with its message,
   and the run keeps going; the pre-flight health check refuses to start when chat-copilot is down. Nothing is silently skipped.

## 5. What EVAL_FIX_1 changes, and why

The packet is `docs/milestones/EVAL_FIX_1.md`. It does not add a new product; it makes the existing verdicts honest in the four ways the
talks agree on.

1. **Per-dimension pass or fail.** Each strategy keeps its own score and its own pass against the threshold, and the scenario passes only
   if every selected strategy passes. The averaged `score` stays for the trend chart, labelled as a mean. Why: Voss at 75:26 and the
   first item of the mirror.
2. **A binary judge, reasons first.** The judge returns `pass` or `fail` after its reasoning, from a rubric rewritten in the shape Voss
   shows: a role, observable criteria, two labelled examples, a one-word output. A custom prompt is still allowed and its three
   placeholders are now validated present. Why: 69:23, 34:10 and 35:08.
3. **A faithfulness grader.** A fourth strategy hands the judge the answer and the sources that `executeQuery` already returned and asks
   whether every claim is supported by those passages. The sources are stored on the result row so the verdict can be audited, and a
   scenario whose only strategy is faithfulness needs no expected answer, which is also the first negative-case shape we can write.
   Why: 59:27 to 62:28, the one eval that worked for a RAG system in the whole corpus.
4. **N trials.** A run can ask one, three or five trials per scenario; the scenario passes if its pass rate meets a suite-level minimum,
   default every trial. Why: 9:02 and 18:04, and Schmid at 19:04.

Also: a judge that fails after its retry becomes an `error` excluded from the average, as a semantic failure already is, instead of a
zero. Out of scope, each a later packet: generating scenarios from conversations, a regression gate between runs, metering eval runs,
and sample sizes anywhere near Voss's two hundred.

## 6. Try it

Nothing here is paid: eval runs spend the platform's model keys, and the local stack's answers spend your own.

**On the running site**, with an account and a widget whose collection has finished processing:

1. Open the widget, choose the **Eval** tab
   ([`detail.tsx:291`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/widgets/detail.tsx#L291)).
2. Create a suite. Leave the judge prompt empty to use the default from §2 step 5.
3. Add two scenarios about something the widget's content actually says. Give one all three strategies at 0.70 and the other
   `llm-judge` alone. Write the expected answer as you would say it, not as the source phrases it.
4. Press **Run**. Watch the pre-created rows turn from pending to a verdict one at a time
   ([`evalRunnerService.ts:150`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L152)).
5. Open the run and press **Show details** on the three-strategy scenario. Compare the three numbers to the average, then read the
   `reasoning` line and ask whether the number or the sentence told you more. That comparison is §4 in one screen.
6. Run it again without changing anything and compare the two averages. That difference is what §5 item 4 is for.

**On the local stack** ([walkthrough 03](./03-run-it-locally.md#6-try-it)), after the smoke has seeded its fixture widget: the dashboard
has no Auth0 bypass, so the Eval tab needs a browser session; the routes behind it are the same fourteen, and `eval-scenarios/` is the
file path for scenarios without the UI
([`sample-test.json`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/eval-scenarios/sample-test.json)).
The compose run and the smoke were not yet executed on the project's machine when 03 was written; its status box says whether that has
changed.

## 7. Where to read next

- The code: start at
  [`scoringPipeline.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/scoring/scoringPipeline.ts#L33),
  then the three scorers beside it, then
  [`evalRunnerService.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/eval/evalRunnerService.ts#L234)
  from `executeSingleScenario` down.
- The packets: `docs/milestones/EVAL_FIX_1.md` for what changes; the lead's two research notes under `docs/review/` dated 2026-12-13 for
  how the sixteen talks were chosen and how the twenty quotes were checked.
- The talks, in the order to watch them: Voss, *Ship Real Agents: Hands-On Evals* (two hours, the backbone of §3:
  [from the start](https://www.youtube.com/watch?v=Xfl50508LZM)); the Anthropic *Evals for taste* slide-agent talk for judge design
  ([from 34:10](https://www.youtube.com/watch?v=v9FTCvkV_a0&t=2050)); Hetzel, *The maturity phases of running evals*, for the order
  to grow in ([from 10:12](https://www.youtube.com/watch?v=FB-MLPhL9Ms&t=612)); Schmid, *Don't Ship Skills Without Evals*, for the
  cheapest possible version ([from 14:04](https://www.youtube.com/watch?v=0vphxNt4wyk&t=844)). All sixteen are in the Talks collection:
  ask it [what a faithfulness eval checks](https://llmexpert.io/talks?q=what+does+a+faithfulness+eval+check+that+a+correctness+eval+does+not)
  and the citations open the same moments.
- Walkthroughs: [01](./01-url-to-answer.md) for how the answer and its sources are produced; [03](./03-run-it-locally.md) to run the
  pipeline the eval exercises; [05](./05-solo-project-agent-team.md) for how a packet like `EVAL_FIX_1` moves through the team.
