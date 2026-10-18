# Hotfix: captions fail-fast (youtube-video-transcriptor)

Planned by plan-planner 2026-10-17 for intake-lead; owner-approved scope exception (confirmed in chat
2026-10-17 21:40Z). One phase, one branch, usual review flow. Packet `qitem-20261017221730-bad19803544c2576`.

## Baseline (verified 2026-10-17 22:2xZ)

| Item | Value |
|---|---|
| Repo | `/Users/rgann/source/llmexpert-platform/youtube-video-transcriptor` |
| `main` | `8b13298` = `origin/main` = `feat/t2-captions-worker` (the deployed captions code **is** on main; the packet's "main does not contain it" note is stale, the lead's correction stands) |
| Tests | `python3 -m pytest -q` → **98 passed** (venv `.venv`), 0 failed |
| Branch | `fix/captions-fail-fast` off `main` @ `8b13298` — the normal rule, no exception needed |

## Evidence (lead, live, pod `youtube-video-transcriptor-559b9f967-xwfgk`)

0 caption successes, 7 Whisper fallbacks, 30× HTTP 429 on the subtitle endpoint, 134 bot checks over
9 videos. Each caption attempt spends the shared `YTDLP_BOT_CHECK_ATTEMPTS` budget (10, `ytdlp_opts.py:62`)
walking the 10-proxy pool before Whisper even starts: ~3 min and ~20 extra YouTube requests per video,
and it exhausts the same pool the audio download needs. Audio download works.

## Code anchors (read at `8b13298`)

- `captions.py:224 fetch_captions(url, lang, *, work_dir, info=None)`: two calls into
  `extract_with_bot_check_retry` — the probe at `:241` (only when `info is None`) and the subtitle
  download at `:249`. Any exception → `None` (`:276`), which is the Whisper fallback.
- `ytdlp_opts.py:49 extract_with_bot_check_retry(ydl_opts, url, proxied, download=True)`:
  `attempts = YTDLP_BOT_CHECK_ATTEMPTS (10) if proxied else 1` at `:62`. Used by the audio download
  (unchanged), the processor's metadata probe (unchanged, see note), and captions.
- `cloud-vm-processor.py:1354-1404`: `if quality == 'standard' and info:` → `fetch_captions(...)`;
  success → captions completion (`transcript_source="captions"`); `None` → "No captions, falling back
  to Whisper"; `elif quality == 'standard':` (probe failed) → straight to Whisper.
- Env docs: `CLAUDE.md:218-228` "Optional (with defaults)" block; contract text at `:230-240`.
- k8s: no transcriptor env for these knobs exists in `rag-widget/kubernetes/base/youtube-video-transcriptor.yml`
  or the k3s overlay; **defaults must give the new behaviour, so no overlay change** (packet
  requirement, honoured).

## Plan (what ships on `fix/captions-fail-fast`)

1. **`CAPTIONS_ATTEMPTS`** (env, default `1`, parsed `int`, floor 1): `extract_with_bot_check_retry`
   gains an optional keyword `attempts: int | None = None`; when given it replaces the env budget
   (still 1 when not proxied). `fetch_captions` passes `attempts=captions_attempts()` on **both** calls
   (`:241` and `:249`). The audio download call site and the processor's metadata probe do not pass it
   and keep `YTDLP_BOT_CHECK_ATTEMPTS`. A 429/403/bot-check on the captions path therefore makes one
   attempt and falls through (`None` → Whisper), as the packet asks.
2. **`CAPTIONS_ENABLED`** (env, default `true`; `false|0|no|off` case-insensitive → disabled): in the
   processor, `if quality == 'standard' and info and captions_enabled():` → captions path; when disabled
   log once per message `"Captions disabled (CAPTIONS_ENABLED=false); using Whisper"` and continue to
   the download path, `transcript_source="whisper"` as today. `whisper` quality unchanged. The probe
   still runs (it serves the duration cap).
3. Both helpers (`captions_attempts()`, `captions_enabled()`) live in `captions.py` and read the env at
   call time (tests use `monkeypatch.setenv`).
4. **Docs:** add the two variables to the `CLAUDE.md` "Optional (with defaults)" block with one-line
   comments, and a sentence in the contract paragraph: "`standard` tries captions once
   (`CAPTIONS_ATTEMPTS`) and can be switched off (`CAPTIONS_ENABLED=false`)". No README/DEPLOYMENT change
   needed (they do not list env vars). No overlay change.
