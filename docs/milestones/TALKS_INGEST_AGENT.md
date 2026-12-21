# TALKS_INGEST_AGENT — the weekly talks ingestion loop

Owner's word (Slack 2026-12-17 18:01Z): turn talks ingestion into a weekly agentic workflow, like the shorts pipeline. Each week the
agent searches YouTube anew for the top talks for AI engineers, judges them, selects what fits the week's quota, and ingests them end
to end. Webshare shows 98.55 MB of 10 GB used this monthly cycle.

This packet sits on TALKS_COLLECTION_PLAN.md (TC2 tooling §10; the TC6 refresh design §13, planned 2026-10-23 and never built) and
TALKS_REFRESH.md (the batch path, R1-R7). It does not re-plan them: where §13 already decided something, this packet names the decision
and changes only what the owner's new terms change.

## §1 Plan (planner, 2026-12-17, read-only; anchors at rag-widget `origin/main` 80dafb7, platform `main` 6549af5)

### 1.1 Facts that shape the loop

- **TC6 §13 is the design and it was never built.** No `watch.ts`, `talks-refresh.ts` or data-driven conference list exists on `main`.
  Its decisions stand unless overridden below: views-per-day scoring over a 60-day window (§13.2.3), hard caps in code (§13.2.4),
  the conference list from `talk_metadata` with a 5-minute cache (§13.2.5), fresh-first restriction (§13.2.6), four hand-run weeks
  before any CronJob (§13.4.5).
- **The structural blocker** (§13.1, TALKS_REFRESH 1.3): `talks.ts:18` builds `TALK_CONFERENCES` from the code constant and `talks.ts:56`
  answers 400 for any other slug, so every new conference is a code change and an api-service deploy today. The MCP shim lists the
  slugs too (`mcp-shim/src/tools.ts:76`). Autonomy needs §13.2.5 first.
- **The next migration is 025.** `023_eval_fix_1` is on `main` (EVAL_FIX_1 merged) and 024 is RETENTION_FIX (ships first, lead's
  ruling 2026-12-17 20:15Z); §13.2.1 assumed the next free number.
- **The cap is 10 GB a month** (Webshare Rotating Residential, $27.50/month, auto-renewing; the owner reads the dashboard). The
  plan's 5 GB figure is superseded. The 10 GB is the budget. The agent
  cannot read Webshare (a login; its API would need a key, a hard stop), so the owner's reading is the only meter.
- **Measured proxy rates:** 0.26 MB per billed minute over the TC2 run (§10.14), captions-dominated; the sources doc's breakdown is
  about 2.25 MB per talk plus 0.03 MB/min for captions and 0.45 MB/min when Whisper falls back. Whisper fell back on 10 % of talks
  overall and on half of the Google I/O and Code with Claude talks (§10.13), so the per-source rate varies fifteen-fold.
- **Dollars are two different things.** The `$0.01/min` standard rate (`pricingService.ts:58`) is an internal debit from the Talks
  wallet, which is funded by admin grants, not cash. Real cash per week is Replicate Whisper on the fallback minutes, OpenAI embeddings
  at import, and the Webshare tier. The sources doc's "$0.10/min list price" is wrong by ten (the code and TC2's charge say $0.01).
- **Search restriction caps at 2000 talks** (`MAX_RESTRICTED_IDS`, §13.1): a filtered search can name at most 2000 video ids, and
  §13.2.6 restricts to the 2000 most recent when no date filter is given. The collection holds about 520 after batch 1.
- **Discovery needs no key on the Mac.** `yt-dlp --flat-playlist` lists any channel's playlists tab and any playlist; `ytsearchdateN:<query>`
  runs a fresh YouTube search ordered by upload date; both return id, title, duration, uploader, view count. The Data API key lives only
  in the api-service pod and is never copied (§6 Q6); `search.list` at 100 units a call is therefore not the agent's path.
- **The rig already runs a parked row with a watchdog wake** (`docs/ops/USAGE_WATCH.md`: the lead's `site-usage-watch` row wakes
  every 8 h, runs a read-only script, appends a log block, messages the owner on Slack on a flag or once a day). The lead's Slack
  path to the owner exists.
