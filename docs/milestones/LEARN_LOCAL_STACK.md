# Local stack without Google Cloud (direction §5 weeks 3–4)

**Owner's word (2026-12-11 21:42Z):** "go both". Direction §6 decision 2: "run it locally" is part of the learning platform.

## Why

"Read, run, learn" is only true if a reader can run it. Today the API, the worker and the chat service meet through Google Cloud Pub/Sub and
Cloud Storage, and the chat service pulls keys from Secret Manager, so a reader needs a GCP project with billing to see a question answered.
The goal is one command on a laptop: Postgres, Qdrant, Redis, the API + dashboard, the worker, the chat service, and a seeded sample
collection, with no cloud account.

## Outcome

1. `docker compose up` (file in rag-widget, `compose/` or repo root; planner decides) brings up every service and a reader can add one short
   YouTube URL, watch it transcribe, and ask a question that returns a timestamped citation. Target: under 15 minutes on a 16 GB laptop
   including image pulls; the Whisper step may use captions-first so no GPU or Replicate key is needed for the demo video.
2. **Pub/Sub and GCS replaced behind an interface, not forked.** Either the official Pub/Sub emulator + a GCS emulator (fake-gcs-server)
   with the existing clients pointed at them, or a small adapter (Redis streams / filesystem) selected by env. The planner compares both on:
   code touched in three repos, fidelity to production, and how much a reader has to understand. Production code paths stay unchanged.
3. **Secrets:** the compose file carries dev-only placeholders; the chat service reads OpenAI (or a local model endpoint, if cheap to support)
   from env instead of Secret Manager when a flag is set. No real keys anywhere.
4. **Docs:** `docs/learn/03-run-it-locally.md` in llmexpert-platform: what starts, what each container is, how the message flow maps to the
   production one from LEARN-01, and what differs.

## The blocker to settle first

The chat service (`chat-copilot`, .NET, Semantic Kernel) is **private** by the owner's decision. A reader cannot build it from source. Three ways
out, owner's call: (a) publish a container image of it (GHCR, built by the lead on the owner's word) that compose pulls; (b) make the repo
public after the same scrub the others got; (c) the local stack ships without the chat service (ingest and search work, no generated
answers). The lead has asked the owner; the planner's facts phase proceeds meanwhile and assumes (a) unless told otherwise.

## Facts first (read-only)

rag-widget `origin/main` @ c3cbbbd: `src/services/messaging/pubSubService.ts`, `processing/documentPubSubHandler.ts`,
`processing/videoProcStatusSubscriber.ts`, `transcription/transcriptCacheService.ts` (GCS), the existing `docker-compose*.yml` and
`scripts/` for local dev, `kubernetes/overlays/k3s` for the real topology and env. `video-processing-service` @ f1f775e:
`k8s-processor.py`, `cloud-vm-processor.py`, `send-video-request.py`. chat-copilot `main` @ 62c9466: `webapi/Extensions/
GoogleCloudSecretManagerExtensions.cs`, Qdrant and Kernel Memory config, `webapi/appsettings*.json`. The host rule: 16 GB Mac, one heavy
verify at a time.

## Bars

Fresh clone → `docker compose up` → the scripted smoke (add URL, poll status, ask, assert a citation with `start_seconds`) passes on the
lead's machine with no GCP credentials present (`GOOGLE_APPLICATION_CREDENTIALS` unset); rag-widget jest/lint/tsc at the recorded bar
(`--maxWorkers=2`); production manifests unchanged (`kubectl kustomize` diff empty); no secrets committed; the reviewer runs the smoke
cold on the same machine, sequentially (one heavy verify at a time).

## Flow

Planner: facts, the emulator-vs-adapter comparison, the plan, as §1 here. Builder: branches `feat/local-stack` in rag-widget (and the worker
repo if touched) off `origin/main`. Reviewer: cold run. Lead: merges on clearance; nothing deploys to production.
