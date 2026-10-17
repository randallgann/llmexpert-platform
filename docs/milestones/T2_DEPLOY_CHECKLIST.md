# T2 deploy checklist — rag-widget `release/t2` (transcript cache, dedupe, transcript endpoint, citations)

Prepared by intake-lead 2026-10-17. Phases P2–P4 are code-complete, reviewed and closed
(`T2_BASELINE.md` §19, §22, §24). Deploy **after** the transcriptor P1 image
(`T2_P1_DEPLOY_CHECKLIST.md`): rag-widget's cache rows record what the worker reports, so a P1 worker
must be live first. Nothing pushed, merged or deployed. Every step is the human's.

## BLOCKING precondition — bucket IAM (found during T2-P0)

`gs://rag-widget-transcription-outputs` grants `roles/storage.objectAdmin` to `allUsers`. T2 writes the
paid transcript cache there and serves `GET /v1/videos/{id}/transcript` from it. Remove the public
binding before step 1 and confirm the service account still writes:

```bash
gsutil iam ch -d allUsers:roles/storage.objectAdmin gs://rag-widget-transcription-outputs
gsutil iam get gs://rag-widget-transcription-outputs | grep -c allUsers        # expect 0
# the transcriptor (same gcp-secrets key as api-service) writes completions here; after the next
# completion: gsutil ls gs://rag-widget-transcription-outputs/ | tail -1
```

## What ships

One image: `api-service` from rag-widget `release/t2` = **`e85073b`** (fast-forward from `main` `0863726`,
8 commits: P2 `a1c9ae0`, P3 `1522511`, P4 `49e5167` + review artifacts). Lead's independent run at
`e85073b`: 1338 passed / 0 failed, lint 0 / 1168, `tsc` clean.

Migration: `017_transcript_cache.sql` (+ `.down.sql`, `init.sql` mirror, `validate-migration-017.sh`
42 PASS by builder and reviewer). Additive: creates `transcript_cache` (key `youtube_id, quality, language`,
`source`/`track_language` set at completion) and the FK from `videos.transcript_cache_id`. The previous
image keeps working against it.

Behaviour changes once live:
- Every completed video (dashboard or `/v1`) is copied to `transcript-cache/<ytId>/<quality>-<lang>.json`
  and gets a `transcript_cache` row.
- A new request for a video already cached (same tier/language, or a `standard` request when a Whisper
  transcript exists) is imported from the cache via a BullMQ `cache-import` job — no Pub/Sub, no
  transcriptor, no Replicate — and is **charged exactly as a fresh ingest** (plan decision). Concurrent
  requests for the same video wait on the in-flight row (`processing_stage = waiting_cache`).
- Ingest jobs forward `quality` and `language` to the worker (P1 honours them).
- Stale sweep: a video stuck `processing`/`waiting_cache` for 180 min is failed and refunded.
- `GET /v1/videos/{youtubeId}/transcript?collection_id=&format=json|text` (read scope, free).
- `/v1` answers carry `citations` (source_id, title, snippet, score, `locator.url`, and
  `locator.start_seconds` when the cache object can be read within 2 s).

Env (all defaulted, nothing to set): `TRANSCRIPT_CACHE_BUCKET` (= `rag-widget-transcription-outputs`),
`CACHE_IMPORT_ATTEMPTS` 3, `CACHE_IMPORT_BACKOFF_MS` 5000, `CACHE_IMPORT_CONCURRENCY` 2,
`CACHE_IMPORT_ENQUEUE_TIMEOUT_MS` 5000, `STALE_SWEEP_INTERVAL_MINUTES` 10, `STALE_VIDEO_TIMEOUT_MINUTES` 180,
`STALE_SWEEP_BATCH` 200. BullMQ uses the existing `REDIS_HOST`/`REDIS_PORT`.
No APISIX, ingress, ConfigMap or Qdrant change.

## Steps

```bash
export KUBECONFIG=~/.kube/llmexpert-k3s
cd /Users/rgann/source/llmexpert-platform/rag-widget
git checkout release/t2 && git log --oneline -1          # expect e85073b

# 1. Rollback tag of the running (T1) image on the node
ssh root@64.177.115.211 'k3s ctr -n k8s.io images tag llmexpert.local/api-service:latest llmexpert.local/api-service:pre-t2'

# 2. Build + push + restart
docker build --platform linux/amd64 -t llmexpert.local/api-service:latest .
scripts/production/k3s-push-image.sh llmexpert.local/api-service:latest api-service

# 3. Verify migration + startup
POD=$(kubectl -n rag-widget get pod -l app=api-service --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1].metadata.name}')
kubectl -n rag-widget logs "$POD" -c run-migrations | grep -E "017|complete"
PG=$(kubectl -n rag-widget get pod -l app=postgres -o jsonpath='{.items[0].metadata.name}')
kubectl -n rag-widget exec "$PG" -- psql -U postgres -d youtube_rag -c "SELECT version FROM schema_migrations ORDER BY 1 DESC LIMIT 1; \d transcript_cache" | head -30
kubectl -n rag-widget logs "$POD" -c api-service --tail=40 | grep -iE "cache-import|stale|redis|error"   # worker + sweep started, no errors
```

