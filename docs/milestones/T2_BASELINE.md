# T2 baseline and phase split — "Transcript cache + captions first"

Written by plan-planner for intake-lead, 2026-10-17 (packet T2-P0, `qitem-20261017145836-edeade6fd61d2f84`).
Source of truth is `TRANSCRIPTION_API_PLAN.md` section "T2"; this file records the baseline, the phase
split, the P1 plan, and every place the code contradicts the plan text. Planning only; nothing was
implemented and no code file was edited.

---

## 1. Baseline — rag-widget `main`

| Item | Value |
|---|---|
| Repo | `/Users/rgann/source/llmexpert-platform/rag-widget` |
| Commit | `0863726` (`main` = `origin/main` = `release/t1`, working tree clean) |
| Node / npm | `v22.23.3` / `10.9.9` |
| Date | 2026-10-17 |

### Tests

Command: `npx jest --ci` (same as `npm test`). Run twice.

Run 1:
```
Test Suites: 1 failed, 1 skipped, 79 passed, 80 of 81 total
Tests:       2 failed, 13 skipped, 1166 passed, 1181 total
Time:        18.086 s
exit 1
```
Both failures were in `tests/integration/api/controllers/userApiKeyController.test.ts`
("should create a new API key for Anthropic" / "for xAI"), each `Exceeded timeout of 5000 ms`, plus
"A worker process has failed to exit gracefully". The same file run alone passes 18/18 in 2.3 s, and
those two cases take ~180 ms each.

Run 2 (identical command, nothing changed):
```
Test Suites: 1 skipped, 80 passed, 80 of 81 total
Tests:       13 skipped, 1168 passed, 1181 total
Time:        10.335 s
exit 0
```

**Recorded baseline: 0 failing / 13 skipped / 1168 passing / 1181 total, 1 skipped suite.** The run-1
timeouts are a load-sensitive failure on `main`, not a T2 regression; they are recorded here so a
reviewer who sees them again does not attribute them to a T2 branch. Per culture a failing test is a
failure: if either case times out on a T2 branch, the builder reruns the file alone and reports both
results; the lead rules on whether to raise that file's timeout as part of T2 (it is outside T2's
files, so the planner is not scheduling it).

Skipped suites/cases live in: `tests/integration/api/controllers/channelController.test.ts`,
`tests/integration/services/youtube/fetcher.test.ts`,
`tests/integration/services/youtube/videoFetcher.test.ts` (unchanged from T1).

Delta from the T1 baseline (`74c9aa9`: 69 suites / 885 passing): +11 suites, +283 passing tests, all
added by T1. Nothing moved in the wrong direction.

### Lint

Command: `npm run lint` (`eslint . --ext .ts,.tsx`).
```
✖ 1168 problems (0 errors, 1168 warnings)
exit 0
```
All 1168 are `@typescript-eslint/no-explicit-any`. Identical to T1. **Bar for every T2 phase: 0 test
failures, 0 lint errors, ≤1168 warnings.**

## 2. Baseline — youtube-video-transcriptor `main`

| Item | Value |
|---|---|
| Repo | `/Users/rgann/source/llmexpert-platform/youtube-video-transcriptor` |
| Commit | `53380e8` (`main`, working tree clean) |
| Language | Python. Production image `Dockerfile.optimized` is `ubuntu:22.04` + apt `python3` (3.10) + `pip3 install -r requirements-optimized.txt` (yt-dlp, replicate, requests, tqdm, pydub, ffmpeg-python, google-cloud-pubsub, google-cloud-storage, google-auth, python-dotenv). Deno installed for yt-dlp's nsig solver. |
| Worker entry | `cloud-vm-processor.py` (`CMD ["python3", "cloud-vm-processor.py"]`); downloads via `subprocess` → `yt-dlp-aduio-processor-v1.py` (proxy + cookies live there). |
| Files in image | Only those named in `Dockerfile.optimized` `COPY` lines: `cloud-vm-processor.py`, `yt-dlp-aduio-processor-v1.py`, `transcribe-whisper-replicate.py`, `debug-replicate.py`, `monitor-progress.py`. **Any new module must be added to the COPY list.** |
| Local Python | `/usr/bin/python3` = 3.9.6 (has `pytest 8.4.2`, lacks `yt_dlp` and `google.*`); Homebrew 3.13 and 3.14 also present. The builder needs a venv (`python3.13 -m venv .venv && pip install -r requirements-optimized.txt pytest`) to run anything that imports the worker. |

### Tests

There is no test suite. `find . -name 'test_*.py' -o -name conftest.py -o -name pytest.ini -o -name pyproject.toml`
returns nothing (`utils/test-transcribe-formats.py` is a manual script, not a test).

```
$ python3 -m pytest -q
no tests ran in 0.00s
exit 5
$ python3 -m py_compile cloud-vm-processor.py yt-dlp-aduio-processor-v1.py
exit 0
```

**Recorded baseline: 0 tests, pytest exit 5 ("no tests collected"), both entry files compile.** No
linter is configured; none is being added (not in the plan). The bar for the transcriptor phase is:
pytest green with the new tests, both entry files still compile, no new tracked files outside what
the phase names. Establishing the pytest harness is the first step of the transcriptor phase (section
4, P1), not P0: P0 is "no implementation", and the planner does not edit repo code.

### Live-ish facts recorded for planning (read-only, 2026-10-17)

- **GCS lifecycle:** `gsutil lifecycle get gs://rag-widget-transcription-outputs` →
  "has no lifecycle configuration"; same for `gs://rag-widget-audio-chunks`. The canonical cache
  prefix can live in the outputs bucket without expiry. (gcloud's active project was
  `gannsys-portfolio`; bucket names are global so the read resolved regardless.)
- **k8s:** `kubernetes/base/youtube-video-transcriptor.yml` sets `MAX_MESSAGES: "10"`,
  `terminationGracePeriodSeconds: 300`, `replicas: 1`; the k3s overlay mounts the `youtube-cookies`
  secret and sets `YTDLP_PROXY` on the transcriptor only. The API pod has neither, which confirms the
  plan's "captions run in the worker".
- Prometheus alert rules exist only in `kubernetes/production/monitoring.yml` (not referenced by the
  k3s overlay), so there is no alerting stack to hook a Replicate credit alert into.

---

## 3. What the code says vs. the plan text (findings the lead asked for)

Numbering continues the T1 deviation list conceptually but restarts here as F1… for T2.

- **F1 — `captionExtractor.ts` exists** at `rag-widget/src/services/demo/captionExtractor.ts`: a demo-only,
  captions-only path over `youtube-dl-exec`, with an SSRF allowlist, no proxy and no cookies. Matches the
  plan's description. It is not reused by T2 (stays as is).
- **F2 — `bullmq` is a real dependency** (`^5.66.7`, with `ioredis ^5.8.2`). One producer/worker pair
  exists: `src/services/usp/uspService.ts` (`new Queue('usp-generation', { connection: { host: REDIS_HOST, port: REDIS_PORT } })`)
  and `src/services/usp/queue/uspWorker.ts` (`new Worker(...)`). The `cache-import` queue copies that
  pattern (same Redis; `/v1` uses `REDIS_URL` or host/port, so both resolve to the same instance).
- **F3 — Message contracts today.** Request (`pubSubService.publishVideoProcessingMessage`, called only
  from `videoProcessor.queueVideosForProcessing`):
  `{ jobId, timestamp, video{id,url,title,duration}, channel{id,name}, user{id}, model_type, correlation{video_id, job_id}, storage{outputBucket, outputPrefix} }`
  with `model_type` = `GCP_PROCESSING_MODEL_TYPE` (default `'fast'`). **There is no `quality` field and
  the ingest job's `quality` (stored on `ingest_jobs.quality` since T1) never reaches the worker**, so a
  `whisper` ingest and a `standard` ingest run identically today. Completion (`publish_completion_result`):
  `{ message_id, video_id (DB uuid when correlation/video.id present, else YouTube id), video_url, status: 'completed'|'failed', timestamp, transcript_location? (gs://<BUCKET_NAME>/<message_id>/results/transcript_<ytid>.json), error?, correlation? }`.
  No `transcript_source`, `language`, `duration_seconds`, title or channel title. Progress messages
  (`publish_progress`) are a separate topic and unchanged by T2.
- **F4 — Transcript file shape** (what `downloadTranscriptFromGCS` already parses): a JSON array of
  `{ text: "Spoken Words: …", metadata: { title, video_url, video_id, timestamp_start, timestamp_end, upload_date } }`
  built by `combine_transcription_results` from ~60 s rolling windows of Whisper segments. `fetch_captions`
  must produce exactly this array so the rag-widget import path and the cache file format are one format.
- **F5 — The `videos` columns in the design summary already exist** (migration 015): `transcript_cache_id UUID`
  (explicitly without FK, "T2's migration adds the FK"), `ingest_job_id`, `source_youtube_channel_id/title`,
  `language VARCHAR(16)`, `transcript_source VARCHAR(16) CHECK IN ('captions','whisper')`, plus
  `duration_seconds`. Migration 017 therefore creates `transcript_cache` and adds the FK; it does not
  re-add columns.
- **F6 — `videos.processing_status` is a Postgres ENUM** (`processing_status_enum`: pending, processing,
  completed, failed; Sequelize `DataTypes.ENUM` in `Video.ts`). The plan's "the Video waits as
  `waiting_cache`" needs a ruling (section 5, R1): either `ALTER TYPE … ADD VALUE IF NOT EXISTS 'waiting_cache'`
  (works on PG 15 inside the runner's transaction as long as the value is not used in the same
  migration) or represent waiting as `processing_status='pending'` + `processing_stage='waiting_cache'`
  + `transcript_cache_id` set. The planner recommends the second: no enum change, `onVideoTerminal`'s
  completed/failed counts and the dashboard's status switch are untouched, and the waiter query is by
  `transcript_cache_id` anyway.
- **F7 — No SIGTERM handling in the worker.** `main()` calls `streaming_pull_future.result()` and only
  catches `KeyboardInterrupt`; no `signal.signal(SIGTERM, …)` anywhere. With `terminationGracePeriodSeconds: 300`
  and `MAX_MESSAGES=10`, a Terminating pod keeps pulling and processing on the old code (carried finding).
- **F8 — `yt-dlp-aduio-processor-v1.py` is run as a subprocess, not imported** (`download_video` builds a
  `[sys.executable, script_path, url, --output dir]` command), and its filename cannot be imported as a
  Python module. "A `build_ydl_opts()` helper shared with it" therefore means a new importable module
  (planned as `ytdlp_opts.py`) that both files import, added to the Dockerfile COPY list (F-baseline).
- **F9 — Where duration comes from.** The worker measures audio duration with ffprobe only after
  download (`get_audio_duration`); yt-dlp's `extract_info` returns `duration` before any download, which is
  where the max-duration backstop goes. rag-widget already caps at quote time
  (`INGEST_MAX_VIDEO_SECONDS`, default 14400 s) using the Data API duration; the worker cap is a backstop
  for legacy/dashboard requests that skip the quote, and uses its own env (`MAX_VIDEO_DURATION_SECONDS`,
  same default 14400).
- **F10 — Citations.** `v1QueryService.mapCitations` maps `result.sources`, and `widgetService.executeQuery`
  fills `sources` from `data.sources` of chat-copilot's `/chats/{id}/messages` POST response — **a field
  chat-copilot never sends.** Chat-copilot attaches citations to the *persisted* bot message
  (`ChatCopilotAgent.cs:387 botMessage.Citations = this._memoryPlugin.LastCitationMap.Values`), with
  `CitationSource { Link, SourceContentType, SourceName, Snippet, RelevanceScore }`. rag-widget already
  fetches that persisted message for token usage (`fetchLatestMessageUsage`, `GET /chats/{chatId}/messages?skip=0&count=3`).
  The streaming branch (`/v1/chat`) hardcodes `sources: []`. So: filling `citations` with
  source_id/title/snippet/score/url is a rag-widget-only change (read citations off the same persisted
  message). **`locator.start_seconds` is not derivable without a chat-copilot change**: the segment's
  `start_time`/`timestamp_position` tags are written at import (`TranscriptImportController.cs:313/330`)
  but `CitationSource` does not carry tags, and chat-copilot is out of scope. Scoped in section 4 (P4) with
  the deferral; the lead rules (R3). `input_tokens: 0` on the collection path could not be reproduced
  locally (the usage fallback fetch exists for both paths); P4 carries a unit test for the mapping and a
  live check, and reports what it finds rather than assuming the cause.
- **F11 — Buckets.** Completions land in the transcriptor's `BUCKET_NAME` = ConfigMap
  `TRANSCRIPTION_OUTPUT_BUCKET` (`rag-widget-transcription-outputs`). rag-widget's `config.gcp.storage.bucket`
  is `GCP_STORAGE_BUCKET` (default `rag-widget-processed-videos`), a different bucket, and the API already
  reads completions from whichever bucket the `gs://` path names. The canonical cache path should be
  `gs://<TRANSCRIPT_CACHE_BUCKET>/transcript-cache/<ytId>/<source>-<lang>.json` with
  `TRANSCRIPT_CACHE_BUCKET` defaulting to `rag-widget-transcription-outputs` (no lifecycle rule, see §2).
  **Not verified:** that the api-service service account may *write* to that bucket (it is known to read).
  Goes on the lead's deploy checklist; the copy is done by the API (GCS server-side copy, no download).
