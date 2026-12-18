# OBSERVABILITY — a person hears within 8 h of any paid-path failure

Owner (Slack 2026-12-17 21:56Z): "do we need to consider adding logging to be able to see these errors, like these should not be failing
silently right? which also means paid transcription for outside users has been failing silently."

Two silent failures this quarter: every YouTube download failed from some time after 2026-10-23 until TRANSCRIPTOR_YTDLP (the worker
logged errors and published `failed` events, api-service failed the sources and refunded, nobody was told); and the retention sweep
logged an error every hour for weeks (RETENTION_FIX), noticed only because the usage watch counts api-service error lines.

## §1 Plan (planner, 2026-12-17, read-only; anchors at rag-widget `origin/main` c40655d, worker f1f775e, platform `main`)

### 1.1 What exists, and where the failures already are

- **The 8 h usage watch** (`scripts/ops/usage-check.sh`, 78 lines; `docs/ops/USAGE_WATCH.md`): a read-only script run by the lead's
  parked row at about 01Z, 09Z and 17Z. It reads the gateway, api-service and ingress logs with `kubectl logs --since`, one read-only
  `psql` over production, prints a markdown block, and exits 2 with a `FLAGS:` line when a threshold trips; the lead posts one Slack
  line per flag, or a daily digest at 17Z. **It never reads the transcriptor pod, `videos`, `ingest_jobs`, `uploads` or
  `content_sources`.** It is the delivery path this packet builds on: the wake, the read access and the Slack line already work.
- **A failed transcription is already recorded, with its cause.** The worker publishes `status=failed` with `error` (the last yt-dlp
  `ERROR:` line, `cloud-vm-processor.py:181, 967`); api-service's `videoProcStatusSubscriber` stores it in `videos.processing_error`
  with `processing_status='failed'` and `processing_last_updated` (`videoProcStatusSubscriber.ts:39, 113`), logs it at **info**
  level ("Received status update for video ...", line 44), and `ingestJobService.onVideoTerminal` recounts the job (`videos_failed`,
  `status` `partial`/`failed`, `error`) and refunds (`ingest_jobs` columns, `init.sql:1177-1200`). Uploads and widget content have the
  same shape (`uploads.processing_error`, `content_sources.processing_status`). **So the cause is in the database today; nothing reads
  it.** The only log line is info-level and unstructured, which is why "api-service error lines" stayed at zero while 32 videos failed.
- **The transcriptor pod logs** `%(asctime)s - %(name)s - ERROR - %(message)s` (`cloud-vm-processor.py:46`), including the yt-dlp
  stderr ("Error downloading video: ...", line 223). Readable with the same `kubectl logs deploy/youtube-video-transcriptor --since`.
- **x402 payments** are already counted by status in the watch (`x402_payments`); a settled payment whose job then failed is a
  `settled → credited` row (the money stays as credit), which the watch does not single out.
