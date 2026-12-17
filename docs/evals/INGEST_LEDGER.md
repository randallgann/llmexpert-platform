# Ingest ledger (WORKFLOW_EVALS L3, ingest)

One row per ingest run, in the one-ledger shape of WORKFLOW_EVALS.md §1.2-1.3. The number that counts is **landed / selected**, with
every failure named (owner's D2, WORKFLOW_EVALS.md:91-92). From the weekly loop on, step 8's report writes the row
(TALKS_INGEST_AGENT.md:86); until then the lead does, from the packet record. Every figure cites the line it came from (platform `main`
at `0d16809` unless stated). A run below 0.9 landed/selected, or with an unnamed failure, opens a packet (WORKFLOW_EVALS.md:66-67).

Columns: **when** (UTC, the apply) · **run** · **selected** (talks in the job) · **landed** (completed) · **failed (by cause)** ·
**captions/whisper** (transcripts by path) · **$ vs cap** (quoted, credited back, net; the cap) · **GB vs cap** (proxy) ·
**wake→verified** (the owner's word to the verified result; these runs had no wake) · **note**.

## Backfill, 2026-12-17: LangChain Interrupt 2026 (TALKS_REFRESH batch 1)

| when | run | selected | landed | failed (by cause) | captions/whisper | $ vs cap | GB vs cap | wake→verified | note |
|---|---|---|---|---|---|---|---|---|---|
| 2026-12-17 20:03Z | langchain-interrupt apply 1 | 32 [a] | 0 (0.00) [b] | 32: yt-dlp "The page needs to be reloaded." on every video, through the Webshare proxy (pod yt-dlp 2026.08.19) [b] | 0 / 0 [b] | $7.09 quoted, $7.09 credited back, net $0 [a][b]; no $ cap for the batch [c] | est. 0.20-0.30 GB [a]; before 98.55 MB of 10 GB [a]; after: no reading [i] | word 20:03Z → failed job, same evening; time not recorded [b] | fix: TRANSCRIPTOR_YTDLP (python 3.12, yt-dlp 2026.12.12); metadata not run [b] |
| 2026-12-17 22:06Z | langchain-interrupt retry (R8 path A) | 32 [d] | 17 (0.53) [d] | 15: caption fetch failed (under 32 parallel downloads via the proxy) and then the Whisper fallback hit the disabled Replicate version [e]; caption-stage error text not kept (pod replaced) [e] | 17 / 0 [d] | $7.09 quoted, $3.41 credited back, net $3.68 [d]; no $ cap [c] | no estimate recorded; after: no reading [i] | word 22:05Z → partial job + metadata 22:40Z (`insert 32`) [d] | §1.5 first read the 15 as caption-less talks; WHISPER_PIN §2 corrects it [e]. Fixes: WHISPER_PIN P1 (pin) + P2 (caption retry, cross-model fallback) |
| 2026-12-17 22:41Z | R5 proof, one talk (`IIchUA5T3gs`, 628 s) | 1 [f] | 1 (1.00) [g] | 0 | 1 / 0 (manual English track) [g] | $0.11 [g] | not recorded | word 22:32Z (pin) → 22:41Z [f][g] | meant to prove the new Whisper pin; went via captions, so inconclusive for Whisper [g] |
| 2026-12-17 22:43Z | langchain-interrupt re-run of the remaining 14 | 14 [h] | **pending** [h] | pending; at 23:04Z all 14 at progress 0: the transcriptor pod OOM-killed in a loop (deno JS-challenge solvers × 14 parallel downloads over the 2 GiB limit; dmesg) [h] | pending | quote in the job log, to be recorded [h] | after: no reading [i] | word 22:05Z ("retry langchain" covers it) [h]; pod replaced 23:06Z with the P2 image [h] | the lead sends the final figures; this row is then completed |

Batch to date at 23:07Z (32 talks): 18 landed (17 in the retry, 1 in the proof: `IIchUA5T3gs` was one of the retry's 15 failures),
14 pending in the re-run (row 4), 0 lost. The lead's final figures for row 4 update this line.

Sources:
- [a] TALKS_REFRESH.md:151 (dry run 18:31Z: 32 talks, 693 min, billed 709 min, $7.09, wallet $17.54, proxy ≈0.20-0.30 GB, Webshare before 98.55 MB / 10 GB).
- [b] TALKS_REFRESH.md:152 (apply 20:03Z: completed 0, failed 32, credited $7.09 back, captions 0 / whisper 0; the yt-dlp error on every video).
- [c] No $ or GB cap was set for this batch: the dry run checked `sufficient_funds` only (TALKS_REFRESH.md:151). The weekly loop's
  standing caps (40 talks or 0.5 GB estimated a week; `--max-usd`) start with TALKS_INGEST_AGENT (TALKS_INGEST_AGENT.md:56-62).
- [d] TALKS_REFRESH.md:153 (retry 22:06Z: partial, completed 17, failed 15, credited $3.41 back, captions 17 / whisper 0; metadata 22:40Z).
- [e] WHISPER_PIN.md:99 (the 15 failures were caption fetches failing under load, then the retired Whisper version; the old pod's log is gone).
- [f] TALKS_REFRESH.md:154 and WHISPER_PIN.md:98 (owner's "apply whisper pin" 22:32Z, applied 22:39Z, R5 proof on `IIchUA5T3gs`).
- [g] WHISPER_PIN.md:99 (completed, $0.11, 10 segments, "captions 1, whisper 0").
- [h] The lead to the builder, 2026-12-17 23:07Z, not yet in a packet (to be recorded in TALKS_REFRESH §1.5): R8 delete of the 14 at
  22:42Z (`failed|14`, `DELETE 14`), apply 22:43Z, 14 talks accepted; at 23:04Z all 14 at progress 0 with the transcriptor pod
  OOM-killed in a loop; pod replaced 23:06Z with the P2 image; outcome pending.
- [i] The lead, same message: no Webshare "after" reading exists for any run today (the owner reads the dashboard).

## Watch state on 2026-12-17 (the independent check, OBSERVABILITY)

- The 8 h usage watch now reads transcription outcomes and transcriptor ERROR lines (B1, on `main` at `70e66a8`; OBSERVABILITY.md:117).
  Its 22:08Z run saw the 20:03Z job as `jobs failed=1 ... (videos_failed 32)` and the retry as `processing=1`, and showed the known limit:
  `Transcriptor: 0 error lines` because the pod had been replaced (docs/ops/USAGE_WATCH.md:382-383, 387).
- The daily x402 canary (B3, `scripts/ops/canary-transcribe.sh`, `0d783f4`) is approved at one run a day (owner's D1, Slack 22:08Z;
  OBSERVABILITY.md:118) and prints `canary: wallet not configured` until the owner funds the canary wallet; the last watch run still
  says `Canary: off` (USAGE_WATCH.md:384). No canary run has happened yet.
- Named phrases still to add to the watch (OBSERVABILITY R2): `captions_fetch_failed`, `whisper_version_disabled` (WHISPER_PIN P2).
  The OOM loop of row 4 would show in neither: a crash loop restarts the log window. The DB outcome read and the pod's restart count are
  what would catch it.