- **F12 — Collection tokens are T3.** `GET /v1/videos/{youtubeId}/transcript` is gated in T2 on
  ownership only (key owner owns a collection where the video is `completed`); the `ct_` token branch is
  added when T3 lands (same as the T1 ruling that omitted `collection_token`).
- **F13 — Replicate credit alert.** Nothing in either repo polls Replicate's balance, and the planner is not
  aware of a Replicate API endpoint that returns remaining credit (unverified). The worker already detects
  throttling (`is_throttle_error`, `THROTTLE_MARKERS`), which is the observable symptom of low credit. Scoped
  in P1 as a WARNING log line + a `replicate_throttled_total` counter on the existing metrics port, and on
  the lead's checklist as "owner sets the balance alert in the Replicate dashboard". If the lead wants a
  poller, that needs an endpoint the planner could not confirm exists.
- **F14 — The stale-job sweep is a rag-widget concern** (videos stuck `processing` after a worker
  completion whose import never ran, or after a lost completion). It is scheduled in P3 as a BullMQ
  repeatable job because P3 introduces the queue; it reuses `onVideoTerminal` so refunds happen exactly as
  for any other failure.

Nothing above contradicts a *decision* in the plan; F6, F10 and F12 narrow wording and need a ruling
(section 5). Everything else is a mechanical fact the builder needs.

---

## 4. Phase split

Four phases, two repos, one branch each off the repo's `main`. Order chosen so that each deploy is
backward compatible with the previous one: the worker can ship first because rag-widget ignores fields it
does not know, and rag-widget's cache can ship without the worker because it defaults
`transcript_source` to `'whisper'` when the completion carries no source.

| Phase | Repo / branch | Ships | Covers plan verify items | Absorbs carried findings |
|---|---|---|---|---|
| **P1** | youtube-video-transcriptor `feat/t2-captions-worker` off `53380e8` | pytest harness; `ytdlp_opts.build_ydl_opts()` shared by download and captions; `fetch_captions(url, lang)` → existing segment shape with rolling-duplicate removal; `quality` request field (standard = captions then Whisper; whisper = Whisper); completion gains `transcript_source`, `language`, `duration_seconds`, `title`, `channel_title`; max-duration backstop; SIGTERM stops the streaming pull; throttle warning + counter | "Python unit tests: captions → segments"; half of "a video without captions falls back to Whisper" (unit) | SIGTERM/300 s grace; Replicate alert (symptom side) |
| **P2** | rag-widget `feat/t2-cache-schema-import` off `0863726` | migration 017 (`transcript_cache` + FK) mirrored into `init.sql`, `.down.sql`, validation script; `TranscriptCache` model; `processTranscript` split into resolve-owner + `importTranscriptForVideo(video, data)`; on completion: copy transcript to the canonical path, upsert the cache row to `completed` with source/lang/duration/title, stamp `videos.transcript_source/language/transcript_cache_id`; `quality` forwarded from `ingest_jobs` into the Pub/Sub request | none directly (foundation); migration validated both orders | — |
| **P3** | rag-widget `feat/t2-cache-hit-dedupe` off P2 head | cache check at `accept()`: hit → BullMQ `cache-import` job (GCS download → `importTranscriptForVideo`), in-flight → waiter, miss → `INSERT … ON CONFLICT DO NOTHING` (creator publishes, others wait); waiter fan-out on cache completion and on cache failure; `cache-import` worker started with the app; stale-job sweep (repeatable job) | "a test that a cache hit skips Pub/Sub"; live "two keys submit the same video; the second is ready in seconds, no Pub/Sub message, both charged" | stale-job sweep (T1 risk list) |
| **P4** | rag-widget `feat/t2-transcript-endpoint-citations` off P3 head | `GET /v1/videos/{youtubeId}/transcript?format=json|text&collection_id=` (ownership-gated, served from the cache path); forward-auth scope/route entries; `/v1` citations filled from the persisted chat-copilot message, `locator.url` set, `start_seconds` deferred per R3; `input_tokens` investigated with a test; OpenAPI change list for the lead | live checks on the endpoint; citations live check | `/v1` `citations: []` / `input_tokens: 0` |

Not a phase: the ops item "owner sets a Replicate balance alert" and "force-delete the Terminating
transcriptor pod is no longer needed after P1" go on the lead's deploy checklist. Deploy order: P1 image
first (independent), then P2+P3+P4 together from a `release/t2` branch as in T1 (migration 017 via the init
container). P2 alone is deployable but gains nothing user-visible, so bundling is the planner's
recommendation; the lead decides.

Done criteria common to every phase: code + tests green with no new failures over §1/§2; lint 0 errors
and ≤1168 warnings (rag-widget); migration validated both orders in a throwaway `postgres:15` container
(P2 only); `nameGuardrail.test.ts` and `collectionNameRegression.test.ts` green (rag-widget phases);
committed on the branch, never on `main`, never pushed; review artifacts committed with the phase as in T1.

---

## 5. Rulings needed from intake-lead before the builder reaches the affected step