- **No monitoring stack exists** on the node (the only "prometheus" in the manifests is APISIX's metrics endpoint). `staleVideoSweep`
  fails a `processing` video after 180 min, so a stuck worker shows up as failures within three hours.
- **No `DELETE` on `/v1`** (`v1Routes.ts` has GET and POST only): a keyed canary that transcribes daily leaves a collection or a video
  behind each day under that account with no scripted cleanup. The x402 retention sweep deletes **payer** collections unused for 30
  days (`x402RetentionSweep.ts`), the one scripted cleanup that exists. `users.user_kind` is `person | x402_payer` by CHECK
  (`init.sql:1309`), so a "canary" kind would be a migration.
- The pilot's CC BY fixture `f_uwKZIAeM0` is 139 s, so it bills 3 minutes: $0.03 at the standard rate, captions path.

### 1.2 Rulings

- **R1 The watch reads outcomes from the database, per window** (`usage-check.sh`, one more `psql` block, read-only, same `${H}`):
  `videos` by `processing_status` where `processing_last_updated` is in the window, `failed` grouped by `left(processing_error, 90)`
  (top 5 with counts); `ingest_jobs` by `status` created or updated in the window with `sum(videos_failed)`; `uploads` and
  `content_sources` failed in the window with their top causes; `processing` rows older than 4 h (should be none, given the 180 min
  sweep). One output line: `- Transcription: jobs <status=count …> | videos completed N, failed M | top causes … | uploads/content failed K | stuck P`.
- **R2 The watch reads the transcriptor pod:** `k logs deploy/youtube-video-transcriptor --since` → count of ` - ERROR - ` lines and
  the top 3 messages with video ids and URLs normalised out (`sed` on `[A-Za-z0-9_-]{11}` and `https?://\S+`), plus named phrases
  counted separately because they have known meanings: "The page needs to be reloaded" and "Requested format is not available"
  (yt-dlp challenge, TRANSCRIPTOR_YTDLP), "Sign in to confirm" (bot check, proxy), "HTTP Error 429" (YouTube rate). Output line:
  `- Transcriptor: E error lines | <phrase=count …> | top: …`.
- **R3 Flags** (exit 2, one Slack line each, in the existing format):
  | flag | rule | why this threshold |
  |---|---|---|
  | `transcription failed: M in Hh (top cause …)` | any failed video, upload or content item in the window | a paid failure is refunded, so each one is a customer who paid and got nothing; zero tolerance, the line carries the cause |
  | `transcription failing: M of T` | failed ≥ 50 % of terminal outcomes with T ≥ 2 | separates a systemic break from one bad URL; with the first flag present it adds the ratio |
  | `transcriptor errors: E (phrase …)` | any ` - ERROR - ` line in the window | the worker logs at ERROR only on a failed step; noise is cut by the phrase list, not by a count |
  | `stuck processing: P` | any `processing` video or upload older than 4 h | the stale sweep should have failed it; its presence means the sweep or the subscriber is down |
  | `canary failed at <stage>` | R4's run did not complete | the paid path is broken even when no customer tried it |
  No flag for zero activity: an empty window is reported in the line, not flagged (the canary covers "nothing tried").
- **R4 A canary at every 8 h wake, through the x402 path, $0.03 a run.** `scripts/ops/canary-transcribe.sh`: runs
  `X402_BUYER_KEY=$(cat ~/llmx-pilot/.x402-canary-key) npx ts-node scripts/x402/buyer.ts --url https://www.youtube.com/watch?v=f_uwKZIAeM0
  --poll --max-usd 0.05` from the rag-widget checkout, with a 12-minute ceiling, and maps the outcome to a stage: `402` (price
  discovery failed), `payment` (verify/settle refused or 502), `job` (202 but the job ended `failed`/`partial`), `timeout`, `ok` with
  the elapsed time and `transcript_source`. The watch calls it and flags on anything but `ok`.
  - **Why x402 and not the owner's key:** it is the exact path the owner named as failing silently (gateway x402 route, facilitator
    verify and settle, worker, captions, token read), and the collection it creates is a payer collection the retention sweep deletes
    after 30 days, so nothing accumulates and no delete route is needed. A keyed canary would test less and leave one collection a day
    under the owner's account with no scripted cleanup (`/v1` has no DELETE).
  - **Cost:** $0.03 USDC a run, three runs a day: about $0.09 a day, $33 a year, plus nothing on gas (the facilitator settles). This is
    real money, so it is **owner decision D1**: approve a standing canary budget of $0.10 a day. Until approved, the canary is off and
    R1-R3 still catch any customer failure within 8 h.
  - **The wallet:** a dedicated canary wallet, funded by the owner with about $10 of USDC on Base a quarter, its private key in
    `~/llmx-pilot/.x402-canary-key` on the lead's machine only (never in the repo, a packet or a log: the buyer script already
    redacts it and prints the collection token once). The watch reports the wallet's remaining balance when `buyer.ts` prints it and
    flags `canary wallet low` under $1.
  - **Fallback if D1 is declined:** the keyed variant, `POST /v1/transcribe` with the owner's key once a day at 17Z, collection named
    `canary-<date>`, and a lead task to delete the week's canary collections in the dashboard every Monday; 24 h latency, not 8 h.