- **The shorts pipeline's judging pattern** (pilot `mine/rank.py`, TEMPLATE_V1 row "moment mining"): candidates in a catalogue, eight
  judging subagents with a written rubric, a ranked list for the owner. The same shape fits talks.

### 1.2 Quota math, as the brief asked, then what actually binds

| | per month | per week (÷4.33) |
|---|---|---|
| Webshare cap | 10 GB | ≈2.3 GB |
| at 0.26 MB/min | ≈38,500 billed min | ≈8,900 min |
| wallet debit at $0.01/min | ≈$385 | ≈$89 |
| talks at 25 min | ≈1,540 | ≈355 |

GB is not the binding constraint. 355 talks a week would pass the 2000-id search cap in five weeks, make the curated set uncurated,
and cost real embedding and Whisper money at ten times the TC6 rate. **Quality and the 2000 cap bind first.** TC6 §13 set 40 talks a
week (≈$13 wallet, ≈0.33 GB at the measured rate); at that pace the 2000 cap arrives in about nine months, which §13.2.6 covers.
Standing default (1.7): a weekly cap of **40 talks or 0.5 GB estimated, whichever first**, with the GB figure
leaving room for a Whisper-heavy week (40 talks × 25 min × 0.45 MB/min = 0.45 GB). The monthly cap is then used to 20 % at most, which
is the headroom the AI Career collection and reruns need.

