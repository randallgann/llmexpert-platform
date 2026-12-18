# TRANSCRIPTOR_MEMORY — the worker OOM-loops at ten parallel downloads

Incident (lead, 2026-12-17 23:04Z): during the 14-talk LangChain re-run the transcriptor pod went CrashLoopBackOff (8 restarts in 25 min),
`OOMKilled` exit 137; node dmesg: "Memory cgroup out of memory: Killed process (deno) total-vm 18.4 GB anon-rss 147-180 MB", repeatedly.
yt-dlp 2026.12.12 (TRANSCRIPTOR_YTDLP) solves YouTube's JS challenges in an external deno runtime, one process per download; the live
`MAX_MESSAGES=10` lets ten downloads run at once. Every crash redelivers all in-flight messages, so the loop never drains.

## §1 Plan (planner, 2026-12-17 23:1xZ, read-only; anchors at rag-widget `origin/main` d1dc33b, worker `origin/main` 1e2c9ee)

### 1.1 Facts

- **Concurrency is Pub/Sub flow control:** `FlowControl(max_messages=MAX_MESSAGES)` (`cloud-vm-processor.py:2058`), `MAX_MESSAGES` from env,
  default 1 (`:60`); the base manifest sets `"10"` as a literal (`kubernetes/base/youtube-video-transcriptor.yml:74-75`), no overlay
  overrides it. Each message runs `process_message` → `download_video` (`:1412, 1573, 263`) as a subprocess of the yt-dlp helper, then
  chunking (ffmpeg), uploads on a 5-thread pool (`:474`) and transcription on a 5-thread pool (`:935`). So the pod's peak is ten yt-dlp
  processes, each with its own deno, plus up to ten audio files being chunked.
- **The deno cost is per concurrent download:** 147-180 MB resident each (dmesg); ten of them is 1.5-1.8 GB before Python, ffmpeg and the
  audio buffers. The limit is 2Gi (`overlays/production/kustomization.yaml:520-523`; request 512Mi from the k3s patch `overlays/k3s/
  kustomization.yaml:133-141`). The 32-talk run at 22:06Z survived on the same settings, so the margin was thin, not absent: a few
  long videos chunked at once tipped it.
- **yt-dlp gives no knob for the runtime's memory.** The EJS wiki (read 2026-12-17) documents `--js-runtimes deno[:path]|node|bun|quickjs`
  and nothing that passes flags to deno, bounds its memory, or shares one runtime across downloads; nothing about a solver cache either
  (not verified in the source). The only bound is **how many downloads run at once**.
- **Node headroom (lead, 23:05Z):** 7.9 GB total, 5.5 GB available with the transcriptor at 887Mi and ten messages in flight. Limits
  already sum to about 12 GiB (LEARN-04); the other pods' limits: api-service 1Gi, chat-copilot 1Gi, qdrant 2Gi, postgres 4Gi, redis 1Gi,
  apisix 512Mi, frontend 256Mi, mcp-shim 256Mi. Limits are not reservations; what the node can actually give the worker is the
  available memory minus the others' real use, about 4-5 GB today.
- **A crash is worse than slowness:** `await_callbacks_on_shutdown=True` (`:2067`) does not help an OOM kill; every in-flight message is
  redelivered, each redelivery restarts a download and a deno, and the paid attempt counter (`max_delivery_attempts`, `:73-74`) ticks
  toward a final failure that refunds a video nothing was wrong with.

### 1.2 Rulings

- **R1 Immediate (lead, owner's word, two live commands, then the row's note):**
  `kubectl -n rag-widget set env deploy/youtube-video-transcriptor MAX_MESSAGES=3` and
  `kubectl -n rag-widget set resources deploy/youtube-video-transcriptor --limits=memory=3Gi` (request stays 512Mi). Why 3: three
  deno ≈ 0.55 GB + three audio pipelines ≈ 0.4 GB + Python ≈ 0.3 GB sits near 1.3 GB, under half the new limit, so one long video cannot
  tip it; 4 would still fit the arithmetic but leaves no margin for a Whisper-path video (its chunks are uploaded and transcribed in
  parallel from the same pod). Why 3Gi: the node has it (5.5 GB available), it only raises limit over-commit by 1 GiB, and the point of
  the limit is to cap a runaway, not to budget the normal case. Both `set` commands roll the Deployment once each (do the env first, or
  edit both in one `kubectl patch`). The backlog drains at three at a time; nothing else changes. **Until R2 lands, a `kubectl apply -k`
  of the overlay would put 10 and 2Gi back**: the lead's deploy note must say so.
