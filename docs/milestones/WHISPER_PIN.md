# WHISPER_PIN — the Whisper fallback's Replicate version is disabled

Seen 2026-12-17 22:2xZ during the LangChain retry: 7 ready, 23 ingesting, 2 `error` = "Transcription produced no segments:
ReplicateError … title: Version disabled, status 422" after 3 attempts per chunk. The two talks have no captions, so the captions-first
path handed them to Whisper, and the pinned `vaibhavs10/incredibly-fast-whisper` version is gone from the model's version list.
Captions-path transcription is unaffected. Every Whisper-only request (`quality=whisper`) and every caption-less video fails until this
ships.

## §1 Plan (planner, 2026-12-17, read-only; anchors at transcriptor `origin/main` 1e2c9ee, rag-widget `origin/main` c40655d)

### 1.1 Facts

- **Pins are env on the Deployment**, not in the image: `kubernetes/base/youtube-video-transcriptor.yml:103-106` sets
  `OPENAI_WHISPER=openai/whisper:8099696689d2…` and `FAST_WHISPER=vaibhavs10/incredibly-fast-whisper:3ab86df6c8f5…`. The k3s overlay
  renders `kubernetes/base` (`overlays/k3s/kustomization.yaml:133` patches only resources); `kubernetes/production/youtube-transcriptor-prod.yml:97`
  is the old non-kustomize copy, kept in step by hand. The worker reads them at `cloud-vm-processor.py:64-66`.
- **The fast model is the primary, not the fallback.** rag-widget publishes `model_type: "fast"` on every request unless told otherwise
  (`src/services/messaging/pubSubService.ts:119`); the worker picks `FAST_WHISPER` for `fast` and `OPENAI_WHISPER` otherwise
  (`get_model_info`, `cloud-vm-processor.py:148-179`). `quality` chooses captions-first vs Whisper-only; `model_type` chooses which
  Whisper (`:1370-1378`). Nothing today falls from one model to the other.
- **The 422 is treated like any error:** the Replicate loop retries `TRANSCRIBE_MAX_RETRIES` (3) times with backoff for every exception
  that is not a throttle (`:507-515, 730-760`; `is_throttle_error` :445), so a permanently disabled version costs three attempts per chunk
  and then fails the video.
