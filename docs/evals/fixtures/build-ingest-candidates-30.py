"""Build docs/evals/fixtures/ingest-candidates-30.csv (WORKFLOW_EVALS P0, the owner's ingest labelling set).

Input: the TALKS_REFRESH 1 curate output, ~/llmx-pilot/curate/refresh-1.csv (TALKS_REFRESH.md:150: 1842 candidates over all
sources, TC2 columns), read-only. A fixed seed, so a re-run writes the same file. Strata, after dropping the rows that step 2 of
the weekly loop drops before judging (reason short or unavailable; TALKS_INGEST_AGENT.md 1.3):
  10 LangChain Interrupt rows, 4 keynotes from the other conferences (the rubric's likely hard zeros),
  16 more from the other conferences (selected or below_take), at most 2 per conference; then shuffled.
Columns: the 13 TC2 columns unchanged, views_per_day (views / days from published_at to the curate run, 2026-12-17 18:29Z; step 1
adds it), then the rubric columns of TALKS_INGEST_AGENT.md 1.4, empty for the owner.

Usage: python3 docs/evals/fixtures/build-ingest-candidates-30.py [path/to/refresh-1.csv]
"""
import collections
import csv
import datetime as dt
import os
import random
import sys

SEED = 20261217
READ_AT = dt.datetime(2026, 12, 17, 18, 29, tzinfo=dt.timezone.utc)
RUBRIC = ['practitioner', 'deployed', 'named', 'length', 'recency', 'velocity', 'hard_zero', 'owner_score', 'owner_note']
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser('~/llmx-pilot/curate/refresh-1.csv')
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'ingest-candidates-30.csv')


def main():
    with open(SRC, newline='', encoding='utf-8') as f:
        reader = csv.DictReader(f)
        cols = reader.fieldnames
        rows = [r for r in reader if r['reason'] not in ('short', 'unavailable')]
    rng = random.Random(SEED)
    lc = [r for r in rows if r['conference_slug'] == 'langchain-interrupt']
    other = [r for r in rows if r['conference_slug'] != 'langchain-interrupt']
    keynotes = [r for r in other if r['reason'] == 'keynote']
    rest = [r for r in other if r['reason'] != 'keynote']
    pick = rng.sample(lc, 10) + rng.sample(keynotes, 4)
    per = collections.Counter()
    for r in rng.sample(rest, len(rest)):
        if per[r['conference_slug']] < 2:
            per[r['conference_slug']] += 1
            pick.append(r)
        if len(pick) == 30:
            break
    assert len(pick) == 30 and len({r['youtube_id'] for r in pick}) == 30
    rng.shuffle(pick)
    with open(OUT, 'w', newline='', encoding='utf-8') as f:
        w = csv.writer(f, lineterminator='\n')
        w.writerow(cols + ['views_per_day'] + RUBRIC)
        for r in pick:
            days = max((READ_AT - dt.datetime.fromisoformat(r['published_at'].replace('Z', '+00:00'))).total_seconds() / 86400, 1)
            w.writerow([r[c] for c in cols] + [round(int(r['views'] or 0) / days, 1)] + [''] * len(RUBRIC))
    print('wrote', OUT, collections.Counter(r['conference_slug'] for r in pick).most_common())


if __name__ == '__main__':
    main()
