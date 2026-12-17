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

## The should-find list, about 5 minutes

File: `docs/evals/fixtures/ingest-should-find-15.csv`, 15 talks published 2026-10-18 to 2026-12-17 (the loop's 60-day window) that
the weekly discovery step should find (WORKFLOW_EVALS L2(a), recall on the frozen seeds). The builder drafted it on 2026-12-17 from free
`yt-dlp --flat-playlist` reads of the seed list (TALKS_REFRESH_SOURCES.md), then one metadata read per talk for its exact date, length
and language. Rules for the draft: a seed of fit A or A/B, 15-60 min, English, not already in `docs/talks/*.csv`, a practitioner talk
with a named company by its title, no keynote, panel or podcast, and no more than four from one seed.

For each row, set `owner_ok` to `y` (it belongs on the list) or `n`, with a word in `owner_note` if `n`. Suggest replacements in
`owner_note` if you know talks that should be there; the lead swaps them in.

Seeds read: CNCF Agentics Day NA, CNCF AI + Inference Day NA, KubeCon NA 2026, GitHub Universe 2026, OpenAI DevDay 2026, SGLang Summit
2026, Ray Summit 2026 (both lists; nothing in the window), Latent Space (in the window, but podcasts: a hard zero), AAIF Live, Hamel
Husain, QCon SF. QCon SF in the window has only trailers and sub-minute clips, so nothing from it qualified. (The first read of QCon
SF answered 404 because the builder fed yt-dlp an id copied from display-truncated output, missing its last four characters; with
the full id from TALKS_REFRESH_SOURCES.md it reads normally.)
