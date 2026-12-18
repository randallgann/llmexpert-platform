# SHORTS_CANDIDATES — top short moments from newly landed talks, now and every week

Owner (Slack 2026-12-18 00:08Z): "generate top candidates for videos to be created from the langchain talks we have added. Has this
step been added to the agentic workflow?" Answer: no. The pilot's mining ran once over the original 488 (2026-12-13) and the weekly
loop (TALKS_INGEST_AGENT §1.3) ends at verify and report.

## §1 Plan (planner, 2026-12-18, read-only; anchors: pilot `~/llmx-pilot/tiktok/488talks` @ HEAD, rag-widget `origin/main`)

### 1.1 Facts
- **The mining chain is four files, all re-runnable:** `mine/fetch.py` lists the Talks collection's sources and fetches each transcript
  with the **collection token** over the free `/v1` reads (`fetch.py:3-6, 24-28`; `~/llmx-pilot/collection.json`), skipping ids already
  in `mine/corpus/` (`:25`), so a re-run pulls only the new talks; `mine/windows.py` cuts 75 s windows (stride 40 s), scores them with
  regex signals and keeps at most 3 per talk into `candidates.json` (`windows.py:1-12`); 8 rig subagents judge `mine/batches/b*.json`
  into `mine/judged/b*.json` with `{id, score 0-10, type, claim, visual, entities, numbers, self_contained}`; `mine/rank.py` merges by
  judge score then heuristic, one window per talk, into `catalog.json` and `top20.md` (`rank.py:1-14`; format `top20.md:1-8`: title,
  type, score, `t=`, URL with `&t=`, Claim, Visual, Numbers).
- **The judge prompt is recovered and frozen:** `evals/prompts/moment-judge.md` on the pilot branch `evals/p0-freeze` (WORKFLOW_EVALS P0,
  `f84b9f2`, "recovered, not reconstructed": the verbatim first message of the 8 judging subagents, model `claude-fable-5-1`). Its
  regression eval is WORKFLOW_EVALS §1.2 L2(a), **J01** (20 labelled windows, agreement within ±2, 3 trials).
- **The 32 talks:** `docs/talks/2026.csv` on platform main carries 33 `langchain-interrupt` rows (32 selected, TALKS_REFRESH R2/R3);
  32 are `ready` in the collection after the retries (WHISPER_PIN §2, TRANSCRIPTOR_MEMORY). `mine/corpus/` holds 488 transcripts, so
  `fetch.py` fetches exactly the new ones. Cost: zero. The collection token reads are free and the judge runs on rig subagents, not
  OpenAI.
- **Batch arithmetic:** 32 talks × ≤3 windows ≤ 96 windows: one judging batch of the original size (about 134 per batch), or two of 48.

### 1.2 Rulings
- **R1 (a) Now, one builder row, pilot repo, branch `mine/langchain-interrupt`:** `python3 mine/fetch.py` (new ids only; the token file
  stays where it is, never printed), `mine/windows.py` restricted to the 32 ids (a `--ids` flag or an ids file from the CSV's
  `langchain-interrupt` rows with `selected` true), one or two batches judged by rig subagents with `evals/prompts/moment-judge.md`
  **verbatim** (the P0 branch's file; if P0 is not merged to the pilot's main yet, read it from that branch), `rank.py` over those
  judged files only, written to `mine/top20-langchain.md` in the `top20.md` format with the header "Top 20 visualizable moments from
  the 32 LangChain Interrupt 2026 talks (judged N windows)". Do not touch `catalog.json`/`top20.md`: write `catalog-langchain.json`.
  **Judge cost cap: 2 subagent runs** (one per batch), no third; no OpenAI call. Bar: `python3 evals/run.py` fast green (nothing it
  checks changes, but rule 6 says run it), the file renders, every `t=` lands inside its window, no talk twice in the top 20. Hand to
  the reviewer; the lead gives the owner the file for the pick.
- **R2 (b) Durable, TALKS_INGEST_AGENT step 9 and packet P5** (amended in this commit): after step 8 the loop runs the same chain over
  the week's landed ids and writes `~/llmx-pilot/talks-weekly/<YYYY-WW>/candidates.md` (top 10 for a week's 40 talks, same format) plus
  the judged JSON; the digest gains one line, "N short candidates in candidates.md". The owner's pick is the only human step; a pick
  opens a NEW_SHORT row. The judge is the frozen prompt; **J01 runs before each weekly judging** (WORKFLOW_EVALS §1.3: a drifted judge
  parks the row). Cost cap per week: 2 subagent runs. The mining code moves nowhere: the loop calls the pilot's four files in place.
- **R3 Picking is not judging:** the file ranks by the judge; the owner picks; the pick and its reason are logged in the pilot's
  `mine/plans/` as today (c01). No automatic storyboard.

### 1.3 Not verified here
- That `windows.py` has no per-id filter today (the row adds one if not).
- That all 32 are `ready` at run time (the lead's §2 says 32/32 after the retries; `fetch.py` prints FAIL for any that is not).

## §2 Record (lead)

- (a) done 02:57Z: pilot `mine/langchain-interrupt` @ f62a02c, reviewed clear 02:58Z. 59 windows from 29 of 32 talks (3 below the heuristic threshold), one judge run of two allowed, $0. Output `488talks-lc/mine/top20-langchain.md`, handed to the owner 03:00Z with the top three. Deviation: the judge ran on the current Fable model, not the frozen `fable-5-1` the P0 freeze names, because the harness cannot select it; J01 must pin whichever model is selectable.