- **R4a (2026-12-17 22:09Z, owner's D1):** approved, **daily**, not three a day. The canary runs once at the ~17Z digest wake,
  through the x402 path as R4 says (≈ $0.03 a day, ≈ $11 a year); the 01Z and 09Z ticks print the last result and its age instead of
  running it, so a failure is still named at every tick. The "8 h" promise for the canary becomes 24 h; customer failures keep the 8 h
  window through R1-R3. The flag and the wallet-low rule are unchanged. B3 builds this form.
- **R5 One structured warn line in api-service** (rag-widget, small, optional but recommended): in `videoProcStatusSubscriber`, when a
  video goes `failed`, `logger.warn('video_failed', { event: 'video_failed', videoId, jobId?, youtubeId, error })`, the same shape as
  the existing `refund_unattributed` event (`videoProcStatusSubscriber.ts:132`), with a test. The same for uploads and content.
  Reason: R1 already gives the cause from the database, so this is not needed for the 8 h promise; it is for the moment of debugging,
  when `kubectl logs | grep video_failed` is the first thing anyone runs, and so the watch's "api-service error lines" counter, which is
  what caught the retention bug, also sees transcription (count warn lines with `event=` in it). The yt-dlp message is the `error`
  field as the worker summarised it.
- **R6 No alerting stack, stated.** Prometheus, Alertmanager and exporters on the single node would add memory the node does not
  have to spare, a second configuration surface, and a notification channel to maintain, for one reader who already gets a Slack line
  from a watch that has the read access and the cadence. The gap was not the lack of a stack; it was that the watch read logs and not
  outcomes. Revisit when there is a second node or a second on-call person.
- **R7 What the owner sees.** Unchanged channel and cadence: in the 8 h update, one line per flag, e.g.
  `FLAG transcription failed: 32 in 8h (top cause: yt-dlp "The page needs to be reloaded" ×32); canary failed at job`. In the 17Z daily
  digest, one line always: `Transcription: N completed / M failed in 24h; canary ok 3/3 (last 4m12s, captions)`.
- **R8 Done when** a deliberate failure is seen end to end once: the lead points the canary at a private or removed video for one run
  (owner's word, $0.00 since the 402 comes before payment for an unresolvable URL, else $0.03), the next wake prints the flag line, and
  the owner receives it in Slack within the window; then the canary goes back to the fixture.

### 1.3 Builder packets (after the transcriptor deploy and RETENTION R2)
- **B1 (platform repo, the lead's script; builder edits with the lead's OK):** `scripts/ops/usage-check.sh` (R1, R2, R3),
  `scripts/ops/canary-transcribe.sh` (R4), `docs/ops/USAGE_WATCH.md` ("How it runs" gains the three lines and the canary, with D1's
  state). Bar: `bash -n`, `shellcheck` if present, a dry run against the cluster by the lead (read-only plus one canary on the owner's
  word), the block pasted into USAGE_WATCH.md.
- **B2 (rag-widget, optional, R5):** `src/services/processing/videoProcStatusSubscriber.ts` and its tests; the usual bar.

### 1.4 Owner decision
- **D1** Standing canary budget: $0.10 a day of USDC on Base from a dedicated canary wallet (about $33 a year), or decline and take the
  keyed daily fallback with weekly manual cleanup.

### 1.5 Not verified here
- The exact `psql` column names at run time against production (the watch's existing block is the model; the builder's dry run proves it).
- That `buyer.ts` exits non-zero on a failed job under `--poll` (the builder reads the script; if not, the canary parses its last line).
- The node's free memory (R6's claim rests on the nine Deployments already there, LEARN-04).

## §2 Lead record

- **B1 shipped** on platform `main` at `70e66a8` (builder `a17846f` + rework `9ab7286`, reviewer clear; the lead's live 24 h read-only run is in `docs/ops/USAGE_WATCH.md`). Known limit seen on the first run: the transcriptor log window restarts with the pod, so a deploy hides the previous pod's errors; the DB outcome read does not have that gap.
- **D1 answered (owner, Slack 2026-12-17 22:08Z): "lets reduce the frequency, do it daily."** Canary approved on the x402 path at one run a day, not three: about $0.03 a day, about $11 a year, same dedicated wallet (owner funds about $5 of USDC on Base a quarter; key only in `~/llmx-pilot/.x402-canary-key`). R4's cadence is amended to the daily wake (the ~17Z tick, the one that carries the digest); the other two ticks report "canary: last run <time> <outcome>" instead of running it. B3 is unblocked on this note.

- **B2 shipped (code):** rag-widget `feat/video-failed-log` @ `1ea33ab`, reviewed clear 23:50Z; `logFailure()` writes one `logger.warn(event, {...})` line per final failure (`video_failed`, `upload_failed`, `content_failed`). R5 watch integration (lead): `usage-check.sh` now counts those events in the api-service log and flags any (platform main). Deploy with TRANSCRIPTOR_MEMORY R3a on the owner's word.
- **B2 deployed (owner's "deploy both" 23:55Z):** rag-widget `origin/main` = `1ea33ab`; api-service built from `git archive 1ea33ab`, pushed, pod `64c6bf68b4-ksggw` Running 00:08Z, `/v1/usage` and the public meta answer 200, no error lines in the first minutes; rollback tag `pre-video-failed-log`. The watch counts and flags `video_failed|upload_failed|content_failed` (platform `cae10b4`). Docker cleanup after both deploys: images removed, builder/image/volume prune, 0 MB reclaimed by df (3 GB free; the flake loop's jest cache is growing on the same disk).
