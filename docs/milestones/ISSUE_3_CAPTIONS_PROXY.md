# Issue #3 — captions-first fails through the proxy pool; every standard ingest pays for Whisper

Packet `qitem-20261019000056-9187ef9800ea6c4a` (lead → planner, 2026-10-19 00:00Z). GitHub issue
randallgann/llmexpert-platform#3. Plan of record: `PROXY_CHAIN_PLAN.md` (implemented from, not re-planned).
Code repo: youtube-video-transcriptor; rag-widget only where §3 names the file. Hard stops per CLAUDE.local.md:
no push, no deploy, no proxy credentials / Tailscale keys / rotate links anywhere but a k8s Secret the owner creates.

## 1. Baseline (planner, 2026-10-19, transcriptor `main` @ `79143f9`, origin/main `79143f9`, clean tree)

| item | value |
|---|---|
| tests | `.venv/bin/python -m pytest -q` → **128 passed, 0 failed** (0.21 s; offline, fixtures under `tests/`) |
| compile | `py_compile` of `cloud-vm-processor.py captions.py ytdlp_opts.py yt-dlp-aduio-processor-v1.py` clean |
| lint | no linter in the repo or venv (no ruff/flake8/pylint; `requirements-dev.txt` has pytest only). Bar = pytest + py_compile |
| image | `Dockerfile.optimized` copies exactly `cloud-vm-processor.py, yt-dlp-aduio-processor-v1.py, ytdlp_opts.py, captions.py, transcribe-whisper-replicate.py, debug-replicate.py, monitor-progress.py` (`:27-33`) — a new module needs a COPY line |
| live config | `YTDLP_PROXY` from Secret `youtube-proxy` key `proxy-url` (optional), k3s overlay `kustomization.yaml:157-165`; `MAX_MESSAGES=10` (base `:74`); no NetworkPolicy selects the transcriptor (egress unrestricted) |
| bar | 128 + new passed, 0 failed; compile clean; COPY list updated if a module is added |

Code facts that shape the phase (read at `79143f9`):

- `ytdlp_opts.py:19-24` `RETRYABLE_MARKERS` (bot check, 403, 429, Too Many Requests); `:26-40` `proxy_for_attempt`
  (Webshare `-rotate` → `-<n>` pinning, `PROXY_START` random); `:44-77` `extract_with_bot_check_retry(ydl_opts, url,
  proxied, download, attempts)` — the only retry loop; `:92-120` `build_ydl_opts` reads `YTDLP_PROXY` and logs the
  host only (`proxy.split('@')[-1]`).
- Three call sites: the processor's metadata probe (`cloud-vm-processor.py:1241-1242`, in-process), captions
  (`captions.py:259-269`, in-process, `attempts=captions_attempts()` = 1), and the **audio download, which runs as a
  subprocess per video** (`cloud-vm-processor.py:207-216` → `yt-dlp-aduio-processor-v1.py:16-22`, env inherited).
  So "state in memory, per pod" (plan §Design) does not hold for the download leg: a cooldown learned in the
  child dies with it, and the parent never learns it. §3 P1 answers this (ruling R1).
- Concurrency: up to `MAX_MESSAGES` (10) videos in flight per pod; each may hold one proxy attempt at a time.

## 2. What the plan leaves open, and the recommendation

### 2.1 Confirm what the pool actually is (D0, owner, five minutes, no secret read)

The code and T2 call the Webshare pool "residential"; this packet and the issue call it "datacenter". Which it
is decides everything: a **datacenter** plan is expected to fail YouTube's caption endpoint (the plan's §Why),
and the cheapest fix is a plan change at Webshare, not hardware. The owner reads the plan type in the Webshare
dashboard (never from the `youtube-proxy` Secret). Record it in §4.

### 2.2 Egress options, with today's prices (web, 2026-10-19; vendor pages not read, confirm at checkout)