- **Replicate today** (pages read 2026-12-17): `incredibly-fast-whisper` runs on an L40S at $0.000975/s, "about $0.0044 per run",
  "typically within 5 seconds"; its README benchmark is 150 min of audio in 1 min 38 s. Versions listed: `c6433aab…` (latest),
  `9355ba56…`, `37dfc0d6…`; the pinned `3ab86df6…` is not listed and no page says why. `openai/whisper` runs large-v3 only, on a T4 at
  $0.000225/s, "about $0.0018 per run", "typically within 8 seconds" (that estimate is for short clips; a 5-minute chunk on a T4 is
  much longer, not measured here). The lead's in-pod read: `c6433aab…` created 2024-01-31, input `audio, batch_size, diarise_audio,
  hf_token, language, task, timestamp`. Replicate's docs say nothing about what a disabled version returns to pinned callers or whether
  unknown input keys are ignored; the 422 text and a year of working calls are the only evidence.
- **The parser** (`:536-600`) accepts the fast model's "direct format" `{text, chunks: [{text, timestamp: [start, end]}]}` and falls back
  to the full text as one segment. That shape is the Hugging Face pipeline output the model has returned on every version (the cog
  returns `pipe(...)` unchanged); the Output schema of `c6433aab…` is read in-pod before the pin moves (R2). The call sends openai-style
  inputs (`translate`, `temperature`, `transcription: "srt"`, `:520-527`) to both models; the old fast pin tolerated them.
- Cost per audio minute, from the page figures: fast ≈ 3-5 s of L40S per 5-minute chunk ≈ $0.001/min (the talks plan's $0.0009/min);
  openai large-v3 on a T4 is cheaper per second but slower, so per minute it is of the same order or more. Neither is the deciding factor.

### 1.2 Rulings

- **R1 Keep `incredibly-fast-whisper` as the primary, at the latest version `c6433aab18b7318bbae316495f1a097fc067deef7d59dc2f33e45077ae5956c7`;
  keep `openai/whisper:8099696689d2…` as the second model.** The parser matches the fast model, it is the faster of the two by far,
  and its pin is the only broken thing. Switching the primary to openai would change output shape, speed and cost for every
  Whisper minute to fix a one-line pin.
- **R2 Schema check before the pin moves (lead, in-pod, read-only, one minute):**
  `kubectl -n rag-widget exec deploy/youtube-video-transcriptor -- python -c "import replicate,json; v=replicate.models.get('vaibhavs10/incredibly-fast-whisper').versions.get('c6433aab18b7318bbae316495f1a097fc067deef7d59dc2f33e45077ae5956c7'); print(json.dumps(v.openapi_schema['components']['schemas']['Output'],indent=1))"`.
  If it is an object with `text` and `chunks` (or `chunks` items with `text` and `timestamp`), the parser needs no change and P1 is
  manifest-only. Anything else stops P1 and makes the parser change part of P2. Paste the result into §2.
- **R3 One disabled version must never fail a video (code, P2):**
  - classify Replicate errors in the loop: HTTP 422 whose message contains `Version disabled`, `version does not exist` or `not found`
    is **permanent for that model**: no retry on it; the chunk is retried **once on the other model** (`fast` ↔ `openai`), with its
    own parser branch, and the video's `transcript_source` stays `whisper`. Transient errors keep the existing 3 attempts and the
    throttle budget;
  - the switch logs one ERROR line per process, `whisper_version_disabled model=<id> version=<12 chars>`, so the watch names it (R6);
  - **startup self-check:** at boot, `replicate.models.get(model).versions.get(version)` for both pins; a missing version logs the same
    ERROR line at start, so the watch flags a dead pin at the next tick instead of at the next caption-less customer video. Failure of
    the check itself (network) is a WARN, never fatal;
  - per-model inputs: the fast call sends `audio, language, task: "transcribe", timestamp: "chunk"` (its schema); the openai call keeps
    `audio, language, translate, temperature, transcription: "srt"`. Removes the reliance on unknown keys being ignored.
- **R4 Two steps, in this order.**
  - **P1 (rag-widget, manifests only, no image):** `kubernetes/base/youtube-video-transcriptor.yml:105` and
    `kubernetes/production/youtube-transcriptor-prod.yml:97` move `FAST_WHISPER` to `c6433aab…`. Bar: `kubectl kustomize
    kubernetes/overlays/k3s | diff` against main shows exactly one changed line. Ship: `kubectl apply -k` + the Deployment rolls because
    its pod template changed; on the owner's word. No rollback tag: the previous env is a dead pin, so "back" is R3's other model.
  - **P2 (transcriptor repo, `fix/whisper-fallback` off `1e2c9ee`):** R3 with tests (a mocked 422 on the fast model → one openai call,
    segments from the openai branch; a transient error → 3 attempts, no switch; startup check logs on a missing version), `pytest -q`
    bar, image rebuild and the same ship as TRANSCRIPTOR_YTDLP (rollback tag `pre-whisper-fallback`). Files are CRLF (`Dockerfile.optimized`,
    `requirements-optimized.txt`); `cloud-vm-processor.py` is LF.
- **R3a (2026-12-17 22:43Z, lead's finding in §2):** the P1 proof talk completed through captions, so the new pin is still
  unproven, and the first run's 15 failures were **caption fetches failing under 32-parallel load**, then Whisper on the retired
  version. P2 adds: (a) retry the caption fetch once (short backoff) before falling to Whisper, so a transient caption error does not
  buy a Whisper run; (b) log the caption-stage error as a named phrase, `captions_fetch_failed reason=<summary>`, for the watch (R6
  gains it); (c) tests for both. R5's proof needs a **caption-less** CC fixture: the builder names one in P2's hand-off (verify with
  `yt-dlp --list-subs`: no subtitles and no automatic captions), and the lead runs the proof on it; a video that has captions proves
  nothing about the pin.
- **R5 Proof, after P1 (owner's key, internal wallet, cents):** one short CC-licensed video **without captions** through
  `POST /v1/transcribe {url, quality: "whisper"}`, polled to `completed`; `GET /v1/sources/{id}` shows `transcript_source: whisper`
  and segments > 0; the pod log shows the fast model's version and Replicate `predict_time`. Record the seconds and the cents in §2
  (that is the first measured per-minute cost for the talks plan). After P2, the fallback is proven by the unit tests and the startup
  line in the pod log; a live cross-model run needs a disabled pin and is not staged.
- **R6 OBSERVABILITY B1 follow-up (lead's script, one line):** add `Version disabled` and `whisper_version_disabled` to the transcriptor
  read's named phrases, so this class flags with its cause. Until P2 ships, the phrase in the pod log is Replicate's own
  `title: Version disabled`.
- **R7 The two failed LangChain talks:** after P1 and the proof, re-run them by TALKS_REFRESH R8 (dashboard retry of failed rows
  first; else the psql path). They are `failed` rows with the Whisper error, not the yt-dlp one.

### 1.3 Not verified here
- The Output schema of `c6433aab…` (R2 reads it). Whether the old pin was deleted or disabled by the maintainer (irrelevant to the fix).
- Whether Replicate ignores unknown input keys on the new version (P1 relies on it as the old pin did; P2 removes the reliance; the R5
  proof is the test).
- openai/whisper large-v3 speed on a T4 for a 5-minute chunk, and so its per-minute cost.
- That the k3s overlay has no patch touching the transcriptor's env (`kustomization.yaml:133` patches resources only; the builder's
  render diff is the check).

## §2 Record (lead)
- **R2 result (lead, in-pod, 22:33Z).** The version's OpenAPI `Output` schema is untyped (`{"title": "Output"}`), so the schema alone does not answer. Two reads that do: (1) `replicate.models.get('vaibhavs10/incredibly-fast-whisper').default_example` (version `37dfc0d6a7eb`, a currently listed version of the same model) has output `{"text": "...", "chunks": [{"text": "...", "timestamp": [start, end]}, ...]}` (3 chunks on the example), which is exactly the shape `cloud-vm-processor.py:546-560` parses ("Detected direct format from incredibly-fast-whisper model"); (2) the `c6433aab…` Input schema is `audio, batch_size, diarise_audio, hf_token, language, task, timestamp` (the example's `return_timestamps` was renamed `timestamp` by this version; default `chunk`, which yields chunks). **Ruling: the pin move is manifest-only; P1 proceeds.** Caveat carried to P2 (per-model inputs): the worker sends `language, translate, temperature, transcription` (`:524-528`, the openai/whisper fields) to both models; the retired pin accepted the extras (fast-whisper worked through TC2 on 2026-10-23 with the same call), so the proof R5 is the real test of `c6433aab…`'s tolerance; if R5 returns an input-validation 422, P2's per-model inputs move ahead of the retry.
- **Scale of the failure in the LangChain retry (22:30Z):** 5 of 32 talks have no captions and all 5 failed on `Version disabled`; the other 27 go through captions (10 ready, 17 ingesting at that moment).
- **Pre-apply read (lead, 22:34Z), `kubectl diff -k kubernetes/overlays/k3s` at `d1dc33b` against live:** three objects differ. `youtube-video-transcriptor`: the pin line (intended) plus `YTDLP_PROXY_CHAIN` from secret `youtube-proxy` (optional), which the manifests carry and live does not (pre-existing drift: that env was never applied). `api-service`: the two CDP env entries only move position (ordering, no content change). `rag-widget-ingress`: path rules reorder only. Decision: the owner's word covers the pin; the apply is the narrowest mutation that does exactly that, `kubectl set env deployment/youtube-video-transcriptor FAST_WHISPER=<new value>`, after the running LangChain job ends (an apply restarts the pod mid-job). The proxy-chain drift is recorded here for the planner (TALKS_INGEST_AGENT or a small ops row), not applied today. Rollback = `set env` back to the old value (recorded in §1.1).
- **P1 applied (owner's "apply whisper pin" 22:32Z; applied 22:39Z after the LangChain job ended):** rag-widget `main` = `d1dc33b`; live change by `kubectl set env deployment/youtube-video-transcriptor FAST_WHISPER=vaibhavs10/incredibly-fast-whisper:c6433aab…`; rollout complete, pod `6fb9d67756-5cxng` ready, env verified in-pod. Rollback: `set env` to the `3ab86df6…` value (would restore the failure; kept only as the record). R5 proof: `IIchUA5T3gs` (628 s, no captions) through `ingest.ts --apply` on a one-row CSV; result in TALKS_REFRESH §1.5. P2 (code: cross-model fallback, startup self-check, per-model inputs) unparked.
- **R5 proof result (22:41Z): inconclusive for Whisper.** `IIchUA5T3gs` completed ($0.11, 10 segments) but via the manual English caption track ("captions 1, whisper 0"): the pod log shows `captions - INFO - Fetching manual caption track en` succeeding. So the talk has captions, and the first run's failure was the caption fetch failing (under 32 parallel downloads through the proxy; the old pod's log is gone with the rollout, so the caption-stage error text is not recorded) and then the Whisper fallback hitting the retired version. Consequences: (1) the "15 talks without captions" reading in §2 above was wrong; they are 15 talks whose caption fetch failed on that run; (2) the new pin is still unproven; the re-run of the remaining 14 is the next chance (whichever of them falls to Whisper proves it); if all 14 go via captions, R5 needs a genuinely caption-less CC video (P2's test fixture); (3) P2 should also make a caption-fetch failure retry captions once before Whisper, and log the caption-stage error as a named phrase for the watch.
- **R5 settled (23:2xZ): the pin is proven on real talks.** The 14-talk re-run completed with `captions 11, whisper 3`: three LangChain talks were transcribed by `incredibly-fast-whisper:c6433aab…` through the live path (quote, debit, worker, parser, segments) with no error. The caption-less fixture (`qJARfWkQyH4`) was not run: it would add nothing to that proof, and P2's cross-model fallback cannot be exercised live without a disabled pin (its unit tests cover it, 231 passed in-image). P2 deployed 23:06Z (owner's "deploy worker fix"): transcriptor `origin/main` = `179b54e`, image `3c5127dd8564`, rollback tag `pre-whisper-fallback` = `d49dd87136a9`; startup pin check logged both pins alive.
