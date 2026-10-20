# Issue #18 — cap the downloaded audio bitrate (youtube-video-transcriptor only)

Packet lead → planner, 2026-10-19 23:00Z. GitHub randallgann/llmexpert-platform#18. Repo: youtube-video-transcriptor `main` @ `adb09d4`.
Scope: **`ytdlp_opts.py` and its tests only.** Not the proxy chain, not captions, not the processor loop (#17 is separate). Hard stops per
CLAUDE.local.md; pytest is a heavy verify (ask the lead for the slot; the scratch venv recipe is in ISSUE_3 §5).

## 0. Intent (lead)
Owner wants the queued 308 videos (4,178 min) to pull ≤ 5 GB through the per-GB proxy; today's `bestaudio/best` + 192 kbps
re-encode is ~1.4 MB/min (~5.7 GB). Done when: the yt-dlp format string prefers a stream at or under an env-set bitrate cap
(`YTDLP_MAX_ABR`, default 64 kbps) with sane fallbacks, the re-encode quality follows the cap, a unit test pins the options for cap
set/unset, and the existing 174 tests stay green. Urgent and small: one phase, one commit. Deploy by the lead on the owner's word
(transcriptor image + worker restart).

## 1. Baseline (planner, 2026-10-19 23:25Z)

transcriptor `main` @ adb09d4 = `origin/main` (verified after fetch; the shared checkout sits on `feat/issue3-proxy-chain` at the same
commit). Recorded bar at adb09d4 (ISSUE_3 §5/§6): pytest 174 passed / 0 failed / 0 skipped, `py_compile` clean; no linter. Reused;
no run from the planner's seat (host rule). Bar: 174 + the new tests passed, 0 failed.

## 2. Investigation (planner, read-only, 10 minutes)

- **Live path confirmed.** The per-video download subprocess `yt-dlp-aduio-processor-v1.py:3,16` imports and calls
  `build_ydl_opts(download_path, audio=True)` from `ytdlp_opts.py`; `Dockerfile.optimized:28-29` copies both. So the one file in scope
  is the one the workers run. `utils/yt-audio-processor.py` has its own `bestaudio/best` but nothing imports or copies it (dead
  utility, untouched). `cloud-vm-processor.py` only uses `build_probe_opts`, which strips `format`/`postprocessors` (`ytdlp_opts.py:300-303`),
  so the probe is unaffected.
- **The options today** (`ytdlp_opts.py:243-248`): `format = 'bestaudio/best'`, postprocessor `FFmpegExtractAudio`, `mp3`,
  `preferredquality '192'`. The proxy bytes are the *download*; the mp3 re-encode happens after, so only the format string lowers
  the per-GB bill. The re-encode quality follows the cap anyway (packet), which shrinks the GCS/Replicate upload too; Whisper
  resamples to 16 kHz mono, so 64 kbps mp3 loses nothing it uses.
- **Test** `tests/test_ytdlp_opts.py:12,22` pins the two literals in an expected dict; it changes with the default.
- **Budget check.** YouTube audio-only streams at or under 64 kbps (itag 139 m4a ~48 kbps, 249 opus ~50 kbps) run 0.36–0.48 MB/min;
  4,178 min ≈ 1.5–2.0 GB through the proxy, under the owner's 5 GB. Today's `bestaudio` is usually itag 251 (~160 kbps, ~1.2 MB/min)
  or 140 (128 kbps), the ~5.7 GB the owner computed.

## 3. Decisions (planner; no ruling needed, urgent)

- **D1 env:** `YTDLP_MAX_ABR`, integer kbps. Unset/empty → **64**. `0` → no cap (today's exact options, the opt-out). Non-integer or
  negative → 64 with one `logger.warning` naming the bad value (a worker must not crash on a typo; no secret in that value).
- **D2 format string** with cap N: `bestaudio[abr<=N]/worstaudio/bestaudio/best`. Read left to right: the best audio-only stream at
  or under the cap; if none is under the cap, the smallest audio-only stream (still the cheapest bytes); then any audio-only; then
  muxed, as today. Strict `[abr<=N]` (not `<=?`) so a stream with unknown bitrate cannot slip in as "under the cap"; it is still
  reachable via the later alternatives. Uncapped (`0`): `bestaudio/best` unchanged.
- **D3 re-encode:** `preferredquality = str(N)` (yt-dlp reads values above 10 as kbps), `'192'` when uncapped. Codec stays mp3.
- **D4:** no manifest change in this packet: the default lives in code, so the deploy needs no new env; the lead may add
  `YTDLP_MAX_ABR` to the transcriptor Deployment later for visibility (rag-widget `kubernetes/`, a separate packet).

## 4. Phase P1 (single phase, one commit) — builder

Branch `feat/issue18-audio-bitrate` off `origin/main` adb09d4. Files: `ytdlp_opts.py`, `tests/test_ytdlp_opts.py`. Nothing else
(not `proxy_chain.py`, `captions.py`, the processor loop, the Dockerfile).

1. `ytdlp_opts.py`: a small helper `max_abr_kbps()` implementing D1 (reads `os.environ` at call time, like the other env reads in the
   file, so tests can `monkeypatch`); in `build_ydl_opts(..., audio=True)` build `format` per D2 and `preferredquality` per D3 from it.
   Keep every other key byte-identical. Log one `logger.info` with the effective cap when audio=True (the value only).
2. `tests/test_ytdlp_opts.py`: update the expected dict (`:12`, `:22`) to the default-cap values (`bestaudio[abr<=64]/worstaudio/bestaudio/best`,
   `'64'`), with the fixtures deleting `YTDLP_MAX_ABR` so the default is what is pinned. New tests, each on `build_ydl_opts(audio=True)`:
   unset → the default string and `'64'`; `YTDLP_MAX_ABR=96` → `[abr<=96]` and `'96'`; `YTDLP_MAX_ABR=0` → `bestaudio/best` and `'192'`;
   `YTDLP_MAX_ABR=abc` → the default plus a warning (caplog); `audio=False` and `build_probe_opts` carry no `format`/`postprocessors`
   (the existing assertions at `:78`, `:114` keep passing).
3. **Verify (one slot, ask the lead first):** `.venv/bin/python -m py_compile ytdlp_opts.py` and `.venv/bin/python -m pytest -q`
   (scratch-venv recipe in ISSUE_3 §5 if the repo venv lacks yt-dlp). Bar: §1.
4. **Handoff note:** head, pytest count, the exact default format string shipped, anything contradicting this plan.

Deploy (lead, owner's word): transcriptor image from the head + worker restart; no manifest change (D4). Live check: the next
completed video's worker log shows the chosen format (yt-dlp prints `[info] <id>: Downloading 1 format(s): <itag>`; expect 139 or
249, not 251/140) and the download size per minute ≤ ~0.5 MB/min; the mp3 reaches Replicate and the transcript completes.

## 5. Not verified by the planner
- Nothing run; numbers are the recorded ones at adb09d4.
- `abr` is populated for YouTube audio-only formats and `worstaudio` means what D2 says: from yt-dlp's format-selection docs, not from
  a run here. The builder checks the docs for the installed yt-dlp; the live log line in §4 is the proof.
- The MB/min figures in §2 are typical YouTube itag bitrates, not measured on the owner's queue.

## 6. P1 handed to review (planner record, 2026-10-19 23:40Z)

Builder report 23:21Z: transcriptor `feat/issue18-audio-bitrate` @ 65added; pytest 184 passed / 0 failed (+10); default shipped
`bestaudio[abr<=64]/worstaudio/bestaudio/best`, `preferredquality '64'`; `YTDLP_MAX_ABR=0` restores the pre-#18 options; an offline
yt-dlp selector check against a YouTube-like format set picks itag 249. Handed to the reviewer. Not pushed.

**Deviation accepted, erratum to §4.1-4.2:** the plan said `logger.warning` / `caplog`; `ytdlp_opts.py` has no module logger (its only
logger is the redacting one it hands to yt-dlp at `:133`) and already reports with `print` (14 calls at adb09d4), so the builder used
`print` and `capsys`. That is the file's convention; the plan was wrong for this file.

Verified by the planner (read-only on 65added): one commit on adb09d4; two files, `ytdlp_opts.py` (+36/−2) and
`tests/test_ytdlp_opts.py`; `max_abr_kbps()` reads the env at call time, unset/empty → 64, `int` failure or negative → 64 with one
warning naming the raw value, `0` → falsy → `bestaudio/best` and `'192'`; otherwise the D2 string and `str(cap)`; codec mp3
unchanged; nothing else in `build_ydl_opts` changed; no credential-shaped text in the diff. Not verified by the planner: the pytest
count and the offline selector check (builder's run; reviewer's and lead's follow).

**Reviewer (23:22Z):** cleared at 65added, no blocking findings, no implementation edited; two-file diff reviewed against D1-D4.
Reviewer's run: `python -m pytest -q` exit 0, 184 passed / 0 failed / 0 skipped. Independent offline check with the installed yt-dlp's
real format selector on synthetic formats (no network): capped picks itag 249 (50.1 kbps), uncapped picks 251 (133.9 kbps), with no
stream under the cap the fallback picks the lowest available audio (140, 129.5 kbps), and unknown-abr-only and muxed-only sets remain
selectable; five assertions pass. That resolves §5's caveat on `abr`/`worstaudio` semantics. Reviewer's framing, recorded: the cap is a
preferred bitrate with availability fallbacks, not an absolute ceiling (D2 as designed). Artifacts committed docs-only by the builder at
c0c762e on 65added (`docs/review/issue-18-p1/01-*`, four files, synthetic `example.invalid` URLs only), verified by the planner.
Code head for the lead's run and deploy: 65added; branch tip: c0c762e.

## 7. P1 closed (lead, 2026-10-19 23:25Z)

transcriptor `feat/issue18-audio-bitrate` code `65added` (2 files: `ytdlp_opts.py` +38 adds `YTDLP_MAX_ABR` → `max_abr_kbps()` and the
capped format `bestaudio[abr<=N]/worstaudio/bestaudio/best` with `preferredquality` = N, 0 = the old options; `tests/test_ytdlp_opts.py`
+52), branch tip `c0c762e` (reviewer artifacts, docs-only). Builder: pytest 184/0 (+10), mutation caught. Reviewer (row
`qitem-20261019232233-883e6179`): compile, 184/0, five real yt-dlp selector cases (capped → 249, uncapped → 251, no-under-cap →
smallest, unknown-abr and muxed fallbacks). Lead's independent run (throwaway worktree, python3.13 venv with pytest + yt-dlp):
compile clean on the four processing files, **184 passed / 0 failed**; diff read: scope confirmed. **Closed.** Not verified: a live
proxied download. Deploy = transcriptor image from `65added` (`Dockerfile.optimized`, linux/amd64), rollback tag
`youtube-video-transcriptor:pre-issue18`, rollout restart (also clears the #17 stall); live: first videos download at ≤ 64 kbps
(log "format" line / file size), queue drains, proxy GB consumption tracked. Awaiting the owner's "deploy".

## 8. Deployed (lead, 2026-10-19 23:30Z, owner "go ahead with the deploys")

Image `youtube-video-transcriptor:optimized` from a throwaway worktree at `65added` (`Dockerfile.optimized`, linux/amd64), pushed,
rolled; rollback tag `pre-issue18` (= the hotfix image). The restart also cleared the #17 stall (ten held leases). Within four minutes:
10 videos completed, 304 processing, 0 proxy 402s, 0 bot checks — and **every completion so far came from YouTube auto captions**
(json3 subtitle files of a few KB; no audio download, no Replicate run). The owner's rotating-residential Webshare bandwidth
(bought 2026-10-19, same `p.webshare.io` gateway) is what unblocked the captions-first path parked under #3. Where audio is still
needed the cap applies (reviewer-proven selector). Bandwidth is now dominated by player-API JSON and subtitle files, far under the 5 GB cap.

Pushed 2026-10-19: rag-widget main `e73fa05` (#4), chat-copilot main `a414185` (#15), youtube-video-transcriptor main `c0c762e` (#18). Issues closed. (The first push attempt recorded the pre-push mains by mistake; corrected.)
