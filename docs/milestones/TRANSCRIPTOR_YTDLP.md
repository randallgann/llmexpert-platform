# TRANSCRIPTOR_YTDLP — every YouTube download fails: stale yt-dlp on a Python the current yt-dlp no longer supports

The LangChain batch (TALKS_REFRESH §1.5, 2026-12-17 20:03Z) failed 0/32: every download in `youtube-video-transcriptor` ended with
`ERROR: [youtube] <id>: The page needs to be reloaded.` The last successful ingest with this image was TC2 (2026-10-23). **The x402 and
keyless `POST /v1/transcribe` paths, every dashboard transcription, and the Talks ingest all run through this one worker, so until it is
fixed no paid or free transcription works for anyone.** This packet restores it.

## §1 Plan (planner, 2026-12-17, read-only; anchors at youtube-video-transcriptor `origin/main` f1f775e)

### 1.1 Facts

- **The lead's container proof** (python:3.12-slim on this Mac, home IP, no proxy, deno 2.9.9, `pip install "yt-dlp[default]"` → yt-dlp
  2026.12.12 + yt-dlp-ejs 0.9.0): on the failing `xy_7SzwsIjM`, `player_client=default` resolves formats; `android` answers "Requested
  format is not available" (no formats at all); `web_safari` the same. yt-dlp 2025.10.14 without EJS: `default` → "The page needs to be
  reloaded". The pod runs yt-dlp 2026.08.19 with no `yt-dlp-ejs` package.