5. **Tests** (`tests/`, offline, existing fixtures):
   - `test_ytdlp_opts.py`: `extract_with_bot_check_retry(..., attempts=1)` on a proxied failure raises
     after exactly one attempt (fake `YoutubeDL` that fails with a 429 message; count calls); without
     the keyword the env budget still applies (regression: 3 with `YTDLP_BOT_CHECK_ATTEMPTS=3`).
   - `test_captions.py`: `captions_attempts()` default 1, env `3` → 3, env `0`/garbage → 1;
     `captions_enabled()` table (`true`/absent → True; `false`,`0`,`no`,`off`,`FALSE` → False);
     `fetch_captions` passes `attempts=1` to both extraction calls (monkeypatch the extractor, assert
     the kwarg on the probe call when `info=None` and on the download call).
   - `test_processor.py`: with `CAPTIONS_ENABLED=false` and `quality: standard`, `fetch_captions` is
     never called, the download path runs, completion has `transcript_source="whisper"`, and the
     disabled log line appears once; with it unset the existing `test_standard_with_captions_skips_download`
     still passes; `whisper` quality unaffected.
6. Not touched (packet hard stops): proxy pool logic, `proxy_for_attempt`, the audio download's retry
   budget, the metadata probe's budget, chat-copilot, rag-widget.

## Done criteria

pytest green (≥ 98 + the new tests, 0 failures); `python3 -m py_compile cloud-vm-processor.py captions.py ytdlp_opts.py` clean;
`Dockerfile.optimized` COPY list unchanged (no new module); committed on `fix/captions-fail-fast`;
review artifacts under `docs/review/hotfix-captions-failfast/`; handoff states what was not verified
(no live YouTube call; the ~30 s captions-then-Whisper timing is the lead's live check).

## Finding for the lead (not in this packet)

The processor's **metadata probe** (`extract_info(download=False)` before the captions branch) also
runs through `extract_with_bot_check_retry` with the 10-attempt pool walk and is on the path for both
qualities. If the live check still shows minutes at "download 0%" after this fix, that probe is the
next budget to bound (a separate, equally small change). Also, as the packet's side note says: while
captions never succeed through this pool, every `standard` sale costs Whisper; the plan's status table
should say so until a residential proxy lands.

## Result: deployed by intake-lead on the owner's instruction (2026-10-18 15:38Z)

Owner said "deploy the hotfix" (chat, 2026-10-18). Deployed `fix/captions-fail-fast` @ `79143f9`
(code `fade929`): `docker build --platform linux/amd64 -f Dockerfile.optimized`, pushed with
`k3s-push-image.sh`, rollout complete, pod `youtube-video-transcriptor-bcbfc4646-89lkb`. Rollback image
kept on the node: `llmexpert.local/youtube-video-transcriptor:pre-hotfix-captions`. No overlay change
(defaults: `CAPTIONS_ATTEMPTS=1`, `CAPTIONS_ENABLED` unset = on); new code confirmed present in the pod.

Live check (keyed `/v1/transcribe`, quality `standard`, video `jNQXAC9IVRw`, 19 s, not in `transcript_cache`;
job `4f808f67`, collection `b9d2edf4`, test key `hotfix-live` seeded then deactivated, plaintext deleted):

| event | time (UTC) |
|---|---|
| job accepted (202) | 15:40:05 |
| caption fetch starts | 15:40:12 |
| one `HTTP Error 429` on the subtitle endpoint, "falling back to Whisper" | 15:40:18 |
| audio download done, chunk uploaded | 15:40:28 |
| Whisper (fast) done, 4 segments | 15:40:31 |
| job `completed` 1/1, `credited_usd` 0.00 | 15:40:46 |

Captions-to-Whisper hand-off: 6 s and one subtitle request (pre-fix evidence above: ~3 min and ~20 requests
per video). 0 bot checks, 0 tracebacks in the pod log. Captions still never succeed through the Webshare
pool (ops item; residential proxy plan), so every `standard` sale still costs Whisper. The metadata probe
(the "finding for the lead" above) took ~6 s here (15:40:06 to 15:40:12), so it is not the next budget to
bound on this evidence.

Not verified: the `CAPTIONS_ENABLED=false` switch live (unit-tested only); behaviour when the pool returns
a bot check rather than a 429 (none occurred in this run).

Branch not merged or pushed (hard stop); awaiting the owner's "push" with the T3 branches.
