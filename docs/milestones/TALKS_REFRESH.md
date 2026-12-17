# TALKS_REFRESH — adding new conference playlists to the Talks collection

The Talks collection (TALKS_COLLECTION_PLAN.md) was filled once in October 2026 (TC2, §10.13). This packet is the refresh path by
batch: the owner picks sources from TALKS_REFRESH_SOURCES.md, the planner writes the batch's §, the builder changes what code needs
changing, and the lead runs the owner-gated steps in order. Every paid step, every real-database step and every deploy is the owner's
word, run by the lead.

## §1 Batch 1: LangChain Interrupt 2026 (planner, 2026-12-17, read-only; anchors at rag-widget `origin/main` 80dafb7)

Owner's pick (Slack 2026-12-17 17:45Z): "the two langchain 2026 lists first".

### 1.1 The two playlists, as YouTube lists them today (`yt-dlp --flat-playlist`, a free public read, no key)

| # | title on YouTube | URL | videos | minutes |
|---|---|---|---|---|
| 11 | Interrupt 2026 (channel LangChain) | https://www.youtube.com/playlist?list=PLfaIDFEXuae2uJrYpdMZz_HbFfCfYIlVR | 33 | 695 |
| 12 | Interrupt 2026 NYC (channel LangChain) | https://www.youtube.com/playlist?list=PLWBWoNIVpuhA | 6 | 145 |

- **#12's id is not truncated.** `PLWBWoNIVpuhA` (PL + 11) is a real short id, like two in TC2 (§10.9); it resolves to six videos.
  The sources doc's URL is correct as written.
- **#12 is a subset of #11.** All six NYC videos (the opening keynote, Engine v2, Managed Deep Agents, the two fireside chats, the
  mental-health LangSmith talk) are also in #11. **Net new from #12: 0.** The batch is 33 unique talks, 695 minutes, not 39 / 840.
- **Dedupe against the collection:** none of the 33 ids is in the committed selection `rag-widget/docs/talks/2026.csv` (the 488 ingested
  plus the pilot), so nothing is already in. `ingest.ts` also lists the collection's live sources and skips any match (§10.2.4).