- **R2 Durable overlay (rag-widget, builder, urgent):** in `kubernetes/overlays/k3s/kustomization.yaml`'s transcriptor patch, add
  `MAX_MESSAGES=3` (an env override, by `op: replace` on the env entry's value or a strategic-merge env patch) and
  `limits.memory: 3Gi`; base keeps `10`/2Gi for any larger node. `kubernetes/production/youtube-transcriptor-prod.yml` (the hand copy)
  gets the same two values. Bar: a kustomize render diff against main shows exactly those changes.
- **R3 Durable worker (transcriptor, builder, routine, after R2):** a **download semaphore** separate from flow control:
  `DOWNLOAD_CONCURRENCY` env (default 2) wrapped around `download_video` (`:1573`), so a message past the semaphore waits for a download
  slot while captions, uploads and transcription of other messages continue. With that, `MAX_MESSAGES` can go back up (4-6) without
  more than two deno at once; the deno count becomes a number the manifest states, not an accident of flow control. Log one INFO line
  when a message waits for a slot longer than 60 s (so the watch can see queueing). Test: with concurrency 1 and three messages, the
  download calls are serialised and the other stages are not.
- **R3a (2026-12-17 23:4xZ, reviewer's finding):** the probe (`cloud-vm-processor.py:1375`) and the captions fetch (`:1540`,
  `captions.py:303-313`) also run yt-dlp, and any yt-dlp extraction can solve the JS challenge and spawn a deno, so a semaphore around
  `download_video` alone does not bound the solvers. **The semaphore bounds every yt-dlp invocation**: probe, captions and download each
  acquire it (three short, sequential holds per message; the download hold is the long one), named `YTDLP_CONCURRENCY`, default 2.
  The guarantee is then exact: at most N yt-dlp processes, hence at most N deno, whatever `MAX_MESSAGES` is. Chunking, uploads and
  transcription stay outside it. Safe concurrency after R3: `MAX_MESSAGES` may rise to **4**, not 6, until §2 carries a `kubectl top`
  reading of a full backlog at 4; the planner acks the step. The row's test adds: a probe, a captions fetch and a download from three
  messages with concurrency 1 never overlap, while transcription of a fourth does.
- **R4 The watch (OBSERVABILITY B1 follow-up, lead's script, a few lines in the transcriptor read):** `kubectl get pod -l
  app=youtube-video-transcriptor -o json` → `restartCount` and `lastState.terminated.reason`; keep the last restart count in the watch's
  state file; flag `transcriptor restarts: N (OOMKilled)` on any increase in the window, naming the reason. `OOMKilled` and
  `CrashLoopBackOff` join the named phrases. This flags within 8 h; the loop today was found by a person watching the retry.
- **R5 Note for the weekly agent (TALKS_INGEST_AGENT):** the batch size is not the limit; `ingest.ts` publishes the whole week at once
  and Pub/Sub holds the backlog, while flow control bounds the pod. At 3 in flight and 3-8 minutes a talk, 40 talks take about 1-2 h,
  which is fine for a Friday wake. What the agent must never do is raise `MAX_MESSAGES` to go faster: the knob is R3's download
  concurrency, and the ceiling is the node's memory, not the proxy. Add to §1.7's defaults: "worker concurrency is the manifest's; the
  loop does not touch it".

### 1.3 Not verified here
- The per-pipeline memory of ffmpeg chunking and the Python process (the 1.3 GB figure is arithmetic on the dmesg deno numbers plus
  typical values; `kubectl top pod` during the drained backlog is the measurement, and the lead records it in §2).
- Whether yt-dlp caches solved challenges across downloads in one process (irrelevant to the fix: each download is its own process here).
- That no other overlay layer sets `MAX_MESSAGES` (grep found only the base literal).

## §2 Record (lead)

## §2 Record (lead)

- **Incident:** 23:04Z the transcriptor pod (`6fb9d67756-5cxng`, P1 image) in CrashLoopBackOff, 8 restarts in 25 min, `Last State: OOMKilled`, exit 137; node `dmesg`: deno processes (anon-rss 147-180 MB each, total-vm 18 GB) killed by the memory cgroup; 14 LangChain re-run messages redelivered on every crash. 23:06Z P2 image rolled out (owner's "deploy worker fix"); its pod OOM-killed once more at 23:08:29Z, memory back at 1.7 GB of 2 GB within 3 min.
- **R1 applied (owner's "apply memory cap" 23:15Z):** `kubectl set env deployment/youtube-video-transcriptor MAX_MESSAGES=3`, then `set resources --limits=memory=3Gi` (request stays 512Mi); rollout complete, pod `6f6c44745-bqvm7` running, verified from the Deployment spec. Live now equals the R2 overlay (rag-widget `main` = `3bdcfd6`, reviewed clear, pushed 23:16Z), so a future `apply -k` keeps these values.
- **Drain:** with MAX_MESSAGES=3 / 3Gi the 14 queued talks completed by 23:2xZ with 0 restarts; `kubectl top pod` after the drain: 66Mi, 3m CPU (idle). The 14-talk job: completed 14, failed 0 (TALKS_REFRESH §1.5). R3 (download semaphore) stays a routine row; R4 (watch counts restarts/OOMKilled) is the lead's one-line follow-up in usage-check.sh.
- **R3a deployed (owner's "deploy both" 23:55Z):** transcriptor `origin/main` = `a6d0833` (one slot pool bounds every yt-dlp run; `YTDLP_CONCURRENCY` default 2, unset in the manifest so the code default applies); image built by the builder from a git archive, pushed 23:57Z, pod `76f9c48c9d-scxqh` Running, "Service ready" 23:57:55Z; rollback tag `pre-dlsem` = the P2 image. Live cap still MAX_MESSAGES=3 / 3Gi; raising to 4 waits on a full-backlog `kubectl top` reading here (R3a).
