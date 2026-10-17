# T2-P1 deploy checklist — transcriptor: captions-first worker

Prepared by intake-lead 2026-10-17. P1 is code-complete, reviewed and closed (`T2_BASELINE.md` §16).
Nothing pushed, merged or deployed. Every step is the human's.

## What ships

One image: `youtube-video-transcriptor` from branch `feat/t2-captions-worker`, code head `8f56f05`,
final head **`4342ebf`** (review artifacts only on top). Independent lead run at `8f56f05`:
67 pytest passed, all four modules compile, `Dockerfile.optimized` copies `ytdlp_opts.py` and `captions.py`.

Backward compatible: the request fields `quality`/`language` are optional (absent = `standard`/`en`,
which is what today's rag-widget sends), and the completion's new fields are added only when known, so
the current api-service ignores them. **Product change visible immediately:** every `standard` video,
dashboard or `/v1`, tries the YouTube caption track first and only falls back to Whisper when there is
none. Whisper-tier ingests still always use Whisper. Videos over `MAX_VIDEO_DURATION_SECONDS`
(default 14400 s) now fail fast before any download or Replicate spend.

No rag-widget, migration, APISIX, ingress or ConfigMap change. New optional env on the deployment:
`MAX_VIDEO_DURATION_SECONDS` (default 14400 compiled in). Nothing to set for this deploy.

## Steps

```bash
export KUBECONFIG=~/.kube/llmexpert-k3s
cd /Users/rgann/source/llmexpert-platform/youtube-video-transcriptor
git checkout feat/t2-captions-worker && git log --oneline -1      # expect 4342ebf

# 1. Keep a rollback tag of the running image on the node (tag today: :optimized)
ssh root@64.177.115.211 'k3s ctr -n k8s.io images tag llmexpert.local/youtube-video-transcriptor:optimized llmexpert.local/youtube-video-transcriptor:pre-t2p1'

# 2. Build (amd64) and push + restart
docker build --platform linux/amd64 -f Dockerfile.optimized -t llmexpert.local/youtube-video-transcriptor:optimized .
../rag-widget/scripts/production/k3s-push-image.sh llmexpert.local/youtube-video-transcriptor:optimized youtube-video-transcriptor

# 3. This is the LAST rollout that needs the old-pod workaround: the previous image has no SIGTERM
#    handler, so the Terminating pod keeps pulling Pub/Sub for up to 300 s. Force-delete it:
kubectl -n rag-widget get pods -l app=youtube-video-transcriptor
kubectl -n rag-widget delete pod <old pod> --grace-period=0 --force

# 4. Verify
POD=$(kubectl -n rag-widget get pod -l app=youtube-video-transcriptor --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1].metadata.name}')
kubectl -n rag-widget logs "$POD" --tail=30        # startup, subscription, no tracebacks
```

## Live checks (the plan's T2 verification, P1 part)

rag-widget does not yet store `transcript_source` (P2), so read it from the worker log and the
completion message. Submit videos from the dashboard (any channel) or with a `/v1` key.

1. **Captioned video → captions path.** Submit a video that has a caption track (most talks and
   product videos). Worker log shows the caption fetch, `transcript_source=captions` on the completion,
   **no** audio-chunk uploads to `rag-widget-audio-chunks` and no Replicate prediction for it. The
   video still completes in rag-widget and is queryable (the F4 segment shape is what the importer
   expects).
2. **Uncaptioned video → Whisper fallback.** Submit a video with no captions (e.g. a short silent or
   music-only clip from a small channel). Log shows "no captions, falling back to Whisper", audio
   chunks appear, completion says `transcript_source=whisper`. Video completes.
3. **Whisper tier always Whisper.** Only testable from `/v1` after P2 forwards `quality`; skip now,
   record "deferred to the release/t2 checks".
4. **Duration cap.** Submit a video longer than 4 h (any long livestream VOD). Completion is `failed`
   with "over the 14400s limit", nothing downloaded, message acked (no redelivery in the log).
5. **SIGTERM drain.** With one job mid-flight, `kubectl rollout restart deployment/youtube-video-transcriptor`.
   Old pod log: SIGTERM received, readiness false, in-flight job finishes and acks, then exits well
   before 300 s; the new pod does not re-process that video; the old pod is gone without a force-delete.
6. **Proxy + cookies on the caption path.** In the log for check 1, the caption fetch went through the
   same proxy/cookie options as downloads (no "Sign in to confirm" on the caption fetch for a normal
   video). If a PO-token warning appears for the android client on captions, record it; it is the
   known-unverified item from the builder, not a gate unless captions fail.
7. **Metrics / throttle.** `curl $POD:9090/metrics` (port-forward) shows `replicate_throttled_total`
   (0 is fine). Owner sets a balance alert in the Replicate dashboard (<$20) — the rig cannot.

## Rollback

`../rag-widget/scripts/production/k3s-push-image.sh llmexpert.local/youtube-video-transcriptor:pre-t2p1 youtube-video-transcriptor`
(retag `pre-t2p1` → `optimized` on the node first, or push the pre-t2p1 tag and edit the deployment
image). No schema involved. Force-delete the Terminating pod again when rolling back onto the old image.

## After

Tell intake-lead the result per check and the deployed digest. The lead records it in `T2_BASELINE.md`
and the plan. Merge `feat/t2-captions-worker` into the transcriptor's `main` and push when the checks
pass (human; the rig does not push).

## Result (2026-10-17)

Deployed by intake-lead on the owner's instruction, three times: `4342ebf` (16:49Z), `221a2c0` (17:28Z, live rework 1), `8b13298` (17:37Z, live rework 2; final). Checks: 1 captions path **fail on this proxy pool** (429/bot check on all 10 attempts; residential IP works) — ops item; 2 Whisper fallback pass; 3 whisper tier pass (via release/t2); 4 cap not reachable from `/v1`, dashboard not run; 5 SIGTERM drain pass; 6 proxy on caption path pass; 7 no `/metrics` server (log-only). Full record `T2_BASELINE.md` §26.