| option | hardware | monthly | risk | plan's verdict | planner's view |
|---|---|---|---|---|---|
| **A. Webshare static residential ("ISP") IPs**, dedicated | none | ~$2.10 / IP (dedicated, 20 for $42); shared from $6 / 20 IPs | shared IPs may already be burned; dedicated are clean | not in the plan (only VPN "dedicated residential" was mentioned, unverified) | **test first**: it is a plain `static` entry, needs no Tailscale, no phone, no carrier terms; 2 dedicated IPs ≈ $4–5/mo |
| **B. Mobile LTE phone** + Every Proxy over Tailscale | used Pixel 7a/8a ~$150–250 once | Visible $25 / Visible+ $35 (annual $275 / $375); iProxy $6–10 only if rotation is needed | carrier terms forbid proxies; 24/7 phone at home | **add** (after P0) | best IP trust, most moving parts; do it if A fails the test |
| **C. Home broadband IP** (Pi/laptop, tinyproxy on the tailnet) | existing box | ~$0 | household gets CAPTCHAs if flagged; 1–2 concurrent | **add** | second provider only if the owner already runs an always-on box |
| D. Webshare rotating residential (current? see D0) | none | existing per-GB | flagged in batches (T2) | keep as fallback | fallback entry in every chain |

Sources: [HostAdvice Webshare review](https://hostadvice.com/proxy-servers/webshare-review/), [Proxidize on Webshare pricing](https://proxidize.com/blog/webshare-pricing/), [iProxy on G2](https://www.g2.com/products/iproxy-online/reviews), [Android Authority Visible plans](https://cellphoneplans.androidauthority.com/CellPhones/Guides/visible-cell-phone-plans).

**Recommendation (D1):** P0 becomes a two-arm test, A before B. Buy the smallest Webshare static residential
package ($6 shared, or 1–2 dedicated IPs) and run the P0 script below from a laptop. If captions succeed, the
chain is `[static:webshare-static, webshare:pool]` with no Tailscale and no hardware, P2 is skipped, and P3 is
"create the Secret". If A fails, run arm B (free: the owner's own phone on cellular + Every Proxy + Tailscale) and
buy hardware only after it passes. C is optional either way.

**Monthly cost of the recommendation:** A alone ≈ $5–6/mo on top of the existing pool. B instead ≈ $35/mo +
≈ $200 once (+ $6–10/mo iProxy only if P4 happens).

**What it saves (D2, owner has the number):** every `standard` ingest today runs Whisper. The plan records
Replicate as "$0.006/sec" (**unverified**, `TRANSCRIPTION_API_PLAN.md:266`) and T2 estimated ~100
Whisper-fallback videos/day ≈ 120 GB/mo of audio. Savings/month = (standard videos/month) × (Whisper cost per
video) − proxy cost; the owner reads the Whisper cost per video from the Replicate invoice. The captions path also
removes the ~35 MB audio download per video (egress/proxy GB) and the Replicate credit-throttle risk
(`TRANSCRIPTION_API_PLAN.md:211`).

### 2.3 P0 script (owner, laptop, no code change) — the exact two requests `captions.py` makes

```
# 1. probe (metadata only) — mirrors build_probe_opts
yt-dlp --proxy "$P" --skip-download --no-warnings -J "https://www.youtube.com/watch?v=<captioned-id>" > /dev/null && echo probe-ok
# 2. the one caption track — mirrors build_ydl_opts(audio=False, lang='en')
yt-dlp --proxy "$P" --skip-download --write-subs --write-auto-subs --sub-format json3 --sub-langs en \
  --extractor-args "youtube:player_client=android,ios,tv" --remote-components ejs:github \
  -o '/tmp/p0/%(title)s.%(ext)s' "https://www.youtube.com/watch?v=<captioned-id>"
```

Run it for 10 captioned videos, then 3 in parallel (`xargs -P3`), within five minutes, through each candidate
proxy (`P` set in the shell only, never pasted anywhere). Pass = ≥ 9/10 json3 files written and no 429 / bot
check in the parallel run. Record per arm in §4: pass/fail, how many 429s, how many bot checks.

## 3. Phase split (against `PROXY_CHAIN_PLAN.md` §Phases)

| # | phase | repo | who | done when |
|---|---|---|---|---|
| P0 | two-arm feasibility (A static residential, then B phone) per §2.3; D0 plan-type check | none | owner | go/no-go per arm recorded in §4 |
| P1 | **ProxyChain** (`static` + `webshare`, cooldown, per-provider cap, back-compat) — §3.1 | youtube-video-transcriptor | builder | §3.2 tests; 128 + new passed; COPY line; reviewer cleared |
| P1b | one env line: `YTDLP_PROXY_CHAIN` from Secret `youtube-proxy` key `proxy-chain` (`optional: true`), next to `YTDLP_PROXY` | rag-widget `kubernetes/overlays/k3s/kustomization.yaml` | builder (same packet, second branch `feat/issue3-proxy-chain-env` off rag-widget main) | `kubectl kustomize` renders both env entries (builder runs kustomize offline; no apply) |
| P2 | tailnet reachability from the pod | host + overlay | owner | **only if arm B/C**: in-pod `curl -x <tailnet proxy> https://www.youtube.com` → 200 |
| P3 | Secret + live batch | ops | owner + lead | six captioned `standard` videos: ≥ 5 complete with `transcript_source=captions`, 0 Whisper on those; cooldown log lines name the provider only; a `whisper`-quality job still downloads audio through the chain |
| P4 | rotation hook (`rotate_url`) | youtube-video-transcriptor | builder | only if P3 shows the static IP flagged; plan §Phases P4 |

P1 starts now (it is independent of P0's outcome: whatever wins is a `static` entry). P1b ships with P1 so the
Secret key has somewhere to land.

### 3.1 P1 design (the plan's §Design, made concrete at `79143f9`)

New module `proxy_chain.py` (add to `Dockerfile.optimized` COPY). `ytdlp_opts.py` keeps its public surface:
`build_ydl_opts`, `build_probe_opts`, `extract_with_bot_check_retry(ydl_opts, url, proxied, download=True, attempts=None)`,
`RETRYABLE_MARKERS`, `proxy_for_attempt` (now the webshare provider's helper; its test stays).

- `ProxyProvider` (`name, max_concurrent, attempts, url_for(attempt) -> str, rotate() -> bool, report(outcome)`);
  `StaticProvider` (one URL, optional `rotate_url`, `rotate()` is a no-op in P1 — P4 fills it);
  `WebshareProvider` (`pool_size`, `url_for` = today's `proxy_for_attempt`).
- `ProxyChain.from_env()`: `YTDLP_PROXY_CHAIN` JSON (list, plan's shape; unknown `type` → error at startup, logged
  with the name only); unset → one `webshare` entry from `YTDLP_PROXY` + `YTDLP_PROXY_POOL_SIZE` with
  `attempts = YTDLP_BOT_CHECK_ATTEMPTS` (today's behaviour, byte-for-byte on the first attempt sequence); neither set
  → empty chain (unproxied, one attempt, cookies path unchanged).
- `extract_with_bot_check_retry` becomes: for each provider not in cooldown, acquire a slot, then up to
  `provider.attempts` attempts (each a fresh `YoutubeDL` with `opts['proxy'] = provider.url_for(attempt)`); a
  retryable failure → `report('throttled'|'bot_check')`, which puts the provider on cooldown
  (`YTDLP_PROXY_COOLDOWN_SECONDS`, default 300) and moves to the next provider; a non-retryable failure raises at
  once; success → `report('ok')`. `attempts` (the captions budget) caps the **total** attempts across the chain
  (ruling R2), so captions make one attempt on the first provider that is not cooling down. When every provider
  is cooling down, the chain still tries the first one once (never a silent "no proxy").
- **State across the subprocess boundary (ruling R1):** cooldown-until and in-use counts live in one JSON file
  `$TMPDIR/proxy-chain-state.json` under `fcntl.flock`, read/written by both the processor and the download
  child; slots are stamped with pid and acquired-at, and stale ones (dead pid, or older than
  `YTDLP_PROXY_SLOT_TTL_SECONDS`, default 1800) are reclaimed. One pod, one file. Redis only if replicas > 1 (plan).
- Logging: provider **name** and attempt number only; URLs, usernames and rotate links are never logged (keep
  the host-only line from `build_ydl_opts` for the chain's first provider).
- Untouched: `captions.py` (still passes `attempts=captions_attempts()`), the processor's probe and download call
  sites, the cookies fallback, `CAPTIONS_*`, chat-copilot, rag-widget beyond P1b.
- Docs: `CLAUDE.md` "Optional (with defaults)" gains `YTDLP_PROXY_CHAIN` (JSON, from the Secret; shape pointer to
  `PROXY_CHAIN_PLAN.md`), `YTDLP_PROXY_COOLDOWN_SECONDS`, `YTDLP_PROXY_SLOT_TTL_SECONDS`; one sentence that
  `YTDLP_PROXY` alone still works.

**Clarification (planner, 2026-10-19 00:12Z, builder's reading accepted):** a retryable failure spends the
provider's *own* attempts first; a provider goes on cooldown only when it exhausts them (so a `static` entry with
`attempts: 1` cools on its first failure, and the webshare entry still walks its pool as today). When the
chain-wide cap (`attempts`, the captions budget of 1) ends the call first, **no** provider is cooled: one captions
429 must not put today's only provider on cooldown and starve the audio download for 300 s. Tests 1, 2 and 6 read
with this semantics.

**Erratum (planner, 2026-10-19 00:16Z):** "when every provider is cooling down, the chain still tries the first one
once" is wrong for today's single-provider config: one job that exhausts the pool would leave every download in the
next 300 s with one attempt instead of `YTDLP_BOT_CHECK_ATTEMPTS`, and the 2026-10-17 batch's audio downloads (which
succeeded on retry) would have failed. Proposed **R8**: cooldown governs ordering and skipping only; the last-resort
call (no other provider available) runs that provider with its **full** `attempts` budget. The captions cap still
limits the call to one attempt in total. Builder flagged this at review (11e4b0b); the lead rules.

### 3.2 P1 tests (`tests/test_proxy_chain.py` + `tests/test_ytdlp_opts.py`, offline, `monkeypatch` + `tmp_path` for `TMPDIR`)

1. ordering: two static providers, first fails with a 429 → second is used; `report` outcomes recorded.
2. cooldown skip: after a bot check on provider 1, the next call starts on provider 2 without touching 1 until
   the cooldown passes (monkeypatch `time`).
3. concurrency cap: `max_concurrent=1` held by a live pid → second caller goes to the next provider; a slot
   with a dead pid is reclaimed.
4. pinning: within one attempt the same URL is used for the `YoutubeDL` construction (fake `YoutubeDL` records
   `opts['proxy']`); webshare attempts walk `-1..-N` as today (`test_proxy_for_attempt_pins_and_walks_the_pool` unchanged).
5. back-compat: `YTDLP_PROXY` + pool size + `YTDLP_BOT_CHECK_ATTEMPTS=3` → three attempts, same URLs as
   `79143f9`; existing `test_subtitle_429_uses_the_full_proxy_retry_budget` and the hotfix's attempts tests pass unchanged.
6. captions budget: `attempts=1` → exactly one attempt in total even with two providers; with provider 1 cooling
   down, that one attempt lands on provider 2.
7. state file: two chain instances (simulating parent and child) share cooldown through the file; corrupt or
   missing file → fresh state, no raise.
8. config: bad JSON / unknown type → `ProxyChain.from_env` raises `ValueError` naming the entry's `name` only;
   a URL never appears in the message (assert).
9. `test_downloader_uses_the_shared_module` still passes (the child keeps importing `ytdlp_opts`).

### 3.3 Done criteria (P1 + P1b)

- transcriptor: pytest 0 failed, 128 + new passed; py_compile clean; `Dockerfile.optimized` COPY has `proxy_chain.py`;
  branch `feat/issue3-proxy-chain` off `main` @ `79143f9`; never pushed.
- rag-widget: one env entry added in the k3s overlay next to `YTDLP_PROXY` (optional Secret key `proxy-chain`);
  `kubectl kustomize kubernetes/overlays/k3s` renders; branch `feat/issue3-proxy-chain-env` off rag-widget `main`;
  nothing applied.
- Handoff states what was not verified: no live YouTube call, no real proxy, the subprocess state sharing is
  exercised by test 7 only.

### 3.4 Deploy and live checks (lead, after P0 picks a provider and the owner creates the Secret)

Image `llmexpert.local/youtube-video-transcriptor:latest` from the branch head (tag the running one
`pre-issue3`), `k3s-push-image.sh`; `kubectl apply -k kubernetes/overlays/k3s` after the owner adds key
`proxy-chain` to Secret `youtube-proxy` (planner never sees it). Then P3's batch: six captioned `standard`
videos via keyed `/v1/transcribe`; expect ≥ 5 `transcript_source=captions`, `credited_usd` per the standard
price, pod log "captions ok via <name>" and no "falling back to Whisper" on those; a `whisper`-quality job
still completes; the `/v1/videos/{id}/transcript` cache row says `source=captions`. Rollback: re-push `pre-issue3`
and remove the Secret key (the chain falls back to `YTDLP_PROXY`).

## 4. Owner decisions and rulings

Owner (the lead carries them): **D0** Webshare plan type; **D1** arm A (static residential) first, then B
(phone), C optional — recommendation above; **D2** Whisper cost per video from the invoice (sets the savings
number); **D3** go/no-go per arm after §2.3.

Lead rulings: **R1** file-backed chain state under flock (the plan said in-memory; the subprocess boundary
makes that wrong for the download leg); **R2** `attempts` caps total attempts across the chain (captions = one
attempt on the first available provider); **R3** P1b in the same builder packet, second branch, rag-widget overlay
only; **R4** P1 starts before P0 finishes; **R5** the metadata probe goes through the chain like the other two
call sites (same function; no separate budget); **R6** cooldown default 300 s, slot TTL 1800 s; **R7** P2 is
skipped when arm A wins.

Planner did not verify: anything live; vendor prices beyond the review sites linked; that pods on the k3s host
can reach a tailnet address (P2's own check); the Webshare plan type (D0).

## 5. Lead rulings and clearance (2026-10-19 00:10Z)

R1–R7 accepted as recommended (file-backed flock'd state under `TMPDIR`; `attempts` caps the chain; P1b in the
same packet on a second rag-widget branch, overlay only; P1 starts now; the probe goes through the chain;
300 s cooldown / 1800 s slot TTL; P2 skipped if arm A wins). **P1 + P1b cleared for the builder.** The rag-widget
branch is a normal branch off `main` (`9669699`); the builder may switch the shared rag-widget tree, the lead
will not. Owner decisions D0–D3 are carried to the owner in chat; P0 runs on the owner's laptop and nothing
live changes until D3. Lead's note: the P0 script must be run with the proxy URL in a shell variable only, and
the live batch in §3.4 is a lead action on the owner's "deploy" after the Secret exists.

**R8 (lead, 2026-10-19 00:15Z, rework before clearance):** cooldown governs provider ordering and skipping
only. When no other provider is available, the last-resort call runs that provider with its full attempts
budget (the captions `attempts=1` cap still limits the call to one). Back-compat for the single-webshare
config is then exact: an audio download after another job's exhaustion still gets its 10 attempts, as on
2026-10-17 when those downloads succeeded on retry. Test required: single provider, cooled, download call →
full budget. Builder flags (2) success clears cooldown and (3) bad chain JSON fails at job time: accepted for
P1; (3) noted as a later startup-validation item.

**R9 (lead, 00:17Z, reviewer finding, rework):** the per-provider concurrency cap is never bypassed; the
last-resort path (R8) bypasses cooldown only. When every provider is at capacity, the call waits a bounded time
for a slot (default 60 s, polling the state file every 2 s, overridable by env), then raises a retryable
capacity error so the job is NACKed/redelivered like any other retryable failure. Test: `max_concurrent=1`
with a live held slot → no second slot, waits, then capacity error.

**R10 (lead, 00:17Z, reviewer finding, rework):** no proxy credential may reach a log line, a diagnostic, an
exception message or a test fixture output. Redact the userinfo of every proxy URL (`scheme://user:pass@host`
→ `scheme://***@host`) before it is logged, including yt-dlp `DownloadError` text, which can echo the
proxy URL. Test with a synthetic credential-bearing URL: the redacted form appears, the secret never does.

**R10a (lead, 00:21Z, reviewer boundary finding, rework):** redaction must cover every non-empty configured
credential fragment, with no minimum length. Over-redaction of short fragments in diagnostics is accepted;
leaking a short password is not. Test: `http://abc:xyz@host:8080` → neither `abc` nor `xyz` appears in the
retry diagnostic, a raised error, or the yt-dlp logger output.

**P3 note (planner, 00:20Z):** the transcriptor pulls `MAX_MESSAGES=10` per pod. If the chain's `max_concurrent`
values sum below 10, surplus jobs wait 60 s, NACK and redeliver (churn, not loss). When the Secret is shaped
in P3: size the caps to sum ≥ 10, or lower `MAX_MESSAGES` in the overlay to match.

## 6. P1 + P1b closed (lead, 2026-10-19 00:23Z)

transcriptor `feat/issue3-proxy-chain` @ `0965992` (four commits on `main` `79143f9`: P1 `11e4b0b`, R8 `d5b05b2`,
R9+R10 `e6dea30`, R10a `0965992`; `proxy_chain.py`, `ytdlp_opts.py`, tests, one `Dockerfile.optimized` COPY line).
rag-widget `feat/issue3-proxy-chain-env` @ `0c4383b` (k3s overlay only, +11 lines: `YTDLP_PROXY_CHAIN` from the
optional `proxy-chain` key of Secret `youtube-proxy`). Reviewer: 174 passed / 0 failed / 0 skipped in a detached
worktree, three reviewer repros pass (cap never exceeded, long and short credentials absent from output), compile
clean, R8–R10a diffs inspected; nonblocking CRLF on the added COPY line. Lead's independent run (throwaway
worktree, scratch venv with yt-dlp): 174 passed / 0 failed; compile clean; no short credential in verbose test
output; overlay render shows exactly the one entry. Three reworks in this phase, all from review (R8 planner-found,
R9/R10 and R10a reviewer-found). **Closed.** Not verified by anyone: a real proxy or YouTube call, multi-process
capacity waiting under load. Next: owner D0–D3 (§4), then P3 (Secret + six-video live batch) on the owner's "deploy".
Both branches unmerged/unpushed.

## 7. Parked (owner, 2026-10-19 00:35Z)

Owner: "park #3, merge the branches, go to #13" — the pipeline works; this is a cost item whose value depends on
D2 and on volume. Branches merged as inert back-compat code (no `proxy-chain` Secret key → chain = the existing
single pool, behaviour unchanged): transcriptor `main` `79143f9` → `adb09d4`, rag-widget `main` `9669699` →
`0c4383b`, both fast-forward by refspec, branches pushed. Not deployed (no image rebuilt; P3 not run). To resume:
answer D0–D3 (§2/§4), create the Secret key, then P3 (§3.4). GitHub #3 stays open, labelled parked.