- **R1 (blocks P3, not P1/P2):** `waiting_cache` representation — recommended: `processing_status='pending'`
  + `processing_stage='waiting_cache'` + `transcript_cache_id`; alternative: enum value via
  `ALTER TYPE processing_status_enum ADD VALUE IF NOT EXISTS 'waiting_cache'` in 017 plus the Sequelize
  enum. The dashboard shows `processingStage` text only while status is `processing`, so the recommended
  form is invisible to the UI, which is the intent (the video is pending from the user's view).
- **R2 (blocks P2 step "copy to canonical path"):** cache bucket = `TRANSCRIPT_CACHE_BUCKET` default
  `rag-widget-transcription-outputs` (F11). The lead confirms the api-service SA can write there, or names
  another bucket.
- **R3 (blocks P4 citations step):** accept `citations` filled with `source_id`, `title`, `snippet`,
  `score`, `locator.url` from chat-copilot's persisted message, with `locator.start_seconds` deferred to a
  chat-copilot change (out of T2 scope), or defer the whole item.
- **R4 (P1 contract, decide now):** `quality` values are exactly the T1 ingest values `standard|whisper`;
  absent → `standard`. `model_type` keeps choosing *which* Whisper. The completion's `language` is the
  caption track language when captions were used, else the `language` the request carried (T1 stores
  `ingest_jobs.language`; today it is not sent to the worker, P2 adds it to the request alongside `quality`),
  else `'en'`. Silence = accepted.

---

## 6. Phase-1 plan: `feat/t2-captions-worker` (youtube-video-transcriptor)

### Objective

Make the worker captions-first for `quality: standard`, Whisper-only for `quality: whisper`, with both
paths producing the identical transcript JSON shape and a richer completion message; stop consuming
Pub/Sub on SIGTERM; refuse videos over the duration cap before downloading anything; add a pytest
harness that covers the pure parts. No rag-widget change, no image build, no deploy, no k8s edit.

### Assumptions

- Branch `feat/t2-captions-worker` off `main` at `53380e8`. Never commit to `main`, never push.
- Work in a venv: `python3.13 -m venv .venv && . .venv/bin/activate && pip install -r requirements-optimized.txt -r requirements-dev.txt`
  (`.venv` is already in `.gitignore` as `venv`; add `.venv` and `.pytest_cache` to `.gitignore`).
- Nothing in this phase talks to YouTube, Replicate, GCS or Pub/Sub in tests. All external calls are
  behind small functions that tests monkeypatch.
- The request/completion contract is section 3 F3 plus R4. rag-widget's side of it lands in P2; until
  then the worker must behave exactly as today when `quality` is absent except that captions are tried
  first (that *is* the product change; the lead's live check 3 covers it).
- `DEFAULT_MODEL_TYPE`, chunking, Replicate retry/throttle code, progress messages and GCS result upload
  are unchanged.

### Files to touch

- **New `ytdlp_opts.py`** — `build_ydl_opts(download_path: str, *, audio: bool) -> dict`. Moves the option
  dict, the `YTDLP_PROXY` branch and the cookie-jar fallback out of `yt-dlp-aduio-processor-v1.py:79-139`
  unchanged (same `extractor_args`, `remote_components`, timeouts, retries, user agent). With `audio=True`
  it includes `format: bestaudio/best` and the FFmpegExtractAudio postprocessor; with `audio=False` it sets
  `skip_download: True, writesubtitles: True, writeautomaticsub: True, subtitlesformat: 'json3', subtitleslangs: [lang]`
  and no postprocessors. Also move `proxy_for_attempt` and `extract_with_bot_check_retry` here so the
  caption path gets the same per-attempt proxy pinning and 403/429 retry; `yt-dlp-aduio-processor-v1.py`
  imports them (keeps its CLI and its stdout messages byte-for-byte, since `download_video` greps nothing
  from them but the operator reads the logs).
- **New `captions.py`** — `fetch_captions(url, lang='en', *, work_dir) -> dict | None` and the pure helpers:
  - `pick_track(info, lang)` — prefer `info['subtitles'][lang]` (manual) over `info['automatic_captions'][lang]`;
    accept `lang` exact, then `lang-*` variants (e.g. `en-US`), then nothing → `None`. Returns
    `(track_dict, kind)` with `kind in ('manual','auto')`.
  - `json3_to_cues(json3: dict) -> list[dict]` — flatten `events[].segs[].utf8` into
    `{start, end, text}` seconds; drop empty/whitespace-only cues and `\n`-only cues.
  - `dedupe_rolling(cues) -> list[dict]` — the auto-caption artefact: consecutive cues where the next
    text starts with (or equals) the previous text, or the previous text's tail is repeated at the next
    text's head; keep the longest, merge the time span. Must be a pure function with table-driven tests.
  - `cues_to_segments(cues, video_info) -> list[dict]` — reuse `combine_transcription_results`'s 60 s window
    logic to emit exactly `{"text": "Spoken Words: …", "metadata": {title, video_url, video_id, timestamp_start, timestamp_end, upload_date}}`.
    To avoid duplicating that logic, extract the window loop in `cloud-vm-processor.py:912-960` into a
    function `window_segments(all_segments, video_info)` in `captions.py`'s sibling module (or into
    `captions.py` itself) and have `combine_transcription_results` call it. Behaviour must stay identical
    for Whisper (existing path has no tests; the refactor gets a regression test with a fixed input).
  - `fetch_captions` glues them: `extract_with_bot_check_retry(build_ydl_opts(work_dir, audio=False), url, proxied)`
    with `download=True` so yt-dlp writes the `.json3` file; read it; return
    `{segments, language: <track lang>, kind, duration_seconds: info.get('duration'), title: info.get('title'), channel_title: info.get('channel') or info.get('uploader'), upload_date}`
    or `None` when no track matches. Any yt-dlp exception is logged and returns `None` (captions failure
    must never fail the job; Whisper is the fallback).
- **`cloud-vm-processor.py`**
  - `process_message`: read `quality = data.get('quality', 'standard')` (validate to `standard|whisper`,
    else `standard` with a warning) and `language = data.get('language', 'en')`.
  - Before download: `info = probe(video_url)` (a thin `extract_info(download=False)` through
    `build_ydl_opts(audio=False)` minus subtitle writing) → if `info['duration'] > MAX_VIDEO_DURATION_SECONDS`
    (env, default 14400) raise `RuntimeError(f"Video is {d}s, over the {cap}s limit")` so the existing
    `except` publishes `status: failed` with that text and **acks** (there is nothing to retry; today the
    ack is conditional on `transcription_results` being in `locals()` — add a `non_retryable` flag set by
    the cap check and by "no captions and Whisper download failed with bot-check after all retries" so
    those ack too). Reuse `info` for `video_info['title']`, `upload_date` and the channel title so the
    description-file parsing becomes a fallback only.
  - If `quality == 'standard'`: `cap = fetch_captions(...)`; when it returns segments, skip download /
    chunk / upload / transcribe; write the JSON file, upload with `upload_results`, publish progress
    `current_stage="captions"` at 50 and 90, and publish completion with
    `transcript_source="captions"`. Otherwise log "no captions, falling back to Whisper" and continue
    into the existing path with `transcript_source="whisper"`.
  - `publish_completion_result(...)` gains keyword args `transcript_source`, `language`, `duration_seconds`,
    `title`, `channel_title`; add them to `completion_message` only when not `None` (keeps legacy
    consumers' shape untouched). `duration_seconds` is `int(round(info['duration']))` or, on the Whisper
    path when `info` is missing, `int(get_audio_duration(audio_path))`.
  - **SIGTERM:** in `main()`, register `signal.signal(signal.SIGTERM, handler)` where the handler sets
    `service_ready = False`, logs, and calls `streaming_pull_future.cancel()`; after `cancel()` call
    `streaming_pull_future.result(timeout=...)` inside the existing try so in-flight callbacks finish
    (the client stops leasing new messages on cancel; messages already in `process_message` complete and
    ack). Then `sys.exit(0)`. Readiness goes false immediately so k8s stops routing. Wrap the handler so
    it is idempotent (second SIGTERM is a no-op).
  - **Throttle visibility:** where `is_throttle_error` returns true, `logger.warning("Replicate throttled (%s); low credit throttles at <$5", ...)`
    once per attempt and increment a module-level counter exposed on the existing `/metrics` text output
    as `replicate_throttled_total` (if there is no `/metrics` handler, log only and say so).
- **`yt-dlp-aduio-processor-v1.py`** — import `build_ydl_opts`, `extract_with_bot_check_retry` from
  `ytdlp_opts`; delete the moved code; behaviour identical.
- **`Dockerfile.optimized`** — add `COPY ytdlp_opts.py /app/` and `COPY captions.py /app/`. Do not build.
- **`requirements-dev.txt`** (new) — `pytest>=8`. `pytest.ini` (new) — `[pytest] testpaths = tests`.
- **`tests/`** (new): `conftest.py` (adds repo root to `sys.path`; stubs `google.cloud` and `replicate`
  modules if not importable so `cloud-vm-processor.py` can be imported by `importlib` under a safe name;
  set `RESULTS_TOPIC_ID=''` etc.), `fixtures/sample.json3` (a real-looking auto-caption file with rolling
  duplicates, ≥3 minutes of cues), `test_captions.py`, `test_ytdlp_opts.py`, `test_processor.py`.
- **`README.md`** — a "Tests" section with the venv and `pytest` commands. `CLAUDE.md` — the new
  env vars and the `quality`/completion contract (short).

### Tests (pytest, no network)

1. `json3_to_cues` on the fixture: cue count, first/last times, no empty cues.
2. `dedupe_rolling`: table of (input cues → expected) covering exact repeat, prefix growth
   ("hello" → "hello world"), tail/head overlap, and no-op on distinct cues; idempotent on its own output.
3. `cues_to_segments`: windows are ≥60 s except the tail; every `text` starts with `"Spoken Words: "`;
   `metadata` keys exactly as F4; concatenated text equals the deduped cue text joined by single spaces.
4. `window_segments` regression: feeding the Whisper-shaped segments from a fixed list produces the same
   output as a captured run of the old loop (capture it once from `main` code before refactoring and
   commit as a fixture).
5. `pick_track`: manual beats auto; `en` matches `en-US` when `en` is absent; returns `None` when neither.
6. `build_ydl_opts`: with `YTDLP_PROXY` set → `proxy` present and no `cookiefile`; unset + cookies file
   present (tmp) → `cookiefile` copied to the work dir and user agent set; `audio=False` → `skip_download`,
   `writesubtitles`, `writeautomaticsub`, `subtitlesformat == 'json3'`, no postprocessors; `audio=True`
   → same `format`/postprocessor as today.
7. `process_message` with monkeypatched `fetch_captions`, `download_video`, `upload_results`,
   `publish_progress`, `publish_completion_result`, and a fake message object: (a) `quality: standard`
   and captions available → download never called, completion has `transcript_source='captions'`,
   message acked; (b) captions `None` → download path runs, `transcript_source='whisper'`; (c)
   `quality: whisper` → `fetch_captions` never called; (d) duration over cap → completion `failed` with
   the limit text, acked, download never called; (e) missing `quality` behaves as (a).
8. SIGTERM handler: calling it cancels a fake future and flips `service_ready`; a second call does
   nothing.
9. `py_compile` of both entry files and the two new modules (a test that imports them).

### Done criteria

- `pytest -q` green in the venv; both entry files and new modules compile; `git status` clean apart from
  the files above; `Dockerfile.optimized` lists the new modules.
- Commit message names the contract: request `quality`/`language`, completion
  `transcript_source`/`language`/`duration_seconds`/`title`/`channel_title`, and
  `MAX_VIDEO_DURATION_SECONDS`.
- Not verified in this phase and said so in the handoff: a real yt-dlp caption download through the
  proxy, the image build, and the live fallback. Those are the lead's deploy checklist items (live check:
  one captioned video → `transcript_source: captions` and no audio-chunk uploads in the bucket; one
  uncaptioned video → Whisper; rollout of the transcriptor no longer processes on the old pod after
  SIGTERM).

### Stop-and-escalate triggers

- `info['subtitles']`/`automatic_captions` entries have no `json3` format for the chosen track (then use
  `vtt` with a small parser; tell the lead which one shipped).
- The Pub/Sub client version in `requirements-optimized.txt` does not support `cancel()` + `result()`
  the way the plan assumes.
- Anything that would require touching rag-widget in this phase.

---

## 7. Phase-2 outline (planned in full once P1 is handed to review)

`feat/t2-cache-schema-import` on rag-widget `0863726`.

- **Migration `017_transcript_cache.sql`** (+ `.down.sql`, mirrored into `init.sql`, validated by a new
  `scripts/validate-migration-017.sh` modelled on `validate-migration-015-016.sh`):
  `transcript_cache(id UUID PK default gen_random_uuid(), youtube_id VARCHAR(32) NOT NULL, source VARCHAR(16) NOT NULL CHECK IN ('captions','whisper'), language VARCHAR(16) NOT NULL, status VARCHAR(16) NOT NULL CHECK IN ('processing','completed','failed'), gcs_path TEXT, duration_seconds INTEGER, title VARCHAR(512), channel_title VARCHAR(255), error TEXT, created_at, updated_at, completed_at, UNIQUE(youtube_id, source, language))`;
  `ALTER TABLE videos ADD CONSTRAINT fk_videos_transcript_cache FOREIGN KEY (transcript_cache_id) REFERENCES transcript_cache(id) ON DELETE SET NULL` (guarded by a `DO $$ … IF NOT EXISTS` block);
  index on `videos(transcript_cache_id)`. VARCHAR+CHECK, not enums (T1 convention).
- `src/db/models/TranscriptCache.ts` + association from `Video`.
- `transcriptMemoryService`: `processTranscript` → `resolveVideoForCompletion(data)` (the existing
  lookup ladder, unchanged) + `importTranscriptForVideo(video, transcriptData, opts)` (status writes,
  resolver, chat-copilot import, widget status, events). Existing `transcriptMemoryService.test.ts` and
  `transcriptMemoryService.enrichment.test.ts` must stay green unchanged.
- New `src/services/transcription/transcriptCacheService.ts`: `canonicalPath(ytId, source, lang)`,
  `copyToCache(fromGcsPath, ytId, source, lang)` (server-side `file.copy`), `markCompleted(...)`,
  `markFailed(...)`, `findOrCreate(ytId, source, lang)` with `INSERT … ON CONFLICT DO NOTHING RETURNING` +
  re-select (used by P3). On a completion that carries `transcript_source` (or defaults to `'whisper'`),
  the service copies and upserts, then stamps the video's `transcript_cache_id`, `transcript_source`,
  `language`.
- `videoProcessor.queueVideosForProcessing` passes `quality` and `language` from the video's ingest job
  (`Video.ingestJobId` → `IngestJob.quality/language`) into `publishVideoProcessingMessage`; dashboard
  videos (no job) send nothing, which the worker treats as `standard`.
- Tests: migration script both orders; cache service unit tests (path format, conflict behaviour with a
  mocked model, status transitions); completion handler test that a completion with
  `transcript_source: captions` ends with a `completed` cache row and the video stamped; refactor
  regression tests.

P3 and P4 are outlined in section 4 and will be planned in full against the P2 head, as in T1.

---

## 8. OpenAPI changes T2 will need (for the lead; P4 lists the exact items again)

- `GET /v1/videos/{youtubeId}/transcript` (`read` scope, non-spending): query `format=json|text`
  (default `json`), `collection_id` (required in T2); 200 `application/json` with
  `{ youtube_id, transcript_source, language, duration_seconds, segments: [{start_seconds, end_seconds, text}] }`
  or `text/plain`; 404 when the caller owns no collection where the video is `completed`.
- `IngestQuote`/job/video objects: `transcript_source`, `language` on the source/video item.
- `/v1/query` and `/v1/collections/{id}/query`: `citations[]` items now populated (`locator.url`;
  `locator.start_seconds` only if R3 is extended to chat-copilot later).

## 9. Lead rulings on §5 and P1 clearance (2026-10-17, intake-lead)

- **R1 — accepted as recommended.** `waiting_cache` is `processing_status='pending'` +
  `processing_stage='waiting_cache'` + `transcript_cache_id`. No enum change in 017.
- **R2 — bucket confirmed, with a security condition.** `TRANSCRIPT_CACHE_BUCKET` defaults to
  `rag-widget-transcription-outputs`. Write access is proven: api-service and the transcriptor mount the
  same `gcp-secrets` key at the same path, and the transcriptor writes completions there today.
  **Finding (lead, `gsutil iam get`, read-only):** that bucket carries `roles/storage.objectAdmin` for
  `allUsers`, i.e. anyone on the internet can read, overwrite and delete every transcript in it. This is a
  pre-existing production misconfiguration, not T2's doing, but T2 would put the paid transcript cache
  there and the plan's "the cache can't be read for free" gate would be meaningless. Escalated to the
  owner. Ruling: build P2/P3 against this bucket as planned (nothing in the code depends on the ACL),
  and the `release/t2` deploy checklist gets a blocking step "remove the `allUsers` binding (and confirm
  the SA still writes) before the first cache copy". The rig does not change IAM.
- **R3 — accepted.** Fill `citations` with `source_id`, `title`, `snippet`, `score`, `locator.url` from
  the persisted chat-copilot message, on both the collection and legacy paths and in the streaming
  branch if cheap. `locator.start_seconds` is deferred to a chat-copilot change; the lead adds it to the
  plan's open items. OpenAPI: `locator` stays an object with optional `url` and optional `start_seconds`.
- **R4 — accepted.** `quality ∈ {standard, whisper}`, absent → `standard`; `model_type` keeps selecting
  the Whisper model; completion `language` = caption track language, else the request's `language`,
  else `'en'`.
- **Deploy order — accepted:** P1 transcriptor image first and independently (it is backward
  compatible), then P2+P3+P4 from a `release/t2` branch with migration 017 via the init container.
- **Python version note for the builder:** the image runs Python 3.10; write for 3.10 (no 3.11+ syntax)
  whatever interpreter the venv uses locally. The P1 plan's `python3.13` is "whatever ≥3.10 is installed".
- **Jest timeouts** in `userApiKeyController.test.ts` on a loaded first run: recorded as load-sensitive on
  `main`, not a baseline failure; a phase whose run shows the same two timeouts re-runs that file alone
  and reports both results.

**P1 cleared.** Planner hands `feat/t2-captions-worker` (§6) to the builder as a queue packet. Reviewer
gets it after the builder's handoff, same flow as T1.

---

## 10. Phase-2 plan: `feat/t2-cache-schema-import` (rag-widget; drafted 2026-10-17 against `main` @ `0863726`; cleared §11; **amended 2026-10-17 per R5/§13: the cache is keyed on the requested tier `quality`, `source` is nullable and set at completion**)

### Objective

Land the transcript cache's schema, model and write path without changing what any caller sees:
migration 017 (`transcript_cache` + the FK T1 deferred), a `TranscriptCache` model, the
`processTranscript` split the plan asks for, and a completion hook that copies every finished transcript
to the canonical cache path and records it. Also forward the ingest job's `quality` and `language` to the
worker (contract F3 + R4) so a P1 image, once deployed, does what the buyer paid for. No cache *reads*,
no BullMQ, no waiters, no new routes: those are P3/P4. Dashboard and `/v1` behaviour is unchanged
except that the Pub/Sub request carries two more fields and completed videos get three columns stamped.

### Assumptions

- Branch `feat/t2-cache-schema-import` off `main` at `0863726`. Never commit to `main`, never push.
- R1 (stage, not enum), R2 (bucket `rag-widget-transcription-outputs`, IAM fixed by the owner before
  deploy; code does not depend on the ACL), R4 (contract) hold. The worker may or may not be the P1 image
  when this runs live: a completion without `transcript_source` is treated as `'whisper'`, without
  `language` as the video's `language` else `'en'`, without `duration_seconds` as the video's
  `duration_seconds` (nullable).
- Cache rows are written for every successful video completion that resolves to a `videos` row, including
  dashboard-initiated ones. Widget-content completions (`tryImportAsWidgetContent`) and documents are untouched.
- The cache row's `gcs_path` is the canonical copy, never the worker's `<message_id>/results/...` path.
  The original object stays where the worker put it (no deletes in T2).
- The completion hook must never break the import: cache failures are logged and the video still completes
  (money model unchanged: the job completes only after memory import, as T1 decided).
- Docker Desktop is started by the builder for the migration validation; no real DB is touched.

### Files to touch

**Migration** (`rag-widget/database/`)