- **Why the pod froze at 2026.08.19 although `requirements-optimized.txt` says `yt-dlp>=2023.3.4`:** the image is `ubuntu:22.04`
  (`Dockerfile.optimized:1`), whose `python3` is 3.10.12, and **yt-dlp supports only Python 3.11+** (yt-dlp README, "Differences in
  default behavior", read 2026-12-17). pip resolves the newest release whose `Requires-Python` fits 3.10, so a rebuild on this base
  can never reach the fixed releases. The base image has to move; bumping the pin alone would fail or silently keep an old release.
- **What the worker asks yt-dlp for today** (`ytdlp_opts.py:233-262`, `build_ydl_opts`): `remote_components: ['ejs:github']` (fetch the
  solver scripts from GitHub at run time), `player_client: ['android', 'ios', 'tv']` (comment: "the default web client now fails ...
  the android client extracts formats and captions reliably", written when that was true), bitrate cap `bestaudio[abr<=64]/worstaudio/
  bestaudio/best` (issue #18), `socket_timeout` 60, `retries` 10, the proxy chain. `build_probe_opts` and the captions download
  (`captions.py:255-269`) reuse the same function with `audio=False`, so one client list serves formats, the probe and captions.
- **yt-dlp's documented defaults now** (README `player_client`): the default clients are `tv_samsung,visionos`; `tv_samsung` is
  omitted when no JavaScript runtime is present; `default` names that set and keeps yt-dlp's own special-case fallbacks. `android`
  is only added for livestreams. **`remote_components` "is currently not needed if you ... have the requisite version of the
  yt-dlp-ejs package installed"**, and the GitHub fetch "may not work if GitHub release assets are not accessible from your network".
  `yt-dlp[default]` pins the exact `yt-dlp-ejs` version its release requires, and yt-dlp ignores any other version. Deno minimum for
  EJS is 2.3.0.
- **Deno is unpinned:** `Dockerfile.optimized:12` downloads `releases/latest`, so every build gets a different runtime (2.9.7 in the pod,
  2.9.9 in the proof).
- **Tests:** `tests/test_ytdlp_opts.py` asserts the exact option dict (`MAIN_AUDIO_OPTS`, lines 13-19, including `remote_components` and
  the client list) and that captions and probe options share `extractor_args` and `remote_components` (line 67). Bar: `.venv/bin/python
  -m pytest -q` plus `py_compile` of the entry modules; no linter. `Dockerfile.optimized` and `requirements-optimized.txt` are CRLF.
- **Ship path:** `rag-widget/scripts/production/k3s-push-image.sh llmexpert.local/youtube-video-transcriptor:optimized
  youtube-video-transcriptor` (docker save over SSH into containerd, `IfNotPresent`, then a restart); rollback tags are cut on the node
  with `k3s ctr -n k8s.io images tag --force` (T4_DEPLOY_CHECKLIST.md:22). Egress from the pod is not restricted by the NetworkPolicies.

### 1.2 Rulings

- **R1 Base image `python:3.12-slim-bookworm`** (the proof's Python), replacing `ubuntu:22.04`. `apt-get install ffmpeg curl unzip
  ca-certificates` stays; `python3-pip` comes with the image (the official python images allow `pip3 install` into the system
  site-packages; no `--break-system-packages`). Everything else in the Dockerfile (COPY lines, `PYTHONUNBUFFERED`, `TMPDIR`, entrypoint)
  is unchanged. Tag stays `:optimized`.
- **R2 Pin yt-dlp exactly: `yt-dlp[default]==2026.12.12`** in `requirements-optimized.txt`. Exact, not a floor: the floor is what left
  the pod silently on August's release, and a frozen image should name what it runs; the next bump is a one-line, reviewed change.
  The extra brings `yt-dlp-ejs` at the version this release requires. The other requirements keep their floors (out of scope; a full
  freeze is a later packet).
- **R3 Pin deno: `v2.9.9`** (`releases/download/v2.9.9/deno-x86_64-unknown-linux-gnu.zip`), the version the proof ran, above the 2.3.0
  minimum. The Dockerfile comment names the EJS wiki as the reason deno is there.
- **R4 Drop `remote_components: ['ejs:github']`.** With the package pinned by R2 it adds nothing (yt-dlp only accepts the version its
  pyproject names, which is the one installed) and it costs a GitHub call from the pod on first use. Determinism wins; if a future
  YouTube change needs a newer solver, R2's pin is bumped and the image rebuilt, which is the only way a frozen image should change.
- **R5 `player_client: ['default']`** for the audio download, the probe and the captions fetch. `default` is yt-dlp's maintained set with
  its own fallbacks; `android` returns no formats now and is dropped; `ios` and `tv` are not re-added because `default` already covers the
  TV path and extra clients only add requests on failure. **Captions decide the one open point:** if the builder's proof (1.3 step 3) shows
  `subtitles` / `automatic_captions` empty under `default` for talks that have them on YouTube, the list becomes `['default', 'web']`
  for the whole function (one list, as today), and the comment says why. The comment on the old list is rewritten to today's facts.
- **R6 Format, timeouts, retries and the proxy chain are untouched** (`bestaudio[abr<=64]/worstaudio/bestaudio/best`, 60 s, 10, 10).
  A note for the record: `default`'s audio formats (e.g. 250, about 70 kbps opus) exceed the 64 kbps cap, so `worstaudio` (249, about
  50 kbps) is what Whisper will mostly get; that is within issue #18's intent and the proof should print which format id was chosen.
- **R7 Tests:** `MAIN_AUDIO_OPTS` loses `remote_components` and takes the new client list; the "captions and probe share the main options"
  assertion drops `remote_components` from its key list; a new assertion that `'android'` is not in `player_client` (so the dead
  client cannot come back by habit). `py_compile` of the entry modules. All on the lead's slot.
- **R8 Container proof (builder, on the lead's slot; the Mac's home IP, no proxy, no cookies; nothing paid, nothing in the cluster):**
  1. `docker build -f Dockerfile.optimized -t llmexpert.local/youtube-video-transcriptor:optimized .` in the repo; record the image size.
  2. In the image: `yt-dlp --version` (2026.12.12), `python3 -c "import yt_dlp_ejs, sys; print(yt_dlp_ejs.__version__, sys.version)"`,
     `deno --version` (2.9.9). Paste the three lines into §2.
  3. For three of the 32 ids, `xy_7SzwsIjM`, `lXZb21CfeIY`, `QDQT99csHJQ`, inside the container with the proxy env unset: a small Python
     driver importing the worker's own `build_ydl_opts(work_dir, audio=True)` → `extract_info(url, download=False)` prints title, the
     selected `format_id` and `abr`; then `captions.fetch_captions(url, 'en', work_dir=...)` writes the json3 track and the driver prints
     its segment count. All three must resolve formats; captions must come back for the talks that show captions on YouTube (R5
     decides the list from this). The driver is a scratch file, not committed. yt-dlp's own output goes through the worker's logger as
     today (proxy redaction), even though no proxy is set here.
  4. `.venv/bin/python -m pytest -q` green; `py_compile` green.
  The proxy path (p.webshare.io, `proxy_chain.py`) is not exercised from the Mac and is proven by the deploy.
- **R9 Scope** (branch `fix/ytdlp-ejs` off `origin/main` f1f775e): `Dockerfile.optimized` (R1, R3; CRLF, edit as bytes),
  `requirements-optimized.txt` (R2; CRLF), `ytdlp_opts.py` (R4, R5 and comments), `tests/test_ytdlp_opts.py` (R7), `CLAUDE.md` of that
  repo if it names the base image or yt-dlp version. Nothing in `captions.py`, `proxy_chain.py` or the processor unless R5's caption
  outcome forces a one-line change there, which the builder reports. No change in rag-widget.
- **R10 Deploy and done (lead, owner's word):** cut `pre-ytdlp-ejs` on the node from the current `:optimized`; ship with
  `k3s-push-image.sh ... youtube-video-transcriptor` and restart; watch one pod log for the yt-dlp version line and no "page needs to be
  reloaded". Then TALKS_REFRESH R5 steps 4-7 on the owner's word: dry run, `--apply --conference langchain-interrupt`, metadata, verify.
  Done when the batch job completes with 0 failed and the usage tick shows no yt-dlp errors. Rollback: retag `pre-ytdlp-ejs` →
  `:optimized` and restart (the old image fails every download, so a rollback only buys time for a different fix).

### 1.3 Not verified here
- Which yt-dlp release first required Python 3.11, so whether 2026.08.19 was the last 3.10 release (the mechanism is certain from the
  README; the exact boundary is not needed for the fix).
- Captions under `default` (R5's open point; the proof decides).
- Behaviour through the Webshare proxy with the TV clients (deploy proves it; TC2 ran captions through the proxy with `android`).
- Whether any other script in the repo (`download-youtube-video.py`, `utils/`) builds its own options; they are not in the image's
  processing path (`cloud-vm-processor.py` → `yt-dlp-aduio-processor-v1.py` → `ytdlp_opts.py`, `captions.py`).

### §2 Record (lead and builder fill)
- Proof lines (R8.2): ...  Formats and captions for the three ids (R8.3): ...  Image size: ...  Deploy: ... Batch retry: ...

## §2 Lead record

- **Review:** clear at `1e2c9ee` (reviewer, 20:35Z). Rollback tag cut 20:36Z: `youtube-video-transcriptor:pre-ytdlp-ejs` = `1751d878c22c` (the 2026-08 build).
- **Deploy (owner's "deploy transcriber", 21:58Z):** `fix/ytdlp-ejs` pushed to transcriptor `origin/main` (= `1e2c9ee`); image `llmexpert.local/youtube-video-transcriptor:optimized` (`d49dd87136a9`, 1.38 GB) streamed to the node 22:00Z; rollout complete; pod `6ffd4c6f84-z5f2l` ready, "Service ready - listening"; in-pod `yt-dlp 2026.12.12`, `Python 3.12.16`. Local Docker cleaned after (builder prune 1.38 GB, image prune 730 MB, volumes 705 MB).
- **Retry of the LangChain batch:** the dry run reports 0 to ingest / 32 skipped because the failed run left 32 `status=error` sources in the collection and `ingest.ts` skips every existing id; no `/v1` retry exists. Mechanism: TALKS_REFRESH.md §1.6 R8 (planner); the lead runs it on the owner's "retry langchain".
- **Not verified:** a real download through the Webshare proxy from the pod (the first retry is that proof); `README.md:160` still says Python 3.10 (out of scope, noted).
