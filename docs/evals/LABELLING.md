# Labelling, the ingest set (WORKFLOW_EVALS P0, about 15 minutes)

The shorts sets (20 moments, 5 hooks) are in the pilot repo: `evals/LABELLING.md` on branch `evals/p0-freeze`. This is the third set.
Your scores become the reference for the ingest judge (WORKFLOW_EVALS L2(b): agreement within ±2 and no missed hard zero).

File: `docs/evals/fixtures/ingest-candidates-30.csv`, 30 talks from the TALKS_REFRESH 1 curate run, in the TC2 columns plus
`views_per_day`, in a shuffled order. Open it in a spreadsheet, or any editor, and fill in per row, using the rubric of
TALKS_INGEST_AGENT.md §1.4 ("interests AI engineers"):

| column | value | what it asks |
|---|---|---|
| `practitioner` | 0-3 | the speaker built or runs the system described; not a vendor pitch or a panel of generalities |
| `deployed` | 0-2 | production use, numbers, failures |
| `named` | 0-1 | speaker and company identifiable from the title (or the video) |
| `hard_zero` | y or blank | a product keynote, a highlight reel, a podcast without a talk, or non-English audio |
| `owner_score` | 0-10 | your overall call for this talk (0 if `hard_zero` is y) |
| `owner_note` | optional | one line |

Leave `length`, `recency` and `velocity` blank: they are mechanical (from `duration_seconds`, `published_at` and `views_per_day`)
and P2 computes them. `selected` and `reason` are what the curate script decided; try not to let them lead you. Two rows are 9-hour
recordings (livestreams); score them like any other row.

Save the file under the same name; the lead commits it. `docs/evals/fixtures/build-ingest-candidates-30.py` rebuilds it from scratch,
so it is never run once labels are in.