Stop rules, in code (§13.2.4 caps, renamed to the owner's terms): `--max-talks`, `--max-proxy-gb`, `--max-usd` (wallet), and a
fourth, **`--month-used-gb`**, the owner's latest Webshare reading passed in by the lead; the run refuses to apply when reading + estimate
exceeds 8 GB (the owner's dashboard is the only meter, so the agent never guesses it).

### 1.3 The loop (one lead-owned parked row, `talks-weekly-ingest`, wakes Friday 17Z)

Each wake runs these steps; every step writes its output under `~/llmx-pilot/talks-weekly/<YYYY-WW>/` and the row's log block.

1. **Discover** (read-only, no key): `yt-dlp --flat-playlist` over the seed list (D3; starts as TALKS_REFRESH_SOURCES.md's 80 rows, 17
   channels, filtered to fit A and A/B) for playlists updated since the last run, plus a fixed query set (1.7; about 15 queries such as
   "agents in production 2026 conference talk", "LLM inference kubernetes talk", run as `ytsearchdate50:`), window: published within
   the last 60 days (§13.2.3). Output: a candidate CSV with the TC2 columns plus `source`, `query`, `views_per_day`.
2. **Dedupe and filter**: drop ids in `GET /v1/channels/<id>/sources` (lead's key file, as `ingest.ts` does) and in `docs/talks/*.csv`;
   apply §6 Q5 (under 10 min, keynote, highlight, unavailable); apply the length band 15–60 min from the rubric (1.7: keynotes in small
   lists stay a review override, TALKS_REFRESH R2).
3. **Judge**: the rubric in 1.4, scored by rig subagents (the shorts pattern), eight at a time over the catalogue, each writing `score`
   0–10 and one line of reasons per candidate; the rubric text and model are recorded in the week's folder. Views per day stays as
   the tie-break and the popularity floor (§13.2.3), not the score.
4. **Select**: top N by score within the cap (1.2), with §13.2.3's per-conference floor of 3 and a cap of 15 from any one source so one
   event cannot take the week. New conference slugs are derived from the playlist title (§13.2.2's `eventPattern`) and flagged.
5. **Propose**: the dry run (`ingest.ts` without `--apply`, 1.5) and the digest (1.6) go to the owner. Under D1 the loop waits for the
   owner's word; once D1 moves to auto-apply it applies when every cap holds and no slug is new.
6. **Ingest**: `ingest.ts --apply` per conference (TALKS_REFRESH R5.5), then `talks-metadata.js --apply` in the pod (R5.6) with the
   week's rows appended to `docs/talks/2026.csv` (R3), committed by the lead.
7. **Verify** (R5.7): completed = selected, `GET /api/public/search/talks/meta` lists any new slug, one filtered search per new slug
   answers 200 with `matched > 0`, the captions/Whisper mix and the charge recorded.
8. **Report**: the digest to Slack; the log block appended to this file's §2.
9. **Candidates** (SHORTS_CANDIDATES R2, 2026-12-18): the pilot's mining chain (`mine/fetch.py` new ids only, `windows.py` on the
   week's landed ids, the frozen judge `evals/prompts/moment-judge.md` on rig subagents, cap 2 runs, `rank.py`) writes
   `candidates.md` (top 10) and the judged JSON into the week's folder; the digest says "N short candidates". WORKFLOW_EVALS J01 runs
   first; a drifted judge parks the row. The owner's pick is the only human step and opens a NEW_SHORT row.

Between wakes the row is parked, as `site-usage-watch` is. A failed step parks the row with the error in its note and a Slack line;
nothing retries a paid step (§13.2.4).

### 1.4 Judging rubric, "interests AI engineers" (recorded verbatim in every week's folder)

Score 0–10, sum of: **practitioner** (0–3: built or runs the system described, not a vendor pitch or a panel of generalities);
**deployed** (0–2: production use, numbers, failures); **named** (0–1: speaker and company identifiable from title or description);
**length** (0–1: 15–60 min); **recency** (0–1: published within 30 days, else 0.5 within 60); **velocity** (0–2: views per day in the
top third of the week's candidates = 2, middle third = 1). Hard zero: product keynotes, highlight reels, podcasts without a talk, non-English
audio (captions path fails and Whisper cost rises). The judge writes one sentence per score; the lead spot-reads five a week.

### 1.5 Builder packets, in order (each on its own rag-widget branch, bar per CLAUDE.local.md)

- **P1 Conference list from data + fresh columns** (TC6 §13.2.1 and §13.2.5, migration renumbered): `025_talk_metadata_fresh.sql`
  adds `published_at TIMESTAMPTZ`, `view_count BIGINT`, `views_refreshed_at TIMESTAMPTZ`, `source_playlist_id TEXT`, index
  `(collection_id, published_at DESC)`; idempotent, mirrored in `init.sql`, `.down.sql`, validated both orders in throwaway Docker
  Postgres (copy `scripts/validate-migration-023.sh`). The adapter validates `filters.conference` against
  `SELECT DISTINCT conference_slug FROM talk_metadata WHERE collection_id = $1`, cached 5 min; `TALK_SOURCES` stays as the curate seed
  only. `talks-metadata.js` writes the new columns from the CSV (`published_at`, `views`) and backfills the existing rows from
  `docs/talks/2026.csv`. mcp-shim 0.3.1: `search_talks` says "a conference slug, as returned in facets" and no count; openapi drops the
  enum (lead). Tests per §13.3 "Search", "Migration", "mcp-shim". **This unblocks autonomy; nothing else in this packet needs a deploy
  per conference after it.**
- **P2 `scripts/talks/discover.ts`** (laptop, no key): the seed list file `docs/talks/seeds.yml` (D3), the query set (1.7), yt-dlp
  flat-playlist and `ytsearchdate` wrappers, the 60-day window, dedupe against `/v1` sources and the CSVs, the §6 Q5 and band filters,
  the candidate CSV. Tests on fixtures of yt-dlp JSON. Dry by nature.
- **P3 `scripts/talks/select.ts`**: reads the candidate CSV with judge scores, applies the caps (1.7) including `--month-used-gb`, the
  floor and per-source cap, derives slugs by `eventPattern` (§13.2.2 moved here, since watching is now discovery), writes the
  selection CSV in the `2026.csv` shape and the digest text. Tests per §13.3 "Score and selection" and "Caps".
- **P4 Loop wiring** (lead, no code in rag-widget): the parked row, the wake, the folder convention, the judge prompt file, the digest
  template, the §2 log block. Four hand-run weeks (§13.4.4), then D2 is revisited.
- **P5 Candidates step** (lead, no rag-widget code; SHORTS_CANDIDATES R2): the loop's step 9 wiring: the ids file from the week's
  selection CSV, the pilot calls in place, the folder convention, the digest line, J01 before judging.
- **Deferred, as §13 had it:** in-cluster `talks-refresh.ts` and a CronJob (§13.4.5, after four clean weeks); TC7 re-rank; the Data
  API `search.list` path (not needed while yt-dlp serves discovery).

### 1.6 Owner decisions (three, for the lead to ask; lead's correction 2026-12-17 18:05Z)

- **D1 Apply gate.** Today every spend needs the owner's word per batch. Recommended: owner "go" in Slack on the Friday digest for the
  first four weeks, then auto-apply within the caps with the digest after the fact; the owner's word stays for any new conference slug.
- **D2 Quality tier.** Standard with Whisper fallback (today's behaviour; needed for sources like Google I/O, where half the talks have
  no captions) or captions-only for the loop (cuts proxy use and the Whisper cash, loses about 10 % of candidates). Recommended: standard.
- **D3 Seed source list.** Start from TALKS_REFRESH_SOURCES.md rows rated A and A/B, curated by the lead into `docs/talks/seeds.yml`;
  new channels are suggested in the digest and never added by the loop (§13.2.2). The owner reviews the first list. **Owner (00:32Z): "playlists only"**: seeds.yml carries 30 playlists and no channels.

**Owner (Slack 2026-12-18 00:26Z): "All as recommended"**: D1 owner "go" on the Friday digest for four weeks, then auto-apply within caps (new conference slugs always wait for the word); D2 standard with Whisper fallback; D3 seeds from the A and A/B sources, curated by the lead into `docs/talks/seeds.yml`, owner reviews the first list.

### 1.7 Standing defaults and lead bookkeeping (no owner ask)

- **Weekly cap:** 40 talks or 0.5 GB estimated, whichever first (TC6 §13's 40; the GB figure covers a Whisper-heavy week); monthly
  stop when the owner's dashboard reading plus the estimate passes 8 GB. GB is the budget, and at this pace the loop uses a fifth of it.
- **Wallet:** the $0.01/min debit is an internal grant (TALKS_COLLECTION_PLAN §3; real cash is Replicate Whisper ≈$0.0009/min on the
  fallback minutes plus embeddings, under $1 a week at full quota). The lead tops the Talks wallet up as bookkeeping: one `adjustment`
  per month, idempotency key `talks-weekly-grant-<YYYY-MM>`, sized to the month's cap (≈$50 at 40 talks × 25 min × 4.33 weeks), recorded
  in §2. The loop still stops on `sufficient_funds: false`; a stop there is a bookkeeping miss, not a decision.
- **Search queries:** a fixed list of about 15, owned by the lead, changed only by a commit.
- **Keynotes:** §6 Q5's drop with review override (TALKS_REFRESH R2).
- **Digest:** Slack, Friday after the run, one message: found / filtered / judged / selected / charged / GB estimate / skipped with
  reasons / new slugs / suggested channels / wallet after; plus a line whenever a run parks on an error.
- **Owner-only, as hard stops, not decisions:** Webshare readings and plan changes, mcp-shim 0.3.1 and any registry update (§13.4.2),
  every deploy, and under D1 the first ingest of any new conference slug.

### 1.7a Ruling: search discovery mechanism (planner, 2026-12-20 18:3xZ, builder's P2 finding)

`ytsearchdate` no longer exists in yt-dlp (2026.10.26: "Unsupported url scheme"), and YouTube returns relevance order even
with the date-sort parameter, mixed with playlists. The query step therefore uses YouTube's own results URL with the
"videos, uploaded this month" filter, `https://www.youtube.com/results?search_query=<q>&sp=EgQIBBAB`, through
`--flat-playlist`: videos only, up to 50 per query, a reach of about 30 days per query, which the weekly cadence covers
(playlists keep `window_days` 60). Flat entries carry no upload date; `--extractor-args youtubetab:approximate_date`
gives a coarse one, used only to drop entries clearly outside the window, and the rest are confirmed with one dated
per-video call, counted separately in the run summary. The filter string `EgQIBBAB` is an undocumented YouTube
parameter: the test fixture pins today's shape, and a change in it surfaces as "0 found from queries" in the digest,
which parks the run (§1.3 step 8). 1.8's first bullet is resolved by this.

### 1.7b Ruling: dedupe scope and transient metadata failures (planner, 2026-12-20 19:1xZ, reviewer's P2 finding)

- **Dedupe is per collection.** Known ids = the target collection's `/v1` sources, plus `docs/talks/*.csv` only for
  `policy: curated` (those CSVs are the talks collection's record); a `policy: all` collection dedupes against its own
  `/v1` sources alone (builder's form, 19:11Z; same effect as a per-collection csv list while only talks has one). Unioning the talks
  CSVs into every collection's known set would silently hide an OpenRig upload that happened to be a conference talk
  (OPENRIG R2 says "against `/v1` sources of that collection"). Test: an id present in `docs/talks/2026.csv` is excluded
  for `talks` and kept for a `policy: all` collection.
- **Transient failures mark the run incomplete, never a candidate unavailable.** The dated per-video confirmation (1.7a)
  distinguishes: a definitive answer from YouTube (private, removed, members-only, region-blocked) → `unavailable`, the
  §6 Q5 filter; a network error, 429, timeout, bot check, or no JSON → a transient step failure: the row is still
  written, with `date_confirmed: no` (so a retry confirms only the unconfirmed ones and the owner can see what was
  reached), the count is printed, and the run ends `INCOMPLETE: N unconfirmed`, non-zero exit. The loop (step 8) reports an
  incomplete run in the digest and retries once before parking; `select.ts` (P3) refuses unconfirmed rows unless
  `--allow-unconfirmed`. The script never prints DONE for an incomplete run.

### 1.7c Ruling: select.ts conventions (planner, 2026-12-20 19:2xZ, builder's P3 proposal, accepted)

- Judge columns are `score` and `judge_reason` (`reason` is the 2026.csv enum); P4's loop appends exactly those names.
- The selection CSV is exactly the 13 `2026.csv` columns (`selected=true`, `reason` empty) so `parseTalksCsv` reads it and
  it appends to `2026.csv` as is. `new_slug`, `score`, `judge_reason`, `source` and each row's outcome go in a sidecar
  `<out>-review.csv`, plus the digest.
- Slugs for channel and query candidates: a known conference label (live meta list or seeds rows) in the title gives that
  slug; else an `EVENT_PATTERNS` table proposes one, flagged `new_slug` (under D1 it waits for the owner); a title naming
  no event cannot be selected for `talks` (the parser needs a conference): skipped `no event named`, listed in the digest
  **grouped by uploader channel with a count**, so a channel that keeps producing such rows becomes a seeds suggestion
  (§1.7 digest's "suggested channels") instead of silent loss. Most query candidates will land here at first; that is the
  expected shape, not a defect.
- Amendment (19:2xZ): the grouping needs the uploader, which P2's CSV lacks. `discover.ts` gains two columns, `channel`
  and `channel_id`, from the dated per-video call (empty on an unconfirmed row); this small change to a merged P2 file
  rides the P3 branch. `EVENT_PATTERNS` may key on `channel_id` as well as on title text: an uploader whose every upload
  is one event's talks (the live run shows AI Engineer's "Title — Speaker, Company" rows under the query results) maps
  to that slug directly, with the year from `published_at`. The lead adds such entries by commit once the digest shows them.
- GB estimate at 0.45 MB/min (§1.2's Whisper-heavy figure), `--mb-per-min` to change it; charge estimate at $0.01/min.
- `--month-used-gb` is required; the selection is capped so reading + estimate stays at or under 8 GB.
- `date_confirmed: no` rows are skipped (`unconfirmed date`, in the digest) unless `--allow-unconfirmed` (1.7b).
- Floor: up to 3 per conference first by score, then the rest by score; per-source cap 15; ties by `views_per_day` then
  `youtube_id`.
- `policy: all`: no judge; the one-column ids CSV OPENRIG R2 names; capped by the seeds row's `weekly_cap {videos, minutes}`.

### 1.7d P4 runbook (planner, 2026-12-20; the lead's weekly loop, no rag-widget code)

Week folder: `docs/talks/weeks/<YYYY-WW>/` in the platform repo, committed after the run with everything below except the key.
Commands run from rag-widget `main` on the laptop; the key file never leaves `~/llmx-pilot/`.

1. **Discover** (read-only): `npx ts-node scripts/talks/discover.ts --seeds ../docs/talks/seeds.yml --collection talks
   --queries ../docs/talks/queries.yml --out ../docs/talks/weeks/<w>/candidates.csv`. Exit 0 = complete; non-zero with
   `INCOMPLETE: N unconfirmed` = retry once, then park the row with the summary (1.7b). "queries found 0" parks (1.7a).
2. **Judge** (rig subagents, the shorts pattern): copy `rubric.md` = §1.4 verbatim into the week folder with the model
   name; split `candidates.csv` into `batches/b<NN>.csv` of 40 rows (title, channel, duration, published_at, views_per_day,
   url, description if present); one subagent per batch, cap 8 at a time, prompt = rubric + "write `batches/b<NN>.json`:
   `[{youtube_id, score, judge_reason}]`, one sentence each, hard zeros per the rubric"; merge back as two columns
   `score`, `judge_reason` onto `candidates.csv` → `judged.csv` (1.7c). WORKFLOW_EVALS J01 runs first; a drifted judge
   parks the row. Spot-read five.
3. **Select**: `npx ts-node scripts/talks/select.ts --seeds … --collection talks --candidates ../docs/talks/weeks/<w>/judged.csv
   --out …/selection.csv --digest …/digest.txt --month-used-gb <the owner's Webshare reading, asked once a week>`.
   `selection-review.csv` holds the outcomes and the `new_slug` rows.
4. **Propose**: `npx ts-node scripts/talks/ingest.ts --csv …/selection.csv --collection 4282d397-… ` (dry run) → append its
   quote lines to `digest.txt` → Slack. Under D1 wait for the owner's "go"; new slugs always wait.
5. **Ingest** on the go: `ingest.ts --apply`, then the pod's `talks-metadata.js --apply` over the selection CSV, append the
   rows to `docs/talks/2026.csv`, commit (rows + week folder).
6. **Verify** (R5.7): completed = selected; meta lists any new slug; one filtered search per new slug 200 with matched > 0.
7. **Report**: the digest line to Slack; a §2 block here with: found / windowed / deduped / filtered / judged / selected /
   charged / GB estimate / skipped by reason / new slugs / suggested channels (from the "no event named" grouping, 1.7c)
   / wallet after / incomplete? / J01 result.
8. **Candidates** (step 9 of §1.3): `mine/fetch.py` over the landed ids into the week folder, as SHORTS_CANDIDATES R2.
9. **Lead's digest-driven commits**: new `EVENT_PATTERNS` entries keyed on `channel_id` (1.7c amendment), seeds rows for
   suggested channels (owner approval per channel), query list edits.

**OpenRig** (`policy: all`, D1-D3 landed 2026-12-21: auto from week one) runs in the same week folder under `openrig/`:
step 1 `discover.ts --collection openrig --key-file ~/llmx-pilot/.openrig-key --out …/openrig/candidates.csv` (no queries);
step 3 `select.ts --collection openrig --candidates …/openrig/candidates.csv --out …/openrig/selection.csv --digest
…/openrig/digest.txt --month-used-gb <same reading>` (no judge; the seeds row's `weekly_cap` 10/120 applies); step 5
`ingest.ts --csv …/openrig/selection.csv --collection b0290acf-… --key-file ~/llmx-pilot/.openrig-key --apply` with no
owner "go" (D3) and NO metadata step; step 6 completed = selected; step 7 one digest line "openrig: N new videos, M min,
$X". No step 4 wait, no step 8 here: shorts mining for OpenRig is the pilot's `--target openrig` row (OPENRIG R6), run
on the owner's pick cadence, not weekly. The key file belongs to the gannsystems account and is created by the lead from
the owner's dashboard; it never appears in a repo, a packet or a log.

### 1.8 Not verified here
- `ytsearchdate` result quality for the query set (yt-dlp was used on playlists today, not on searches).
- Whether yt-dlp's flat listing returns `view_count` for every entry (it did for the two LangChain playlists; it is unreliable on some
  channels, in which case `videos.list` in the pod fills it at metadata time).
- The Slack path's throughput for a digest of this size (the usage watch sends one-line digests).
- The AI Career collection's share of the same 10 GB (its plan is separate; D1's headroom assumes it stays under 2 GB a month).

## §2 P1 deployed (lead)

- Owner "deploy ingest P1" 18:05Z 2026-12-20. rag-widget `main` = `4807029` (feat/talks-fresh-columns a21e6cb rebased
  onto e215e13; carries TEST_FLAKES and OPENRIG R5 too). Rollback tags on the node: `api-service:pre-ingest-p1`,
  `mcp-shim:pre-ingest-p1`. Images built from `git archive 4807029` (api-service 221 MB, shim 74 MB), pushed with
  k3s-push-image.sh; api-service rolled out 18:20Z (pod `api-service-5cc8b55cf4-chh7x`), migration 025 "talk metadata
  fresh" applied 18:21:15Z by the init container; mcp-shim rolled out 18:22Z and reports 0.3.2.
- Backfill: `talks-metadata.js --collection 4282d397… --apply < docs/talks/2026.csv` after a dry run of the same
  shape: 520 rows updated (published_at/view_count only), 0 missing, 0 ambiguous; `talk_metadata` now has 520/520
  published_at (2026-04-07 to 2026-12-01) and view_count.
- Verified live: public meta count 520 / 10 conferences; filtered `/v1/search/talks` 200; unknown slug answers 400
  with the data-driven list. The widget dropdown (OPENRIG §3) is live in the same rollout; the owner confirms it.
- Local Docker cleaned after the deploy (tags removed, builder/image/volume prune).
- **P2 merged** 19:16Z 2026-12-20: rag-widget `main` = `090a1f5` (scripts/talks/discover.ts + seeds.ts, js-yaml dependency,
  no service code: no deploy). Reviewed clear under 1.7b (dedupe per collection; an unreadable source makes the run
  incomplete, never DONE). Live counts-only run by the builder: 45 sources, 0 failed, 1,533 found, 311 candidates,
  nothing ingested; query results are noisy (noted for P3's judge). Platform: seeds.yml v2 (collections map, `talks`
  only until the owner's OPENRIG D1-D3) and the starter docs/talks/queries.yml (15 queries, lead-owned) at 09c4756.
- **P3 merged** 19:29Z 2026-12-20: rag-widget `main` = `6f43c57` (scripts/talks/select.ts, scripts only: no deploy).
  Reviewed clear after one rework (per-source cap checked before the global GB/minute caps, so a capped source
  never suppresses eligible rows from another). Rulings 1.7a-1.7c on main. Next: P4, the lead's weekly loop
  (discover -> select -> judge columns score/judge_reason -> <out>-review.csv -> Friday digest -> owner "go" under D1).
- **P4 wired** 19:31Z 2026-12-20 (lead): a parked lead row with a Friday wake runs discover -> judge (columns
  `score`, `judge_reason`; sidecar `candidates-review.csv`) -> select -> digest -> owner "go" (D1), under
  `docs/talks/weeks/<YYYY-WW>/` (1.7d). First run: Friday 2026-12-26 ~14Z. Worktrees from P1-P3 and the week's fixes
  removed (12), 11 GB free.