- `migrations/017_transcript_cache.sql` (header format of 015; idempotent; validated by the new script):
  ```sql
  CREATE TABLE IF NOT EXISTS transcript_cache (
      id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
      youtube_id VARCHAR(32) NOT NULL,
      quality VARCHAR(16) NOT NULL CONSTRAINT transcript_cache_quality_check CHECK (quality IN ('standard','whisper')),
      language VARCHAR(16) NOT NULL,
      source VARCHAR(16) CONSTRAINT transcript_cache_source_check CHECK (source IS NULL OR source IN ('captions','whisper')),
      status VARCHAR(16) NOT NULL DEFAULT 'processing' CONSTRAINT transcript_cache_status_check CHECK (status IN ('processing','completed','failed')),
      gcs_path TEXT,
      duration_seconds INTEGER,
      title VARCHAR(512),
      channel_title VARCHAR(255),
      error TEXT,
      created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT NOW(),
      completed_at TIMESTAMP WITH TIME ZONE,
      CONSTRAINT transcript_cache_unique_key UNIQUE (youtube_id, quality, language)
  );
  CREATE INDEX IF NOT EXISTS idx_transcript_cache_status ON transcript_cache(status);
  -- FK deferred from 015
  DO $$ BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'fk_videos_transcript_cache') THEN
      ALTER TABLE videos ADD CONSTRAINT fk_videos_transcript_cache
        FOREIGN KEY (transcript_cache_id) REFERENCES transcript_cache(id) ON DELETE SET NULL;
    END IF;
  END $$;
  CREATE INDEX IF NOT EXISTS idx_videos_transcript_cache_id ON videos(transcript_cache_id);
  COMMENT ON TABLE transcript_cache IS '...';  -- one line: shared per-public-video transcript, keyed by (youtube_id, quality, language) = the requested tier; source = what was actually produced, set at completion; gcs_path is the canonical copy
  ```
  Use the timestamp type the surrounding schema uses (check `ingest_jobs` in 015 and match it; do not
  mix `TIMESTAMP` and `TIMESTAMPTZ` within T1/T2 tables). `gen_random_uuid()` requires `pgcrypto` or PG13+;
  015 already relies on whatever `ingest_jobs.id` uses — copy that default verbatim.
- `migrations/017_transcript_cache.down.sql`: drop the index on videos, drop the FK
  (`ALTER TABLE videos DROP CONSTRAINT IF EXISTS fk_videos_transcript_cache`), drop the table. Note in
  the header that `videos.transcript_cache_id` values are left in place (they were nullable, unreferenced
  before 017), so a rollback is safe but a re-apply gets dangling ids only if rows were stamped between;
  017 up therefore ends with
  `UPDATE videos SET transcript_cache_id = NULL WHERE transcript_cache_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM transcript_cache c WHERE c.id = videos.transcript_cache_id)`
  *before* adding the FK (idempotent, no-op on a fresh DB, and the only way the FK can be added after a
  rollback). Say so in both headers.
- `database/init.sql`: mirror the same statements after the 015/016 block (after
  "videos: provenance and transcript columns" at ~L1217, since the FK needs the column). Never edit
  `init.sql` alone.
- `scripts/validate-migration-017.sh`, cloned from `validate-migration-015-016.sh`: baseline =
  `git show main:database/init.sql` (must already contain `ingest_jobs` and `transcript_cache_id` and must
  NOT contain `transcript_cache (`, otherwise refuse as contaminated); order A fresh working-tree
  `init.sql`; order B main `init.sql` + 017 via psql; order R main `init.sql` + the compiled runner
  (`npm run build` first) applying 017 and recording it in `schema_migrations`; idempotency (apply 017
  twice); down then up; assertions: table exists, UNIQUE on `(youtube_id, quality, language)`,
  `fk_videos_transcript_cache` present, the three CHECKs reject bad values (and `source` accepts NULL), an insert of a duplicate `(youtube_id, quality, language)` fails while the same video under the other quality succeeds,
  `ON DELETE SET NULL` nulls `videos.transcript_cache_id` when the cache row is deleted, and the pre-FK
  `UPDATE` cleans a planted dangling id. The script output goes into the review artifact verbatim.

**Models** (`src/db/models/`)

- New `TranscriptCache.ts`: fields as above (`youtubeId`, `quality: 'standard'|'whisper'`, `language`, `source: 'captions'|'whisper'|null`,
  `status: 'processing'|'completed'|'failed'`, `gcsPath`, `durationSeconds`, `title`, `channelTitle`,
  `error`, `completedAt`), `tableName: 'transcript_cache'`, underscored field mapping like `IngestJob.ts`,
  VARCHAR columns typed as `DataTypes.STRING` (not ENUM; the CHECK lives in SQL, same as `IngestJob`
  says in its header), `associate(models)`: `hasMany(models.Video, { foreignKey: 'transcriptCacheId', as: 'videos' })`.
- `Video.ts`: `belongsTo(models.TranscriptCache, { foreignKey: 'transcriptCacheId', as: 'transcriptCache' })`.
  `transcriptCacheId` already exists as an attribute (015); make sure it is in the creation-optional list.
- `src/app.ts:410` models record: add `TranscriptCache` (KC-16 comment explains why; a model absent here
  never gets `associate()` called).

**Services**

- `src/services/transcription/transcriptMemoryService.ts`:
  - Split `processTranscript(completionData)` (L579–750) into
    `private async resolveVideoForCompletion(completionData): Promise<Video | 'widget-content' | null>`
    (the lookup ladder L590–625 exactly as is, including the two `tryImportAsWidgetContent` returns, which
    become the `'widget-content'` sentinel handled by the caller) and
    `async importTranscriptForVideo(video: Video, transcriptData: TranscriptData, ctx: { videoUrl?: string; messageId?: string }): Promise<void>`
    (L628–705: status 90/`memory_import` → channel → `resolveForChannel` → import request → 95 →
    `importToChatCopilot` → `completed` 100 + widget status + `transcriptImported` event; on failure
    `failed` 90 + `transcriptImportError` event, same messages). `processTranscript` becomes: resolve →
    download from `transcript_location` → `importTranscriptForVideo`. The GCS download stays in
    `processTranscript` so P3's cache-import worker can call `importTranscriptForVideo` with data it
    fetched from the cache path. Export the `TranscriptData` interface (P3 needs it). Public, not private,
    for `importTranscriptForVideo` (it is the P3 entry point); keep everything else private.
  - **Cache hook** at the end of the success branch of `importTranscriptForVideo`, *after*
    `updateVideoStatus(..., 'completed', 100, 'completed')` so the T1 accounting is unaffected and guarded
    by try/catch that only logs: `await transcriptCacheService.recordCompletion({ video, transcriptLocation, completion })`
    where `completion` carries the new optional fields. To get them there, widen `VideoCompletionMessage`
    with `transcript_source?: 'captions'|'whisper'; language?: string; duration_seconds?: number; title?: string; channel_title?: string`
    and pass `completionData` through `ctx`.
- New `src/services/transcription/transcriptCacheService.ts` (class + singleton like the others; logger,
  relative imports):
  - `cacheBucket()` → `process.env.TRANSCRIPT_CACHE_BUCKET || 'rag-widget-transcription-outputs'`.
  - `canonicalPath(youtubeId, quality, language)` → `transcript-cache/${youtubeId}/${quality}-${language}.json`;
    `canonicalGcsUri(...)` → `gs://${bucket}/${path}`. `language` is lower-cased and validated against
    `/^[a-z]{2,3}(-[a-z0-9]{2,8})?$/i`, else `'en'` (worker sends BCP-47-ish track codes like `en-US`).
  - `findOrCreate(youtubeId, quality, language, { transaction? })`: `sequelize.query` with
    `INSERT INTO transcript_cache (youtube_id, quality, language, status) VALUES (...) ON CONFLICT (youtube_id, quality, language) DO NOTHING RETURNING id`
    then `TranscriptCache.findOne` on the key; returns `{ row, created: boolean }`. (Written here because the
    row creation must be one statement; P3 uses `created` to decide who publishes.)
  - `copyToCache(fromGcsUri, youtubeId, quality, language)`: parse `gs://bucket/path` the way
    `downloadTranscriptFromGCS` does, `storage.bucket(src).file(path).copy(storage.bucket(cacheBucket()).file(canonicalPath(...)))`
    (server-side copy, no download; overwrites: the canonical object for a key is always the latest
    completion). Returns the canonical URI.
  - `recordCompletion({ video, transcriptLocation, completion })`: derive
    `quality` = the row `video.transcriptCacheId` points to when set (P3 sets it at claim time), else the
    video's ingest job `quality` (`video.ingestJobId` → `IngestJob.quality`), else `'standard'`;
    `source = completion.transcript_source ?? 'whisper'`, `language = normalizeLanguage(completion.language ?? video.language)`,
    `durationSeconds = completion.duration_seconds ?? video.durationSeconds ?? null`; `findOrCreate(youtubeId, quality, language)`; `copyToCache`;
    `TranscriptCache.update({ status: 'completed', source, gcsPath, durationSeconds, title: completion.title ?? video.title, channelTitle: completion.channel_title ?? video.sourceYoutubeChannelTitle ?? null, error: null, completedAt: now }, { where: { id } })`;
    then `Video.update({ transcriptCacheId: id, transcriptSource: source, language }, { where: { id: video.id } })`.
    Any throw is caught by the caller's guard; log at error level with the key.
  - `markFailed(id, error)` (used by P3 when the creator's job fails; defined here so the status set is
    complete, with a unit test).
- `src/services/messaging/pubSubService.ts`: `publishVideoProcessingMessage` input gains
  `quality?: 'standard'|'whisper'; language?: string`; spread into the message only when present
  (worker treats absence as `standard`/`'en'`, R4). `model_type` untouched.
- `src/services/processing/videoProcessor.ts`: `queueVideosForProcessing` includes
  `{ model: IngestJob, as: 'ingestJob', attributes: ['quality','language'], required: false }` in the
  `Video.findAll` and passes `quality: video.ingestJob?.quality`, `language: video.ingestJob?.language ?? video.language ?? undefined`.
  Dashboard videos have no job → no fields → worker default. Log line gains `quality`.
- `src/config/environment.ts`: no new key required (the bucket is read via `process.env` in the service to
  keep the config shape untouched); mention `TRANSCRIPT_CACHE_BUCKET` in the k3s overlay only on the
  deploy checklist (default is right for production).

### Tests (jest; `tests/unit/...` node project; mocks as in the neighbouring tests)

1. `tests/unit/services/transcription/transcriptCacheService.test.ts`: `canonicalPath`/URI formatting (by
   quality) and the exported `normalizeLanguage` table; `findOrCreate` returns `created: true` on the first call and `false` when
   the mocked `sequelize.query` returns no row; `copyToCache` calls `file.copy` with the canonical
   destination (mock `@google-cloud/storage`) and returns the URI; `recordCompletion` with and without the
   P1 fields (defaults: `source` `whisper`, `language` video.language then `'en'`, `quality` from the pointed
   row, else the job, else `standard`), sets `source` on the row, stamps the video, and tolerates a storage throw
   by rethrowing (the caller guards).
2. `tests/unit/services/transcription/transcriptMemoryService.split.test.ts`: `resolveVideoForCompletion`
   ladder (correlation id → UUID → unambiguous YouTube id → widget-content sentinel) with the same mocks as
   `transcriptMemoryService.test.ts`; `importTranscriptForVideo` success path calls `updateVideoStatus`
   90 → 95 → 100 in order and then `transcriptCacheService.recordCompletion` once; a cache throw does not
   change the video's `completed` status or the emitted events; import failure sets `failed` and never calls
   `recordCompletion`.
3. Existing `transcriptMemoryService.test.ts`, `transcriptMemoryService.enrichment.test.ts`,
   `ingestCompletionFlow.test.ts`, `videoProcStatusSubscriber.test.ts` stay green **unchanged** (if one needs a
   new `jest.mock` for `transcriptCacheService`, add the mock in that file and say so in the handoff; do not
   alter assertions).
4. `tests/unit/services/processing/videoProcessor.quality.test.ts`: a video with an ingest job publishes
   `quality`/`language`; a dashboard video publishes neither key; `model_type` still present.
5. `tests/unit/services/messaging/pubSubService.test.ts` (extend or add): message spread includes the two
   keys only when provided.
6. Migration: `scripts/validate-migration-017.sh` passing, output pasted into the review artifact.
7. Guardrails: `nameGuardrail.test.ts` and `collectionNameRegression.test.ts` green (nothing here names a
   collection; the resolver is untouched).

### Done criteria

- Full `npx jest --ci` at 0 failures (see §1 for the known load-sensitive file), `npm run lint` 0 errors
  and ≤1168 warnings, `npm run build` clean (the migration runner is compiled by it).