## Live checks (the plan's T2 verification + the phases' unverified items)

Use a fresh `/v1` key with write scope (dashboard mint, then revoke) and a second key for the dedupe
check. `$H` = `https://llmexpert.io/v1`.

1. **Fresh ingest writes the cache.** `POST /transcribe` one captioned video. When the job completes:
   `transcript_cache` row `status=completed`, `quality=standard`, `source=captions`, `track_language`
   set, `gcs_path` = canonical path; the object exists (`gsutil ls`); `videos.transcript_cache_id`,
   `transcript_source`, `language` stamped.
2. **Cache hit, two keys (plan verify).** With the second key, `POST /transcribe` the same video into
   its own collection. Expect 202; the job completes **in seconds**; transcriptor log shows **no**
   message for it; api-service log shows a `cache-import` job; both keys were charged the full price
   (two `ingest` debits). The second collection is queryable with citations from that video.
3. **In-flight dedupe.** Submit the same new (uncached) video from both keys within a few seconds.
   One row `processing`, the second video `processing_stage=waiting_cache`; after completion both
   videos complete, one transcriptor run, both charged.
4. **Whisper after standard.** `POST /transcribe` with `quality: whisper` for the video from check 1
   (its row is `standard`/`captions`). Expect a fresh transcription at the whisper price with
   `source=whisper`; then a second whisper request hits that row.
5. **Transcript endpoint.** `GET $H/videos/<ytId>/transcript?collection_id=<yours>` → 200 json
   (`language`, `track_language`, `transcript_source`, segments without the `Spoken Words:` prefix);
   `&format=text` → `[H:MM:SS] text` lines; with the other key's collection → 404; with a video
   completed before today → 404 whose `detail` says it predates the cache.
6. **Citations live.** `POST /collections/{id}/query` and `POST /query` on a channel: `citations` is
   non-empty with `source_id`, `title`, `snippet`, `score`, `locator.url`; `locator.start_seconds` present
   for cached videos. Record the real citation `link`/`sourceName` shape from the api-service debug line
   and whether `input_tokens` is non-zero — the builder could not verify either locally. Empty
   citations here is a P4 rework, not a deferral.
7. **Failure still refunds.** Age-gated `Tq92D6wQ1mg` (T1 check 7 recipe): job `failed`, full refund,
   cache row `failed`, no waiter stranded; a later request for it creates a new attempt (row reset).
8. **Stale sweep.** Set `STALE_VIDEO_TIMEOUT_MINUTES=1` temporarily is NOT required; instead confirm the
   sweep log line appears every 10 min with zero work, or, if a video is stuck from an earlier test,
   that it is failed and refunded. Revert nothing.
9. **Redis-down fallback.** Optional: `kubectl -n rag-widget scale deploy redis --replicas=0`, submit a
   cached video, expect a warning and a normal Pub/Sub transcription; scale Redis back to 1. Skip if
   you would rather not touch Redis in production; record "not run".
10. **Existing surface unchanged.** T1 checks 2, 4, 8, 10 still pass (quote, replay, 402, channels).
11. **Logs.** No stack traces; one-time Redis lazy-connect warning at first `/v1` call is known.

## Rollback

`scripts/production/k3s-push-image.sh llmexpert.local/api-service:pre-t2 api-service` after retagging
`pre-t2` → `latest` on the node. Schema can stay. If it must go: `017_transcript_cache.down.sql` by hand
(drops `transcript_cache` and the FK; `videos.transcript_cache_id` values are nulled by the next 017 up).

## After

Tell intake-lead the result per check and the deployed digest. The lead records it. Then merge
`release/t2` into rag-widget `main` and push, and merge `feat/t2-captions-worker` into the transcriptor's
`main` and push (human). Ops items left open: `transcript_cache` backfill for pre-017 videos; Replicate
balance alert in the Replicate dashboard.

## Result (2026-10-17)

Bucket IAM fixed by intake-lead first (0 public bindings). Deployed `e85073b` (17:27Z) then `2496ba8` (17:46Z, live rework: cache-hit stamp). Checks 1, 2, 3, 4 (per R5 refinement), 5, 7, 9, 10, 11 pass; 6 citations empty — chat-copilot persists none (out of scope, escalated); 8 sweep started but not exercised; 9b Redis-down not run. Full record `T2_BASELINE.md` §26.