- **What the TC2 curate rules (§6 Q5) would do to the 33:** drop one under 10 minutes (the 2-minute conference trailer), drop two titles
  with "keynote" (Harrison Chase's London keynote, 35 min; the NYC opening keynote, 32 min). **30 talks, 626 minutes** selected by default.
  The two keynotes are substantive talks in a small list; the CSV review can flip their `selected` to true (that override is what the
  `reason` column is for). With them: **32 talks, 693 minutes.**
- Titles carry the event ("| Interrupt London", "| Interrupt 26", "Interrupt NYC: ..."); speaker names are mostly not in the title, so
  `speakerPattern: 'none'` and speakers come from the CSV review, as for Build and Cloud Next.

### 1.2 Dry-run plan, from the numbers above (the lead's real dry run replaces these)

| | default selection (30) | with the two keynotes (32) |
|---|---|---|
| billed minutes | ≈626 | ≈693 |
| quote at $0.01/min standard (`pricingService.ts:58`; TC2 paid exactly that rate, §10.13) | ≈$6.26 | ≈$6.93 |
| proxy, TC0 rates (0.30 MB/min; +9.5 MB/talk high) | 0.18–0.28 GB | 0.20–0.30 GB |
| proxy at the TC2 measured 0.26 MB/min (§10.14) | ≈0.16 GB | ≈0.18 GB |

- Against the 5 GB/period cap: about 4–6 % of it. The 3.5 GB stop rule was lifted by the owner (§9.2); at this size it is moot either
  way. Current period usage is the owner's Webshare reading, not verified here; the lead reads it before and after (§10.5 pattern).
- Wallet: the Talks wallet held $17.66 after TC2 (§10.13, 2026-10-23). Whether it still covers ≈$7 is unknown here; the dry run prints
  `wallet` and `sufficient_funds`. If short, one owner credit (`adjustment`, idempotency key `owner-credit-talks-refresh-1-2026-12-17`).
- Data API quota for the curate run: one playlist of 33, well under 200 units.

### 1.3 Path decision: (a) a sources.ts entry, curate in-cluster, ingest.ts, metadata — not (b) a hand-made CSV

**(a) is the cheapest honest path, because (b) does not give a working filter.** The Talks page's conference chips are data-driven
(`talks.ts:128-152` builds them from `talk_metadata` rows, so a new slug appears on the page with no code change), **but the filter
validation is code-driven:** `talks.ts:18` derives `TALK_CONFERENCES` from `TALK_SOURCES`, and `talks.ts:56` answers 400 "must be one
of ..." for any other slug. With (b), the chip would appear and every click on it would fail, and `search_talks` with that filter would
400. So `sources.ts` must gain the entry, which means an api-service image and deploy anyway. Once the entry exists, curate is free
and gives the reviewed CSV with speakers and views the same way as TC2. (b) saves nothing.

Two other places list the slugs and must follow: the MCP shim's `TALK_CONFERENCE_SLUGS` (`mcp-shim/src/tools.ts:76`, used in the
`search_talks` description only; the shim forwards filters and `/v1` validates, so the shim is not needed for function, only for a true
description) and the OpenAPI note (`openapi/openapi-v1.yaml:682-683`, the lead's file).

**NO_COUNT miss, for the lead:** `mcp-shim/src/tools.ts:420` says "about 490 curated 2026 conference talks". The NO_COUNT inventory
said the MCP tool descriptions carried no count. It belongs in the shim change here (one phrase, "the curated 2026 conference talks").

### 1.4 Rulings
- **R1 One source entry, not two.** Append to `TALK_SOURCES` (after DevDay, before the AGNTCon placeholder):
  `{ conference: 'LangChain Interrupt', conference_slug: 'langchain-interrupt', year: 2026, take: 40,
  playlistId: 'PLfaIDFEXuae2uJrYpdMZz_HbFfCfYIlVR', speakerPattern: 'none' }`. #12 adds nothing and a second entry would list the six
  videos twice in the CSV (two batches submitting the same ids; the in-collection free backstop would catch it, but §10.1 says the
  skip is explicit, not a backstop). `take: 40` is above the 33 so the ranking never cuts a talk; §6 Q5's filters still apply. No
  `event_label`: London and NYC are in the titles, and one label cannot cover both.
- **R2 The two keynotes are the owner's or lead's call in the CSV review**, by flipping `selected`, the designed override. Default stays
  the §6 Q5 rule. The planner's recommendation: keep them (a 35-minute founder keynote on owning your intelligence is a talk).
- **R3 The CSV.** Curate writes every source with today's views, so its full output would churn 488 committed rows. The lead takes only the
  `langchain-interrupt` rows from the in-cluster output, reviews them (speakers by hand where known), and the builder appends them to
  `rag-widget/docs/talks/2026.csv` on the same branch as the code (one commit, after the review). `ingest.ts` and `talks-metadata.js`
  both read that one file and skip what is already in.
- **R4 Scope of the rag-widget change** (branch `feat/talks-refresh-1` off `origin/main` 80dafb7): `src/scripts/talks/sources.ts` (R1);
  `tests/unit/scripts/talks/sourcesCsvSpeakers.test.ts` and `tests/unit/services/search/talksAdapter.test.ts` where they enumerate
  slugs; `mcp-shim/src/tools.ts` (the slug list and the count phrase, version 0.3.x bump per its convention) and its tests;
  `docs/talks/2026.csv` (R3, second commit). **No migration**, no adapter logic change, no Qdrant touch. Bar per CLAUDE.local.md: tsc 0,
  eslint 0 errors / no new warnings, full jest `--maxWorkers=2` no new failures, mcp-shim `npm test` green, on the lead's slot.
- **R5 Order and gates (lead; each paid, real-DB or deploy step on the owner's word):**
  1. Builder row (R4, first commit: code + tests) → reviewer → lead merge.
  2. **Deploy** api-service (and mcp-shim) through the k3s push script, `pre-talks-refresh-1` rollback tag first.
  3. **Curate** in the pod (read-only on YouTube, key never leaves the pod):
     `kubectl -n rag-widget exec deploy/api-service -- sh -c 'node dist/scripts/talks-curate.js > /tmp/talks.csv'` then
     `kubectl -n rag-widget exec deploy/api-service -- cat /tmp/talks.csv > ~/llmx-pilot/curate/refresh-1.csv`
     (the pipe-cut defect is fixed by `process.exitCode`, `talks-curate.ts:91`; the in-pod file is the belt and braces).
     Keep the `langchain-interrupt` rows; review; R2 decision; builder appends and commits (R3); reviewer glances; lead merges.
     Both playlist URLs are recorded in 1.1; the curate output confirms #11's title and count.
  4. **Dry run** on the lead's machine, nothing charged:
     `npx ts-node scripts/talks/ingest.ts --csv docs/talks/2026.csv --collection 4282d397-a7f1-4e9f-bd3a-cdb4fc81887f`
     Report: talks to ingest (expect 30 or 32), billed minutes, quote, `sufficient_funds`, wallet, proxy estimate. Owner reads the
     Webshare figure before the next step.
  5. **Credit** if `sufficient_funds` is false (owner), then `--apply --conference langchain-interrupt` (owner's word): one job, polled to
     completion by the script; it stops on a 402 or a failed job and never retries a paid job.
  6. **Metadata**: dry run then apply, CSV on stdin in the pod:
     `kubectl -n rag-widget exec -i deploy/api-service -- node dist/scripts/talks-metadata.js --collection 4282d397-a7f1-4e9f-bd3a-cdb4fc81887f < docs/talks/2026.csv`
     then the same with `--apply`. Expect matched = the new talks, missing 0 (the 488 already have rows and update in place).
  7. **Done when:** the job reports completed = selected, failed 0; `GET /api/public/search/talks/meta` lists `langchain-interrupt` with
     its count; `POST /v1/search/talks` with `filters.conference = "langchain-interrupt"` answers 200 with `matched > 0`; the MCP
     `search_talks` description lists the slug; Webshare after − before is near the 1.2 estimate; the lead records the `transcript_source`
     mix (captions / whisper) and the charge in §1.5 and updates `openapi-v1.yaml:682`.
- **R7 (2026-12-17, reviewer's scope question on c455168):** `tests/unit/scripts/talks/curate.test.ts` is in scope. Its source-count
  assertions move by one with the new entry (the case §1.6 anticipated); updating the count is the whole change, no fixture or
  behaviour edit.
- **R6 Not in this batch:** no cron, no re-ranking, no retirement of old talks (TC6 §13 scope stays as planned); no change to the Talks
  page copy (NO_COUNT is removing the count already).

- **R8 (2026-12-17 22:0xZ, re-running the 32 errored rows through the fixed transcriptor).** Facts: the 32 `videos` rows sit at
  `processing_status='failed'` (shown as `status: error` on `/v1`), progress 0, created 20:03Z, with the old yt-dlp message;
  `existingVideoIds()` (`scripts/talks/ingest.ts:84`) collects every `youtube_video_id` on `GET /v1/channels/{id}/sources` regardless of
  status, so the dry run skips them; `/v1` has no retry. What references a video: `video_segments.video_id`, `transcripts.video_id` and
  `talk_metadata.video_id`, all `ON DELETE CASCADE` (`init.sql:208, 221, 1554`); `ingest_jobs` has no video FK (history stays).
  - **Try D first, zero mutation: the dashboard's own retry.** `dashboardQuote` / `acceptExisting` (`ingestJobService.ts:349, 890`)
    quote and re-queue rows whose status is `pending` or `failed` by `videoIds`, through `POST /api/channels/{id}/quote` then
    `/process {videoIds, quote_id}` (CLAUDE.md "Paid work from the dashboard"). If the talks collection is listed on the owner's
    `/channels` page, selecting the 32 failed videos and confirming the price dialog re-runs exactly what A would, on the code path
    customers use, with the same wallet and the same refund on failure, and no `psql`. Not verified: whether a `/v1`-created
    collection appears on that page (the lead looks, one minute; if it does not, A).
  - **A, the fallback, in-cluster `psql`, on the owner's word.** Delete the 32 failed rows so `ingest.ts --apply --conference
    langchain-interrupt` re-quotes them (fresh quote ≈ $6.93, refunded on failure as before), then the metadata step. Collection id
    `:cid` is the talks collection's `channels.id`; `:ids` is the 32 youtube ids from `failed-sources.json`:
    ```sql
    -- 1. look, outside any transaction
    SELECT processing_status, count(*) FROM videos
      WHERE channel_id = :cid AND youtube_id IN (:ids) GROUP BY 1;            -- expect: failed | 32, nothing else
    SELECT (SELECT count(*) FROM video_segments s JOIN videos v ON v.id = s.video_id
              WHERE v.channel_id = :cid AND v.youtube_id IN (:ids)) AS segments,
           (SELECT count(*) FROM transcripts t JOIN videos v ON v.id = t.video_id
              WHERE v.channel_id = :cid AND v.youtube_id IN (:ids)) AS transcripts,
           (SELECT count(*) FROM talk_metadata m JOIN videos v ON v.id = m.video_id
              WHERE v.channel_id = :cid AND v.youtube_id IN (:ids)) AS metadata;  -- expect: 0 | 0 | 0 (progress 0)
    -- 2. delete, only if step 1 showed failed=32 and 0|0|0
    BEGIN;
    DELETE FROM videos
      WHERE channel_id = :cid AND processing_status = 'failed' AND youtube_id IN (:ids);
    -- psql prints DELETE 32; anything else: ROLLBACK
    SELECT count(*) FROM videos WHERE channel_id = :cid AND youtube_id IN (:ids);   -- expect 0
    COMMIT;
    ```
    Then `ingest.ts --conference langchain-interrupt` dry run must say 32 to ingest, then `--apply`, then metadata (R5 steps 5-7).
    Why not B (treat `error` as absent in `ingest.ts` and re-queue on `add_sources`): a code change, an api-service deploy and a
    behaviour change for every `/v1` caller, for a one-off. Why not C (republish the processing message from a pod): it bypasses the
    quote, the debit and `onVideoTerminal`'s attribution, so a failure would not refund and the job counters would drift.
  - **Record** the path taken and the `DELETE n` line (if A) in §1.5.

### 1.5 Record (lead)
- 2026-12-17 17:5xZ code: `feat/talks-refresh-1` @ `c455168` built by the builder, reviewed clear (full bar: tsc 0, eslint 0/1099, jest 2920/0, shim 85/85), R7 for `curate.test.ts`; pushed to rag-widget `main` on the owner's "deploy refresh" (18:05Z).
- 18:2xZ deploy: rollback tags `api-service:pre-talks-refresh-1` and `mcp-shim:pre-talks-refresh-1` cut on the node; images built from a clean `git archive` of `c455168` (api-service `3826b28079a2`, mcp-shim `e4d2dd41e5a8`); both pushed and rolled out (pods `api-service-5b5958b6f4-n7j96`, `mcp-shim-bc578c4db-l7ltc`); live: `POST /v1/search/talks` with `filters.conference=langchain-interrupt` → 200, a bogus slug → 400 listing the ten slugs; MCP `tools/list` lists the slug and carries no "about 490". The host disk hit 1.0 GB during the build; the owner approved clearing `~/Library/Caches` (3.6 GB), `~/.cache/hyperframes` (1.2 GB, re-download proven in the pilot's cache row 3a088db) and `~/Downloads` (~13 GB).
- 18:29Z curate in the pod: "LangChain Interrupt: playlist PLfaIDFEXuae2uJrYpdMZz_HbFfCfYIlVR "Interrupt 2026" — 33 candidates, 30 selected" (total 1842 / 521); saved to `~/llmx-pilot/curate/refresh-1.csv`. Review: the two keynotes flipped to `selected=true` with `reason` "" (the `reason` column is an enum, so the override is the flip itself; recorded here instead), the 1-min trailer stays out; 5 speakers filled from titles (Ng, Levie, Atallah, Bernhardsson, Chase). Reviewed file `~/llmx-pilot/curate/refresh-1-reviewed.csv`; the builder appends it to `docs/talks/2026.csv` (commit 2, R3).
- 18:31Z dry run (`ingest.ts`, nothing charged): 32 talks, 693 min, billed 709 min, $7.09; 0 already in the collection; `sufficient_funds` true, wallet $17.54; proxy ≈0.20–0.30 GB. Webshare before: 98.55 MB / 10 GB. `openapi-v1.yaml` filter note updated (e909741).
- 20:03Z apply on the owner's "ingest": job accepted (32 talks, $7.09); **failed: completed 0, failed 32, rejected 0, credited $7.09 back**; transcripts captions 0 / whisper 0; the script stopped, no retry. Every video failed in the transcriptor with yt-dlp "ERROR: [youtube] <id>: The page needs to be reloaded." (160 failed progress events, 927 occurrences incl. yt-dlp's own retries, all through the Webshare proxy). Pod yt-dlp is 2026.08.19 (pin `yt-dlp>=2023.3.4`, frozen at the image build); the last successful ingest with it was TC2 on 2026-10-23. Diagnosis and fix: a transcriptor packet (see TRANSCRIPTOR_YTDLP.md). Metadata step not run. Webshare after: owner to read (expect ≈ unchanged).
- 22:05Z owner "retry langchain" → R8 path A: `failed|32`, dependents `0|0|0`, `DELETE 32`, remaining 0; dry run 32 / $7.09; apply 22:06Z: job **partial: completed 17, failed 15, rejected 0, credited $3.41 back; transcripts captions 17, whisper 0**. All 15 failures = the Whisper fallback's Replicate version disabled (WHISPER_PIN.md): the 15 talks have no YouTube captions. yt-dlp path proven through the Webshare proxy (17 downloads + captions). Metadata 22:40Z: `insert 32, update 0, unchanged 488` (the 15 failed rows' metadata cascades away when they are deleted for the re-run; metadata re-run after).
- 22:39Z owner "apply whisper pin" → FAST_WHISPER moved to `c6433aab…` by `set env` (WHISPER_PIN §2), pod `6fb9d67756-5cxng` ready. Proof: R8 on `IIchUA5T3gs` alone (`failed|1`, `DELETE 1`), one-row CSV apply (result below), then the remaining 14 by R8 and a full-CSV apply, then metadata again.
- 22:43Z third run (the 14): job accepted $3.30; stalled 23:04-23:15Z while the transcriptor OOM-looped (TRANSCRIPTOR_MEMORY.md: deno solver × MAX_MESSAGES 10 over 2 GiB; fixed live at 23:15Z to MAX_MESSAGES 3 / 3Gi on the owner's word); **completed 23:2xZ: completed 14, failed 0, rejected 0, credited $0.00; transcripts captions 11, whisper 3** (the 3 Whisper transcripts prove the new fast-whisper pin on real talks). Metadata 23:18Z: `insert 15, unchanged 505` (the 14 + the proof talk). Live: `/api/public/search/talks/meta` count 520, `langchain-interrupt` 32; `/v1/search/talks` with the filter answers 200 with citations.
- **Batch result: 32 of 32 landed** (17 + 1 + 14 across three runs); net debit $7.09 + $0.11 + $3.30 = $10.50 charged, $10.50 refunded ($7.09 + $3.41), so net $10.50 − $10.50 + ... see the ledger (docs/evals/INGEST_LEDGER.md) for the exact per-run lines. Webshare "after": owner's dashboard reading, not taken. Three defects found and fixed on the way: yt-dlp without EJS (TRANSCRIPTOR_YTDLP), the retired Whisper pin (WHISPER_PIN), the OOM loop under parallel deno solvers (TRANSCRIPTOR_MEMORY).
- Retry of the batch: after the transcriptor fix is deployed, `ingest.ts --apply --conference langchain-interrupt` again on the owner's word (the 32 rows are in the CSV and skipped-if-present logic will not skip them: they were never created as sources; confirm with the dry run first).

### 1.6 Not verified here
- The curate run's actual drops (the regexes were read, not run); the Data API may also mark a video unavailable.
- The wallet balance and the current Webshare usage.
- Whether `sourcesCsvSpeakers.test.ts` or `talksAdapter.test.ts` pin the slug list exactly (the builder finds out at tsc/jest).
- The mcp-shim's version-bump convention for a description-only change.