- 017 + `.down.sql` + `init.sql` mirror + validation script all committed; script run recorded.
- Committed on the branch; review artifacts under `docs/review/t2-p2/` as in T1.
- Not verified in this phase (say so in the handoff): a real GCS copy (mocked), the live completion from
  a P1 worker (contract only), the IAM fix (owner). Deploy checklist items for the lead: bucket IAM
  (blocking), `TRANSCRIPT_CACHE_BUCKET` if ever different, first live completion shows a `transcript_cache`
  row with `status='completed'` and an object at the canonical path.

### Stop-and-escalate triggers

- `ingest_jobs.id` default is not `gen_random_uuid()` and no equivalent is available (tell the lead which
  default 015 used; use the same).
- `Video.findAll` with the `ingestJob` include breaks an existing test's mock shape in a way that needs
  assertion changes.
- Any need to touch `knowledgeContextResolver.ts`, `tokenTrackingService.ts`, `ingestJobService.ts`
  accounting, or `v1*` controllers in this phase.

### What P3 will build on (so nothing here is designed twice)

`findOrCreate(..).created`, `markFailed`, `canonicalGcsUri`, the exported `TranscriptData`, and the public
`importTranscriptForVideo(video, data, ctx)` are the P3 entry points: accept-time cache check, the
`cache-import` BullMQ worker (download from `canonicalGcsUri` with the existing array-format parser →
`importTranscriptForVideo`), the `waiting_cache` stage and the fan-out on `recordCompletion`.

## 11. Lead rulings on the P2 plan; P2 cleared (2026-10-17, intake-lead)

- **(a) Cache rows for every completed video, including dashboard-initiated — accepted.** The cache is
  per public YouTube video, not per buyer; a dashboard transcript is the same content and costs nothing
  extra to record. The ToS/takedown item in the plan's risk list covers both origins.
- **(b) Canonical object overwritten on each new completion for the same key — accepted.** Same key means
  same video, source and language; the newest transcript is the one we want. GCS object writes are
  atomic per generation, so a P3 reader never sees a partial object.
- **Added rulings (small, build them into P2 so P3 does not change signatures):**
  1. `importTranscriptForVideo(video, data, ctx)` takes `ctx.fromCache?: boolean`; when true the
     completion hook (`recordCompletion`) is skipped. P3's cache-import worker sets it; otherwise a cache
     hit would re-copy the canonical object onto itself and re-stamp the row.
  2. Language normalisation (lower-case + the regex fallback to `'en'`) lives in exactly one exported
     function in `transcriptCacheService` and every caller of the `(youtube_id, source, language)` key,
     including P3's accept-time lookup, goes through it. The UNIQUE key is only useful if both sides
     normalise identically.
  3. `recordCompletion` order stays: copy object first, then mark the row `completed`, then stamp the
     video. A row is never `completed` without its object.
- Everything else in §10 stands as written. Stop-and-escalate triggers acknowledged.

**P2 cleared.** Planner queues `feat/t2-cache-schema-import` to the builder now, routine priority, with the
note "start after the P1 handoff to review" so the builder finishes the worker first.

---

## 12. Phase-3 plan: `feat/t2-cache-hit-dedupe` (rag-widget; drafted 2026-10-17 against the P2 head-to-be; cleared §13 with one lookup refinement; queue to the builder once P2 has a head)

### Objective

Make the cache do its job: a video that is already cached is imported from the canonical object in
seconds with no Pub/Sub message and no Replicate spend; a video that is being transcribed right now is
not transcribed twice; a video nobody has is transcribed exactly once by the first request and shared
with the rest. Plus the stale-job sweep so nothing can sit in `processing`/`waiting_cache` forever.
No new `/v1` routes (P4). The money model is untouched: every buyer is charged at accept time as in T1,
hits and fresh cost the same, failures refund through `onVideoTerminal` exactly as today.

### One ruling P3 needs before P2 builds its migration (R5, see §13 for the lead's answer)

The plan keys the cache on `(youtube_id, source, language)` with `source ∈ {captions, whisper}`. A
`standard` request does not know its source until the worker finishes (captions, or Whisper fallback,
F3/R4). So the in-flight dedupe row for a standard request cannot be keyed on `source` without either a
provisional value that may turn out wrong or a second column. Three ways out:

1. **Recommended: key on the requested tier.** 017 gets `quality VARCHAR(16) NOT NULL CHECK (quality IN ('standard','whisper'))`,
   the UNIQUE key becomes `(youtube_id, quality, language)`, and `source` becomes **nullable**, filled at
   completion with what was actually produced (the CHECK stays). Canonical path:
   `transcript-cache/<ytId>/<quality>-<lang>.json`. Lookup rule: a `whisper` request is served by a
   completed `whisper` row, or (§13 refinement) by a completed `standard` row whose `source = 'whisper'` (same
   artefact); a `standard` request is served by a completed `standard` row, else by a completed
   `whisper` row (strictly better, same price); in-flight: `standard` waits on a processing `standard` or
   `whisper` row, `whisper` waits only on a processing `whisper` row. This is the P2 amendment: 017's
   column list, UNIQUE, `TranscriptCache` model, `findOrCreate` signature (`quality` instead of `source`),
   `canonicalPath`, and `recordCompletion` (sets `source` from the completion, defaulting to `'whisper'`).
   Nothing else in §10 moves. P2 is queued but not started, so this is cheap now and expensive later.
2. Provisional row under `source='captions'` for standard requests; when the completion reports
   `whisper`, mark the provisional row failed, create/complete the `whisper` row and re-point every waiter
   before importing them. Schema untouched; two rows per fallback; `source` is a lie for the life of the
   in-flight row.
3. Keep the key as written and simply do not dedupe standard requests in flight (only hits and whisper
   dedupe). Loses most of the "transcribed once" benefit for the default tier.

The rest of this section is written for option 1; the words `quality` and `source` below follow it.

### Assumptions

- Branch `feat/t2-cache-hit-dedupe` off the P2 head (`feat/t2-cache-schema-import`, sha to be reported
  by the builder). Never commit to `main`, never push.
- R1 holds: waiting is `processing_status='pending'` + `processing_stage='waiting_cache'` +
  `transcript_cache_id`. A cache hit in progress is `processing_status='processing'`,
  `processing_stage='cache_import'`.
- The single choke point for "should this video be transcribed?" is `videoProcessorService.queueVideosForProcessing`,
  which both `/v1` (`ingestJobService.accept`) and the dashboard (`videoController`) call (F3). So the cache
  serves both. Dashboard videos have no job → `quality='standard'`, `language = video.language ?? 'en'`
  (normalised by the one exported function, §11 addition 2).
- Redis down ⇒ BullMQ unavailable ⇒ **fall back to publishing to Pub/Sub** for that video (log a warning).
  A paid video must never be stranded on a cache outage; one extra transcription is the accepted cost
  (same spirit as the documented idempotency fail-open policy in `rag-widget/CLAUDE.md`).
- The worker is contract-only (F3/R4): P3 never reads `correlation.cache_id`; the creator's video row
  carries `transcript_cache_id`, which is enough.
- Nothing here names a Qdrant collection; the import still goes through `importTranscriptForVideo` →
  `resolveForChannel`.

### Files to touch

**Dispatch (the cache decision)**

- `src/services/transcription/transcriptCacheService.ts` (P2 file) gains
  `async claim(video: Video, quality: IngestQuality, language: string): Promise<ClaimResult>` where
  `ClaimResult = { kind: 'hit', row } | { kind: 'wait', row } | { kind: 'create', row }`:
  1. `lang = normalizeLanguage(language)`;
  2. `completed` = for `standard`: `findOne({ youtubeId, language: lang, status: 'completed', quality: ['standard','whisper'] })`
     preferring `whisper` when both exist (sort explicitly); for `whisper`:
     `findOne({ youtubeId, language: lang, status: 'completed', [Op.or]: [{ quality: 'whisper' }, { quality: 'standard', source: 'whisper' }] })`
     (§13 refinement) → `hit`;
  3. else `inflight = findOne({ ... status: 'processing', same quality filter })` → `wait`;
  4. else `findOrCreate(youtubeId, quality, lang)`; `created` → `create`; not created (lost the race) →
     re-run steps 2–3 once (the winner is either completed already or processing) and return that; if
     the row is `failed`, reset it to `processing` with `error = null` atomically
     (`UPDATE … WHERE id = ? AND status = 'failed'` affected 1 → `create`, else loop once more).
  All in one small Sequelize transaction per video so a `failed → processing` reset cannot double-claim.
- `src/services/processing/videoProcessor.ts` `queueVideosForProcessing`: per video, before the existing
  publish: `quality`/`language` as resolved in P2; `const claim = await transcriptCacheService.claim(video, quality, language)`:
  - `hit` → `video.update({ transcriptCacheId: row.id, processingStatus: 'processing', processingProgress: 0, processingStage: 'cache_import' })`
    then `await cacheImportQueue.enqueue({ videoId: video.id, cacheId: row.id })`; on enqueue throw →
    log warning, fall through to the existing publish path with `processingStage` reset (Redis-down
    fallback). Counts as queued.
  - `wait` → `video.update({ transcriptCacheId: row.id, processingStatus: 'pending', processingProgress: 0, processingStage: 'waiting_cache' })`.
    Counts as queued. **No Pub/Sub.**
  - `create` → `video.update({ transcriptCacheId: row.id })` then the existing publish (with `quality`,
    `language`) and the existing `processing` status write. On publish throw: `transcriptCacheService.markFailed(row.id, reason)`
    + release any waiters (there are none yet, but the call is the same `onCreatorFailed`) and rethrow so the
    existing error handling (`accept()` refunds) runs.
  The claim happens only when the video is not already `completed` (dashboard "re-process" of a
  completed video keeps today's behaviour: it publishes; a claim on a completed video would be a hit
  onto itself).

**Queue and worker**

- New `src/services/transcription/cacheImportQueue.ts`: lazy `new Queue('cache-import', { connection: {host, port} from REDIS_HOST/REDIS_PORT (same as uspService), defaultJobOptions: { attempts: 3, backoff: { type: 'exponential', delay: 5000 }, removeOnComplete: 500, removeOnFail: 1000 } })`;
  `enqueue({ videoId, cacheId })` with `jobId: \`cache-import:${videoId}\`` (BullMQ dedupes by jobId, so a
  double fan-out cannot import twice); `close()`.
- New `src/services/transcription/cacheImportWorker.ts`: `startCacheImportWorker()` / `stopCacheImportWorker()`
  mirroring `uspWorker.ts` (`new Worker('cache-import', handler, { connection, concurrency: Number(process.env.CACHE_IMPORT_CONCURRENCY || 2) })`).
  Handler: load `Video.findByPk(videoId)` and `TranscriptCache.findByPk(cacheId)`; if video missing or
  already `completed` → return `{ skipped: true }`; if row not `completed` → throw (retry; after the
  last attempt the `failed` event marks the video failed, see below); `updateVideoStatus`-equivalent write
  `processing 90 cache_import` (use the same public path P2 exposes, or make `updateVideoStatus` public in
  P2's split — builder picks, says which); `data = await transcriptCacheService.readTranscript(row)`
  (new: downloads `row.gcsPath` with the array-format parser lifted from `downloadTranscriptFromGCS`,
  which P2 kept private — move the parser into `transcriptCacheService.parseTranscriptObject(raw)` and have
  both call it); then `await transcriptMemoryService.importTranscriptForVideo(video, data, { fromCache: true, videoUrl: \`https://www.youtube.com/watch?v=${video.youtubeId}\` })`.
  `worker.on('failed')` after final attempt: `Video.update({ processingStatus: 'failed', processingError }, { where: { id, processingStatus: { [Op.ne]: 'completed' } } })`
  and `ingestJobService.onVideoTerminal(videoId, 'failed', msg)` (refund) and the WebSocket broadcast the
  other sinks emit (reuse `transcriptMemoryService`'s event if the status write is made through it).
- `src/app.ts`: start the worker next to `startUSPWorker()` (same env guard, skipped under test), stop it
  in both shutdown paths next to `stopUSPWorker()`.

**Fan-out**

- `transcriptCacheService.recordCompletion` (P2) gains, after the stamp (§11 order), step 4:
  `waiters = Video.findAll({ where: { transcriptCacheId: row.id, processingStatus: 'pending', processingStage: 'waiting_cache' } })`;
  for each: `update({ processingStatus: 'processing', processingStage: 'cache_import' })` then
  `cacheImportQueue.enqueue`; an enqueue failure for a waiter logs and leaves the waiter in `waiting_cache`
  for the sweep (never throws out of the hook). Also run this fan-out when a completion arrives for a row
  that is *already* `completed` (late duplicate) — idempotent by `jobId`.
- `transcriptCacheService.onVideoTerminal(videoId, status, error)` (new), called right beside
  `ingestJobService.onVideoTerminal` in both terminal sinks (`transcriptMemoryService.updateVideoStatus`
  and `videoProcStatusSubscriber` L475) and from the worker's final-failure handler: if `status === 'failed'`
  and the video has `transcript_cache_id` and `processing_stage !== 'waiting_cache'` and
  `processing_stage !== 'cache_import'` (i.e. it is the creator) and the row is `processing` →
  `markFailed(row.id, error)` then for every waiter: `Video.update({ processingStatus: 'failed', processingStage: 'waiting_cache', processingError: \`Shared transcription failed: ${error}\` }, { where: { id, processingStatus: 'pending' } })`
  and `ingestJobService.onVideoTerminal(waiterId, 'failed', …)` (refund each). A waiter or a cache-import
  video failing never touches the row. Wrapped in try/catch, logged, never blocks the pipeline (same
  posture as the T1 accounting hook).

**Stale sweep**

- New `src/services/transcription/staleVideoSweep.ts`, a `setInterval` singleton modelled on
  `demoCleanupJob.ts` (`start()`/`stop()` idempotent; interval `STALE_SWEEP_INTERVAL_MINUTES` default 10;
  registered in `app.ts` beside `demoCleanupJob.start()` and stopped on shutdown). Each run, with
  `cutoff = now - STALE_VIDEO_TIMEOUT_MINUTES` (default 180; the worker's own cap is 4 h of *video*, but a
  4 h video is minutes of wall-clock on captions and well under 3 h on Whisper with 5 parallel chunks —
  the lead may prefer 360):
  1. **Stuck processing:** `videos` with `processing_status='processing'` and
     `processing_last_updated < cutoff` (or `NULL` and `updated_at < cutoff`) → mark `failed`,
     `processing_error='Timed out after N minutes without a status update'`, then
     `ingestJobService.onVideoTerminal` + `transcriptCacheService.onVideoTerminal` (so a stuck creator
     releases and refunds its waiters). Guarded by the `processing_status <> 'completed'` predicate.
  2. **Orphaned waiters:** `waiting_cache` videos whose row is `completed` (missed fan-out) → enqueue
     `cache-import`; whose row is `failed` → fail them as in `onVideoTerminal`; whose row is `processing`
     but has no creator video in `processing` and `updated_at < cutoff` → `markFailed` the row and fail the
     waiters. (A `waiting_cache` video is charged; it must always end in `completed` or a refund.)
  3. Log counts per bucket at info level; zero-work runs log at debug.
  One batch of at most `STALE_SWEEP_BATCH` (default 200) rows per bucket per run.

**Progress UX (small, no new strings in the UI)**

- `videoProcStatusSubscriber` is untouched. The dashboard shows `processingStage` only while
  `processing`, so `cache_import` appears as text for a few seconds and `waiting_cache` never shows (R1).
- `/v1` mappers: unchanged (`pending → queued`, `processing → ingesting`).

### Tests (jest, offline, node project)

1. `tests/unit/services/transcription/transcriptCacheService.claim.test.ts`: table for
   (quality × existing rows) → `hit|wait|create`, including standard served by a completed whisper row,
   whisper not served by a standard row, lost race resolves to `wait`/`hit`, `failed` row is reset and
   claimed once (two concurrent claims on a failed row: one `create`, one `wait`, via a mocked
   `UPDATE … affected` sequence), and `normalizeLanguage` is applied to the key.
2. `tests/unit/services/processing/videoProcessor.cache.test.ts` — **the plan's "a cache hit skips Pub/Sub"
   test:** with `claim` mocked to `hit`, `publishVideoProcessingMessage` is never called, `enqueue` is
   called once with the video and cache ids, status is `processing/cache_import`, return count 1; `wait` →
   no publish, no enqueue, `pending/waiting_cache`; `create` → publish called with `quality`/`language`,
   row id stamped; `hit` with `enqueue` throwing → publish called (fallback), warning logged;
   `create` with publish throwing → `markFailed` called and the error propagates.
3. `tests/unit/services/transcription/cacheImportWorker.test.ts`: handler with mocked models/services:
   happy path calls `readTranscript` then `importTranscriptForVideo` with `fromCache: true`; already
   completed video → skipped, no import; row not completed → throws; final-failure handler marks the video
   failed with the `<> completed` guard and calls `onVideoTerminal`.
4. `tests/unit/services/transcription/transcriptCacheService.fanout.test.ts`: `recordCompletion`
   enqueues one job per waiter and flips them to `processing/cache_import`; an enqueue throw leaves that
   waiter `waiting_cache` and the hook still resolves; `onVideoTerminal('failed')` for a creator marks the
   row failed and fails+refunds each waiter (calls `ingestJobService.onVideoTerminal` per waiter); for a
   waiter or a `cache_import` video it does nothing to the row.
5. `tests/unit/services/transcription/staleVideoSweep.test.ts`: each of the three buckets with fake
   timers; guard predicates in the `where`; batch cap; `start()` twice is one timer; `stop()` clears it.
6. `ingestCompletionFlow.test.ts` and `ingestJobService.test.ts` stay green with assertions unchanged
   (`videoProcessorService` is mocked there, so the accept path is unaffected).
7. Guardrails: `nameGuardrail.test.ts`, `collectionNameRegression.test.ts` green.

### Done criteria

- Full `npx jest --ci` 0 failures (§1 note), lint 0 errors / ≤1168 warnings, `npm run build` clean.
- Worker and sweep wired into `app.ts` start and both shutdown paths; neither starts under `NODE_ENV=test`.
- Env documented in the handoff: `CACHE_IMPORT_CONCURRENCY`, `STALE_SWEEP_INTERVAL_MINUTES`,
  `STALE_VIDEO_TIMEOUT_MINUTES`, `STALE_SWEEP_BATCH` (all defaulted; nothing required in the overlay).
- Review artifacts under `docs/review/t2-p3/`.
- Not verified here (lead's live checks for `release/t2`): the plan's "two keys submit the same video; the
  second is ready in seconds with no Pub/Sub message, and both are charged" (watch the transcriptor log for
  exactly one job; `GET /v1/jobs/{id}` for both; `/v1/usage` for both keys), a `whisper` request after a
  `standard` hit still transcribes, a stuck video is failed and refunded by the sweep (set
  `STALE_VIDEO_TIMEOUT_MINUTES=1` on a test pod only if the owner agrees), and a worker restart mid-import
  resumes the BullMQ job.

### Stop-and-escalate triggers

- R5 not ruled before the builder reaches `claim()` (the key shape decides the lookups).
- `Video.update` with the stage/status combinations above collides with the subscriber's `<> 'completed'`
  guard in a way that needs the guard changed.
- Anything that would require the worker contract to change (`correlation.cache_id` or a new request field)
  — P1 is in build/review and must not be reopened from here.
- Any temptation to put `collection` or channel naming into the cache path: the cache is keyed by YouTube
  id only, by design; the resolver is not involved.

## 13. Lead ruling R5 and P3 clearance (2026-10-17, intake-lead)

- **R5 — option 1 accepted: key the cache on the requested tier.** `transcript_cache` UNIQUE is
  `(youtube_id, quality, language)`, `quality VARCHAR(16) NOT NULL CHECK IN ('standard','whisper')`,
  `source` nullable and set at completion (CHECK kept). Canonical path
  `transcript-cache/<ytId>/<quality>-<lang>.json`. This amends the plan's design-summary line, which assumed
  the source is known at request time; it is not for `standard` (captions-first with Whisper fallback,
  R4). The owner's intent — one transcription per public video, hits and fresh at the same price — is
  preserved. The lead amends the plan text and tells the owner; the owner can veto before P2 builds 017.
- **Refinement to the lookup rule:** a `whisper` request may also be served by a completed `standard` row
  whose `source = 'whisper'` (it is the same artefact). Everything else as §12 option 1: `standard` served
  by a completed `standard` row, else a completed `whisper` row; in-flight `standard` waits on a processing
  `standard` or `whisper` row, `whisper` waits only on a processing `whisper` row.
- Redis-down fallback to Pub/Sub for a would-be cache hit — accepted (correctness over cost, matches the
  idempotency fail-open policy). Stale sweep as a `setInterval` singleton rather than a BullMQ repeatable
  job — accepted; it must be a no-op under `NODE_ENV=test` and log each video it fails.
- **P2 amendment:** planner amends §10 and the P2 packet (`qitem-20261017151428-2206b03269de31ad`) now,
  before the builder starts it. Migration 017 ships in the R5 shape; `.down.sql`, `init.sql` mirror and the
  validation script follow.

**P3 cleared**, to be queued to the builder once P2 has a head.

## 14a. P1 handed to review (2026-10-17 15:21Z)

Builder: `youtube-video-transcriptor` `feat/t2-captions-worker` @ `5e0b600` (unpushed), 55 pytest passing
(from a baseline of none). Carried to the lead's P1 deploy checklist, unverified in the phase: real caption
download through the proxy (the json3 fixture is synthetic), a possible PO-token skip on the android client,
the image build (`Dockerfile.optimized`), live Whisper fallback, SIGTERM drain on a real pod (relies on
`subscribe(await_callbacks_on_shutdown=True)`, present in google-cloud-pubsub 2.43 which the pinned
requirements provide). Builder moved on to P2 (amended packet).

---

## 14. Phase-4 plan: `feat/t2-transcript-endpoint-citations` (rag-widget; drafted 2026-10-17 against the P3 head-to-be; hand off only when intake-lead clears it and P3 has a head)

### Objective

Expose what the cache holds and fix what the query answers omit: `GET /v1/videos/{youtubeId}/transcript`
(ownership-gated, served from the canonical cache object) and `/v1` query `citations` filled from
chat-copilot's persisted message on both billing paths. Includes the OpenAPI change list for the lead
(§14.7). No schema change, no worker change, no new spend.

### Assumptions

- Branch `feat/t2-transcript-endpoint-citations` off the P3 head. Never commit to `main`, never push.
- R3 holds: `locator.url` yes, `locator.start_seconds` deferred (see R6 below for a rag-widget-only
  opportunity the lead may take or leave). F12 holds: collection tokens are T3, so T2 gates on ownership.
- The gateway needs no route change: `kubernetes/base/apisix/routes/v1-api.json` matches `/v1/*` for
  GET, and `requiredScopeFor` already returns `read` for any GET; `isSpendingRoute` is false for GET. Both
  get a unit assertion, not a code change.
- The endpoint reads only the cache (P2/P3 `transcriptCacheService.readTranscript(row)`); the worker's
  per-message output path is not persisted on `videos`, so a video completed before 017 has no transcript
  to serve and gets 404 with a clear detail (the lead may list "backfill cache rows for existing videos" as
  a later ops item; not T2).
- Chat-copilot is read-only for us: the persisted message is fetched over the same internal HTTP call
  `fetchLatestMessageUsage` already makes (`GET /chats/{chatId}/messages?skip=0&count=3`), and its
  `citations[]` items are `{ link, sourceContentType, sourceName, snippet, relevanceScore }` (System.Text.Json
  default camelCase; `CopilotChatMessage.Citations` has no `JsonPropertyName`, same as `tokenUsage`, which
  rag-widget already reads this way). What `link`/`sourceName` contain for a transcript hit is set inside
  chat-copilot's import process (`DocumentId = video_{VideoId}_{NNN}` goes in; the Kernel Memory citation
  comes out) and is **not verified locally**: the builder's unit tests cover both "link carries
  `video_<id>_<NNN>`" and "it does not", and the live check records the real shape.

### 14.1 `GET /v1/videos/{youtubeId}/transcript`

- `src/api/routes/v1Routes.ts`: `router.get('/videos/:youtubeId/transcript', getVideoTranscript);` beside
  the other GETs (no idempotency, no spend gate).
- New `src/api/controllers/v1/v1TranscriptController.ts` `getVideoTranscript`:
  1. `youtubeId` must match `/^[A-Za-z0-9_-]{11}$/` else 400 problem with `field: youtubeId`.
  2. `collection_id` (query) required string else 400; `format` ∈ `json|text`, default `json`, else 400.
  3. `authorizeCollectionAccess(principal, collection_id, 'read')` — move the `authorizeCollection`
     helper from `v1CollectionController.ts` into `services/programmaticApiKey/authorization.ts` as an
     exported function (404 when the channel is not a collection, as today) and have the collection
     controller import it. Behaviour identical; the P3 (T1) ruling that item getters do not filter by kind is
     untouched because this is a collection-scoped endpoint by design.
  4. `Video.findOne({ where: { channelId: collection.id, youtubeId, processingStatus: 'completed' } })`
     else 404 `No completed transcript for video '<id>' in collection '<cid>'.`
  5. Cache row: `video.transcriptCacheId` → `TranscriptCache.findByPk`, must be `status='completed'`;
     else fallback `TranscriptCache.findOne({ youtubeId, status: 'completed', language: normalizeLanguage(video.language) })`
     preferring `quality='whisper'`; else 404
     `Transcript for video '<id>' is not in the cache (imported before the transcript cache existed).`
  6. `data = await transcriptCacheService.readTranscript(row)`; GCS failure → 502 problem
     (`problems.badGateway` if it exists, else 500 via the error handler; say which).
  7. `json`: `{ youtube_id, source_id: <the id mapVideoSource emits for this video>, collection_id, transcript_source: row.source, language: row.language, duration_seconds: row.durationSeconds, title: row.title ?? video.title, segments: [{ start_seconds, end_seconds, text }] }`
     with the `"Spoken Words: "` prefix stripped from `text` (that prefix is an embedding hint, not
     content). `text`: `text/plain; charset=utf-8`, one line per segment `[H:MM:SS] <text>`.
  8. `Cache-Control: private, max-age=3600` on 200; `Content-Disposition` not set.
- `src/api/controllers/v1/mappers.ts`: nothing new except `mapVideoSource` gains `transcript_source` and
  `language` when present (nullable), which the OpenAPI list already carries from §8.
- Logging: one info line per 200 with key id, collection id, youtube id, format, segment count (no text).

### 14.2 Citations on `/v1/query`, `/v1/collections/{id}/query`, `/v1/chat`

- `src/services/widget/widgetService.ts`: replace `fetchLatestMessageUsage(chatId, headers)` with
  `fetchLatestAssistantMessage(chatId, headers): Promise<{ usage: {promptTokens, completionTokens}; citations: Array<{ link, sourceName, snippet, relevanceScore, sourceContentType }> }>`
  (same request, same newest-first `authorRole === '1'` pick, but choose the first assistant message, and
  read `tokenUsage` from it if present; `citations` default `[]`). In both the non-streaming path
  (L418–424) and the SSE path (L300–326): when `data.sources` is empty and the fetched message has
  citations, set `sources = citations.map(c => ({ documentId: c.link || c.sourceName, title: c.sourceName, relevanceScore: c.relevanceScore, snippet: c.snippet }))`.
  The streaming branch that returns `sources: []` (L364) gets the same fetch after the stream ends (R3
  "if cheap": it is one GET, and `/v1/chat` already makes it for usage).
  When both token numbers are zero, log at debug the keys of the persisted `tokenUsage` object (or
  "absent") so the live check can see why `input_tokens` is 0 without a code change.
- `src/services/v1/v1QueryService.ts` `mapCitations(sources, channel)`:
  - `source_id`: if `documentId` matches `/^video_([0-9a-f-]{36}|[A-Za-z0-9_-]{11})_(\d{3})$/` use group 1,
    else the raw `documentId`. (Group 1 is whatever rag-widget sent as `contentId` at import, which is the
    completion's `video_id`: the DB UUID since T0, a YouTube id for pre-T0 imports.)
  - `locator.url`: resolve the ids above against `Video.findAll({ where: { channelId: channel.id, [Op.or]: [{ id: uuids }, { youtubeId: ytIds }] }, attributes: ['id','youtubeId'] })`
    once per response; for each resolved video `https://www.youtube.com/watch?v=<youtubeId>`; unresolved →
    `locator: {}` as today. Dedupe citations by `source_id` keeping the highest `score`.
  - `type` stays `'video'` (transcript sources only in T2).
- **R6 (optional, lead's call):** when group 2 (`NNN`, the segment index at import) is present and the
  resolved video has a completed cache row, `start_seconds` = `segments[NNN].start_seconds` from the cache
  object (one `readTranscript` per distinct video per response, bounded by the citation count, ≤ 10). This
  would make `locator.start_seconds` rag-widget-only without reopening R3's chat-copilot deferral. Cost:
  up to N small GCS reads per query. If declined, nothing else in 14.2 changes.

### 14.3 Forward-auth and gateway

- `tests/unit/api/controllers/v1ForwardAuthController.test.ts` gains two assertions:
  `requiredScopeFor('GET','/v1/videos/abcdefghijk/transcript') === 'read'` and
  `isSpendingRoute(...) === false`. No code change expected; if either fails, change the function, not the
  test.
- APISIX: no change (`/v1/*`). mcp-shim: no change (T4 adds tools).

### 14.4 Tests

1. `tests/unit/api/controllers/v1TranscriptController.test.ts` (mocks as `v1CollectionController.test.ts`):
   400 bad youtube id / missing `collection_id` / bad `format`; 404 collection not owned / not a
   collection; 404 no completed video; 404 no cache row (both the pointed and the fallback lookup); 200
   json with the exact field set, prefix stripped, `Cache-Control` set; 200 text with `[H:MM:SS]` lines;
   502/500 on a `readTranscript` throw.
2. `tests/unit/services/widget/widgetService.citations.test.ts`: `fetchLatestAssistantMessage` parses
   usage and citations from a mocked fetch; non-streaming and SSE paths populate `sources` only when
   `data.sources` is empty; zero-usage debug log fires.
3. `tests/unit/services/v1/v1QueryService.test.ts` (extend): `mapCitations` table (`video_<uuid>_007`,
   `video_<ytid>_012`, unknown id); `locator.url` set only for resolved videos; dedupe; both billing paths
   return non-empty `citations` when sources exist; R6 cases if accepted.
4. `v1ForwardAuthController.test.ts` additions (14.3).
5. Existing `v1QueryService.test.ts`, `v1CollectionController.test.ts`, `v1TranscribeFlow.test.ts` green
   with assertions unchanged.
6. Guardrails: `nameGuardrail.test.ts`, `collectionNameRegression.test.ts` green.

### 14.5 Done criteria

- Full `npx jest --ci` 0 failures (§1 note), lint 0 errors / ≤1168 warnings, `npm run build` clean.
- Review artifacts under `docs/review/t2-p4/`.
- Not verified here (lead's live checks for `release/t2`): the real `link`/`sourceName` shape of a
  transcript citation (record it in §16-style results; it decides whether `source_id` resolves);
  `citations` non-empty on `/v1/query` and `/v1/collections/{id}/query` against a collection with an
  ingested video; `input_tokens` non-zero or the debug line explaining why; `GET …/transcript` 200 json and
  text for an owned collection, 404 for another key's collection, 404 for a pre-T2 video.

### 14.6 Stop-and-escalate triggers

- The persisted message endpoint returns citations in a shape that cannot be mapped without a
  chat-copilot change (then ship the endpoint half and report the citation half as blocked, do not patch
  chat-copilot).
- Any need to persist the worker's output path on `videos` to serve pre-T2 transcripts (that is a schema
  change; a later ops backfill is the lead's call).
- Any need to change `authorizeChannelAccess` semantics (kind filter) beyond moving the existing helper.

### 14.7 OpenAPI change list for the lead (`openapi/openapi-v1.yaml`)

1. **New path `GET /v1/videos/{youtubeId}/transcript`** — tag Collections (or a new Transcripts tag),
   security as other `read` endpoints, not a spending route. Parameters: `youtubeId` path (string,
   pattern `^[A-Za-z0-9_-]{11}$`), `collection_id` query (string, uuid, **required** in T2; T3 adds the
   `collection_token` alternative), `format` query (enum `json|text`, default `json`). Responses: 200
   `application/json` → new schema `Transcript` `{ youtube_id, source_id, collection_id, transcript_source (enum captions|whisper, nullable), language, duration_seconds (integer, nullable), title, segments: [TranscriptSegment { start_seconds (number), end_seconds (number), text }] }`;
   200 `text/plain` (string, one `[H:MM:SS] text` line per segment); 400 problem (validation); 404 problem
   (collection not owned / video not completed in it / not cached); 401/403/429 as everywhere. Header
   `Cache-Control: private, max-age=3600`.
2. **`VideoCitation.locator`**: keep `start_seconds` (number, optional) and `url` (uri, optional); add a
   description line that `url` is the watch URL and `start_seconds` may be absent (deferred per R3; present
   only if R6 is accepted). `CitationBase.source_id` description: "the video's source id when the citation
   resolves to a source in the queried collection/channel; otherwise the retriever's document id".
3. **`VideoSource` (the item `mapVideoSource` emits)**: add `transcript_source` (enum captions|whisper,
   nullable) and `language` (string, nullable) — from §8.
4. **`IngestQuote`/`IngestJob` video items** (from §8, if not already there after T1): `transcript_source`
   and `language` optional on each line.
5. `QueryResponse.citations` description: "populated for transcript-grounded answers since T2; empty
   when retrieval returned no transcript passages".
6. No change to `/v1/transcribe`, `/v1/quote`, `/v1/jobs/{id}`, `/v1/usage`, or the problem schemas.

## 15. Lead rulings on the P4 plan; P4 cleared (2026-10-17, intake-lead)

- **R6 — accepted, best-effort and bounded.** Derive `locator.start_seconds` in rag-widget from the
  citation's segment index and the cache object: at most 10 object reads per query, issued in parallel,
  with a 2 s overall timeout, and a small in-process LRU keyed by cache row id so repeated queries over
  the same collection do not re-read. Any failure or timeout yields a citation without `start_seconds`;
  it never fails or delays the answer beyond the timeout. Pre-017 videos (no cache row) get no
  `start_seconds`. R3's "deferred" becomes "derived in rag-widget", no chat-copilot change.
- **Transcript endpoint for pre-017 videos → 404 with a clear detail — accepted for T2.** Backfilling
  `transcript_cache` from existing worker outputs is an ops item; the lead adds it to the plan's open
  items. The detail text must say the transcript predates the cache, not "not found".
- **Ownership gate via `collection_id` required — accepted** (T3 adds `collection_token`, same as T1's
  deferral). GET is a read scope, not a spending route: the forward-auth assertions the plan adds are
  the proof.
- Citation mapping across the non-streaming, SSE and `/v1/chat` paths — accepted. The live check records
  the real `link`/`sourceName` shape of a transcript citation, since it cannot be verified locally; if the
  shape differs from both forms the tests cover, that is a P4 rework, not a deferral.
- OpenAPI: the lead mirrors §14.7 items 1–5 from the code once P4 is handed to review, as in T1.

**P4 cleared**, to be queued to the builder once P3 has a head. T2 planning is complete: P1 in rework,
P2 building, P3 and P4 cleared and waiting on heads.

## 16. P1 closed (2026-10-17 15:26Z)

Reviewer cleared `feat/t2-captions-worker` @ `8f56f05` after one rework round (cap bypass on missing
duration — MUST-FIX; chained rolling-caption repeat — HIGH). Reviewer evidence:
`docs/review/t2-p1/01-review-reviewer.md`, `repro.py.txt`, `repro-result.txt`, `02-rereview-reviewer.md`,
`repro-fixed-result.txt`; independent 67 pytest + the 3 repros pass; Pub/Sub floor `>=2.13.0` verified
adequate against the v2.13.0 source. Lead's independent run in a throwaway worktree at `8f56f05`:
67 passed, four modules compile, Dockerfile COPY lines present. Final head with the two re-review
artifacts committed: `4342ebf` (docs only on top of `8f56f05`, verified by the lead).
Deploy checklist: `T2_P1_DEPLOY_CHECKLIST.md`. Builder continues P2.

## 17. P2 handed to review (2026-10-17 15:35Z)

Builder: rag-widget `feat/t2-cache-schema-import` @ `37a222a` off `main` `0863726` (unpushed). jest 1221
passed / 0 failed (baseline 1168 passed), lint 0 / 1168, build ok, `validate-migration-017.sh` 40 PASS.
Handoff note `docs/review/t2-p2/00-builder-handoff.md`. Lead spot-check: 017 is in the R5 shape
(UNIQUE on `youtube_id, quality, language`). P3 queues on this head.

## 18. Ruling R7 — cache row identity is the requested key, not the completion language (2026-10-17, intake-lead)

Reviewer repro (P2 @ `37a222a`, `docs/review/t2-p2/repro-language.test.ts.txt`): creator video points to a
`processing` row `(ytId, standard, en)`; the P1 worker reports `language = en-US`; `recordCompletion`
creates and completes `(ytId, standard, en-us)` and re-points the creator, leaving the original row
`processing` with P3's waiters attached to it. §10's "language = completion.language" contradicts the
stable claim/fan-out key of §12/§13. Ruling:

1. **The row the video points to is the row that completes.** `recordCompletion` never creates a
   different row when `video.transcript_cache_id` is set. The key `(youtube_id, quality, language)` is
   the *requested* tier and *requested* language (normalised by the one function, §11), fixed at claim
   time; the canonical path uses that key.
2. **Actual track language is a separate attribute.** 017 gains `track_language VARCHAR(16) NULL` on
   `transcript_cache`, set at completion from the worker's `language` (nullable when unknown). `source`
   stays the actual source. `.down.sql`, `init.sql` mirror and the validation script follow.
3. **No pointer (legacy/dashboard video completed without a claim):** `findOrCreate` on
   `(ytId, quality ?? 'standard', requested = ingestJob.language ?? video.language ?? 'en')`, never on
   the completion language, then complete that row.
4. **`videos.language`** is stamped with the actual track language when the worker reports one,
   otherwise left unchanged; `videos.transcript_source` with the actual source. P3's accept-time lookup
   uses the *requested* language from the job (dashboard: `video.language ?? 'en'`), so a video
   re-requested in `en` still hits the `(standard, en)` row even if its track was `en-US`.

MUST-FIX on P2 (`feat/t2-cache-schema-import`); P3 (`feat/t2-cache-hit-dedupe`, already started on
`37a222a`) merges the rework forward. §10 and §12 are to be read with this ruling.

### 18a. P2 rework back with review (15:40Z)

`feat/t2-cache-schema-import` @ `a1c9ae0`: completion keeps the claimed requested key; `track_language`
added to 017 (lead spot-check: present in 017 and mirrored in `init.sql`); jest 1225 / 0, lint 0 / 1168,
validate-017 42 PASS. Builder corrected its earlier figure: the first validation run was 39 PASS, not 40.
Rework merged forward into `feat/t2-cache-hit-dedupe`; P3 resumed.

### 14.8 R7 adjustments to the P4 plan (planner, 2026-10-17, after §18)

Read §14 with ruling R7 (§18):

- **14.1 step 5 (fallback lookup when the video has no cache pointer):** look up by the *requested*
  language, never the track language: `normalizeLanguage(ingestJob?.language ?? video.language ?? 'en')`
  via the one exported function, matching R7 point 3. (`videos.language` may now hold the actual track
  language, so it is only the last resort.)
- **14.1 step 7 (json shape):** expose both attributes: `language` = the row's requested key language,
  `track_language` = `row.trackLanguage` (nullable). `transcript_source` = `row.source` as before.
- **`mapVideoSource`:** `language` is `videos.language` (actual track language when the worker reported
  one, else the requested one); no `track_language` on the source item.
- **14.7 OpenAPI item 1:** `Transcript` gains `track_language` (string, nullable) with the description
  "caption track actually used; may differ from the requested `language`".
- R6 (`start_seconds` from the cache object) is unaffected: it reads the row the video points to.

## 19. P2 closed (2026-10-17 15:43Z)

Reviewer cleared `feat/t2-cache-schema-import` @ `a1c9ae0` after the R7 rework. Evidence: independent
jest 1225 / 0, lint 0 errors, build green, migration 017 script 42 PASS; artifacts
`docs/review/t2-p2/01..03-*`, `repro-language*.txt`, `03-reviewer-migration-output.txt`. The re-review
artifacts are committed on the forward branch `feat/t2-cache-hit-dedupe` @ `b2f45e9` (docs only), not on
the P2 branch — accepted, since `release/t2` is cut from P4's head which contains them. P2 head stays
`a1c9ae0`. Lead's independent run in a throwaway worktree at `a1c9ae0`: 84 suites / 1225 passed /
0 failed, lint 0 / 1168, `tsc --noEmit` clean. P3 in progress on top.

## 20. P3 handed to review (2026-10-17 15:51Z)

Builder: rag-widget `feat/t2-cache-hit-dedupe` @ `667f075` on P2 `a1c9ae0` (unpushed). jest 1291 / 0,
lint 0 / 1168, build ok; `claim()` exercised against a real `postgres:15`. Five new env vars, all
defaulted (for the `release/t2` checklist). Handoff note `docs/review/t2-p3/00-builder-handoff.md`.
P4 queues on this head.

## 21. Ruling R8 — P3 review blockers (2026-10-17, intake-lead)

Reviewer reproduced two money bugs at `667f075`; both MUST-FIX on `feat/t2-cache-hit-dedupe`:

1. **Cache-import retries.** In cache mode `importTranscriptForVideo` must propagate a memory-import
   failure to the BullMQ job instead of failing + refunding the video on the first attempt. The
   `cache-import` job gets bounded attempts (3, exponential backoff, env-overridable) and the terminal
   fail + refund (`onVideoTerminal(video, 'failed')`) happens only when the final attempt fails. The
   Pub/Sub path keeps today's behaviour. A video is never refunded twice.
2. **Creator failure is an atomic transition.** `markFailed` is
   `UPDATE transcript_cache SET status='failed', … WHERE id=$1 AND status='processing' RETURNING id`; waiters
   are failed and refunded only when that returns a row. If the row completed concurrently, the creator's
   failure is logged and the waiters are left to the completion fan-out. The same conditional form
   applies to the completion side (`WHERE status='processing'`), so the two cannot both win.

P4 (already started on `667f075`) merges the rework forward.

### 21a. P3 rework back with review (15:58Z)

`feat/t2-cache-hit-dedupe` @ `1522511`: cache imports retry before refunding; failed and completed
transitions on the cache row are conditional; jest 1299 / 0, lint 0 / 1168; reviewer fixtures 2/2. New
defaulted env: `CACHE_IMPORT_ATTEMPTS`, `CACHE_IMPORT_BACKOFF_MS` (seven P3 env vars in total, all
defaulted). Merged forward into P4.

## 22. P3 closed (2026-10-17 15:59Z)

Reviewer cleared `feat/t2-cache-hit-dedupe` @ `1522511` after the R8 rework: original repros 2/2 pass,
independent 1299 / 0, lint 0 / 1168, build green, retry/refund integration verified both directions.
Re-review artifacts committed on the forward branch `feat/t2-transcript-endpoint-citations` @ `95fa8a6`
(docs only, as with P2). P3 head stays `1522511`. Lead's independent run in a throwaway worktree:
1299 passed / 0 failed, lint 0 / 1168, `tsc --noEmit` clean. P4 in progress on top.

## 23. P4 handed to review (2026-10-17 16:06Z)

Builder: rag-widget `feat/t2-transcript-endpoint-citations` @ `49e5167` on P3 `1522511` (+ docs `95fa8a6`),
unpushed. jest 1338 / 0, lint 0 / 1168, build ok; `openapi/` untouched (lead mirrors §14.7 + §14.8).
Handoff note `docs/review/t2-p4/00-builder-handoff.md`. Last T2 phase.

## 24. P4 closed; T2 code complete (2026-10-17 16:08Z)

Reviewer cleared `feat/t2-transcript-endpoint-citations` @ `49e5167` (no blocking findings; independent
1338 / 0, lint 0 / 1168, build green; R6 parallel/deadline/LRU bounds verified with the reviewer's own
test). Final head **`e85073b`** = `49e5167` + the three review artifacts (docs only, verified by the lead).
Lead's independent run in a throwaway worktree at `e85073b`: 1338 passed / 0 failed, lint 0 / 1168,
`tsc --noEmit` clean; the branch fast-forwards from `main` `0863726` (8 commits: P2 `37a222a`, `a1c9ae0`,
P3 `b2f45e9`, `667f075`, `1522511`, P4 `95fa8a6`, `49e5167`, `e85073b`), so `release/t2` is simply a branch at
`e85073b`. OpenAPI mirrored from the P4 code by the lead (commit `cf4223a` on `docs/t2-in-progress`): new
path `/videos/{youtubeId}/transcript`, `Transcript` + `TranscriptSegment` schemas, citation `source_id` and
`locator` descriptions, `VideoSource.transcript_source`/`language`, `QueryResponse.citations` description,
Collections tag. §14.7 item 4 (quote/job line `transcript_source`) was not implemented in code and is not
mirrored. Parses; 15 paths, 41 schemas, no dangling refs.

## 25. `release/t2` cut; T2 awaiting deploy (2026-10-17 16:10Z)

Builder created rag-widget `release/t2` at `e85073b` (fast-forward from `main`, 8 commits, no merge
commit), checked out, clean, unpushed. Builder's run on it: 93 suites passed / 1 skipped, 1338 tests /
13 skipped, exit 0; lint 0 / 1168; build exit 0 (3 webpack warnings, pre-existing). Matches the lead's
independent result at the same sha. Checklists: `T2_P1_DEPLOY_CHECKLIST.md` (transcriptor, first) then
`T2_DEPLOY_CHECKLIST.md` (rag-widget, blocked on the bucket IAM fix). Rig idle.

## 26. T2 deployed by intake-lead on the owner's instruction (2026-10-17, in progress)

- **Bucket IAM:** `allUsers` `objectAdmin` removed from `rag-widget-transcription-outputs` (0 public
  bindings after). Note: the worker's real output bucket is `rag-widget-prod-transcriptions`
  (ConfigMap `TRANSCRIPTION_OUTPUT_BUCKET`), not the bucket F11 named; the cache default
  `rag-widget-transcription-outputs` is a separate, now-private bucket and works (project-level SA roles).
- **P1 transcriptor:** deployed 16:49Z from `4342ebf` (Python 3.10.12, google-cloud-pubsub 2.43.0),
  old pod force-deleted (last time). Redeployed 17:28Z from `221a2c0` (live rework 1: fetch only the
  picked caption track) — the old pod drained on its own in <10 s.
  Live: (1) captions path **never succeeded**: every caption fetch through the Webshare pool got
  HTTP 429 on the subtitle endpoint or the bot check on all 10 proxy attempts (full budget confirmed
  at `221a2c0`); the same fetch from a residential IP succeeds. Falls back to Whisper correctly every
  time. **Ops finding, escalated: captions-first needs a residential proxy plan.** (2) Whisper fallback
  pass ×3. (3) whisper tier: see §26 T2 check 4. (4) duration cap: not reachable via `/v1` (quote rejects
  `too_long` first); dashboard path not run. (5) SIGTERM drain **pass**: 14-min job in flight, rollout
  restart, old pod finished the job (completed 17:19:34Z) and exited at 17:19:35Z, new pod never saw the
  video, one debit, no refund. (6) proxy/cookies on caption path: yes (same opts). (7) `/metrics` on
  9090: connection refused — no metrics server in the worker; throttle is log-only.
  Live rework 2 (`b050815`, in review): age-gated/private/removed videos were NACKed and redelivered
  forever (a T1-era message looped; no double refund). Redeploy pending.
- **release/t2 api-service:** deployed 17:27Z from `e85073b`; migration 017 applied by the init
  container; sweep and cache-import worker started; health 200. Rollback tag `api-service:pre-t2`.
  Live so far: (1) fresh ingest writes the cache **pass** (row `standard/en`, `source=whisper`,
  `track_language=en`, canonical object present, video stamped). (2) cross-tenant cache hit **pass**:
  second key, same video, `completed` in 4 s, zero worker messages, `ingest` −317 charged. Defect:
  cache-hit video not stamped with `transcript_source`/`language` (rework 3 queued). (5) transcript
  endpoint **pass**: json + text, Cache-Control private, other tenant's collection → 404, pre-017 video
  → 404 "predates the transcript cache". (6) citations **empty on both collections**: verified from
  inside the pod that chat-copilot persists the assistant message with `citations: []` and
  `tokenUsage: {responseCompletion}` only, so rag-widget's reader is correct and the gap is in
  chat-copilot (out of T2 scope) — escalated, not a P4 rework. `input_tokens: 0` has the same cause.

### 26 (cont.) T2 deploy completed (2026-10-17 17:50Z)

- Worker redeployed 17:37Z from **`8b13298`** (live rework 2: permanent yt-dlp failures ack). Old pod
  drained in <10 s. Age-gated `Tq92D6wQ1mg`: "Non-retryable failure, acknowledging"; 0 NACKs since.
- api-service redeployed 17:46Z from **`2496ba8`** (live rework 3: cache-hit stamp). `release/t2` =
  `2496ba8` (builder fast-forwarded; unpushed). Rollback tag `api-service:pre-t2` still on the node.
- Remaining T2 checks: (3) in-flight dedupe **pass** — two keys, same new video within seconds: one
  `processing/download`, the other `pending/waiting_cache` on the same row; fan-out "released 1/1
  waiting video(s)"; both completed, both charged −317. (4) whisper after standard **pass per the R5
  refinement**: the `standard` row had `source=whisper`, so the whisper request was a cache hit charged
  at the whisper price (−792 tokens = $0.25); a captions-sourced standard row could not be produced on
  this proxy pool, so the "fresh whisper after captions" branch is untested live. (7) failure refunds
  with cache **pass**: job `failed`, −633/+633, cache row `failed` with the yt-dlp error, no waiter.
  (8) sweep: started, logs only on work; not exercised. (9) usage **pass** (8 jobs, 22 min, $2.35,
  credited $0.20, tokens 7126 reconcile). (9b) Redis-down fallback: **not run**. (10) existing surface
  **pass** (channels list 2 `kind=channel`, 404/401 paths). (11) logs: no stack traces; the known
  one-time Redis lazy-connect warning; one `403 PUT /api/videos/{id}/select` from the owner's open
  dashboard reacting to a WebSocket transcript-import broadcast for the *test user's* video — the
  broadcast reached a client of another user (pre-existing; owner to decide if the broadcast should be
  user-scoped). Stamp fix verified on a post-fix cache hit (`completed whisper en`).
- Spend: test user 42e73aa9 13332 → 6206 tokens; owner user 88707cd5 2750 → 2116 trial (two −317).
  Test keys `t2-live`, `t2-live-b` deactivated; plaintexts deleted.

**Open after T2 (owner):** residential proxy plan (captions-first cannot succeed through the current
pool); chat-copilot persists empty `citations` (no `/v1` citations until fixed there); `transcript_cache`
backfill for pre-017 videos; Replicate balance alert; whether transcript-import broadcasts should be
user-scoped. Branches to merge and push (human): rag-widget `release/t2` @ `2496ba8` → `main`;
transcriptor `feat/t2-captions-worker` @ `8b13298` → `main`.
