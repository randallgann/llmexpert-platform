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

## §1 Planner: facts, emulator vs adapter, plan (read-only at rag-widget `c3cbbbd`, worker `f1f775e`, chat-copilot `62c9466`; 2026-12-11 21:5xZ; no containers started, no GCP calls)

### 1.1 Facts: every cloud touch point

**rag-widget (api-service).** Four Pub/Sub clients and five Storage clients, all constructed with `projectId` from `config.gcp.projectId`
(`GCP_PROJECT_ID`, default `rag-widget`; `src/config/environment.ts:139-160`) and otherwise default credentials:

| Site | Client | Role | Names (env, default) |
|---|---|---|---|
| `src/services/messaging/pubSubService.ts:33-61,136` | PubSub | publishes video requests | `GCP_PUBSUB_TOPIC` (`video-processing-queue`) |
| `src/services/processing/videoProcStatusSubscriber.ts:91-98` | PubSub | pulls progress | `GCP_PUBSUB_STATUS_SUBSCRIPTION` (`video-processing-progress-sub`) |
| `src/services/transcription/transcriptMemoryService.ts:223-233,1213-1223` | PubSub + Storage | pulls results, downloads the `gs://bucket/path` the message names, posts to chat-copilot `import-content` | `GCP_PUBSUB_RESULTS_SUBSCRIPTION` (`video-processing-results-sub`) |
| `src/services/processing/documentPubSubHandler.ts:28-57` | PubSub | pulls upload jobs, publishes them | `UPLOAD_PROCESSING_SUBSCRIPTION`, `UPLOAD_PROCESSING_TOPIC` |
| `src/services/uploadService.ts:19-22,113-118` | Storage | writes uploads (`createWriteStream`, server side, no signed URLs) | `GCS_UPLOAD_BUCKET` (`rag-widget-uploads`) |
| `src/services/processing/documentProcessor.ts:15,262-270` | Storage | downloads uploads | same bucket |
| `src/services/content/contentSourceService.ts:77,600-601` | Storage | uploads bucket for widget content | same bucket |
| `src/services/transcription/transcriptCacheService.ts:73-79,139-141` | Storage | copies a finished transcript into the cache path | `TRANSCRIPT_CACHE_BUCKET` (`rag-widget-transcription-outputs`) |

Credentials: `GOOGLE_APPLICATION_CREDENTIALS` when set (`pubSubService.ts:39-46`), else application default; Secret Manager is consulted only
when `GCP_SECRET_MANAGER_ENABLED=true` **and** no credentials file (`environment.ts:156`). Unset both and nothing calls Secret Manager. No
`getSignedUrl` anywhere in `src/` (the signed-URL note in the deploy memory is about production bucket policy, not code).

**Worker (`cloud-vm-processor.py`, the Dockerfile entrypoint at `Dockerfile:41`).** Default-credential clients: `pubsub_v1.PublisherClient()`
at :996, :1068, :1897, :1910, `pubsub_v1.SubscriberClient()` at :1963, `storage.Client()` at :371, :1125. Env: `PROJECT_ID`,
`SUBSCRIPTION_ID`, `BUCKET_NAME` (results), `AUDIO_CHUNKS_BUCKET`, `PROGRESS_TOPIC_ID`, `RESULTS_TOPIC_ID` (:54-59; the k3s manifest feeds
them from `gcp-config`, `youtube-video-transcriptor.yml:36-71`). Startup refuses to run without `REPLICATE_API_TOKEN` (:1849, a presence
check only). **Captions-first** (:1419-1445): for `quality: standard` with `CAPTIONS_ENABLED` (default on, `captions.py:38-40`) it fetches
YouTube captions through yt-dlp, writes the transcript, uploads it to `BUCKET_NAME` and publishes progress and results, with no download, no
Replicate and no GPU. `k8s-processor.py` is the older GPU path and is not the image's entrypoint. `send-video-request.py:15` hard-codes a
key file; it is a dev tool, not part of the stack.

**chat-copilot.** Secret Manager runs only when `GCP:ProjectId` is non-empty (`webapi/Extensions/ConfigurationExtensions.cs:21-25`; the
cluster sets `GOOGLE_PROJECT_ID=rag-widget` and mounts `gcp-sa-key.json`, `chat-copilot-webapi.yml:34-40`). When it is empty or fails, the
code already falls back to other key sources (:28-31), and the OpenAI block has `APIKey` and `DirectKey` fields (`appsettings.json:439-443`)
that .NET configuration fills from `KernelMemory__Services__OpenAI__APIKey`. **So the "flag" the packet asks for exists: leave the project
id unset.** The service touches no Pub/Sub or GCS (grep: none). It needs Qdrant (`KernelMemory__Services__Qdrant__Endpoint`) and an OpenAI key
for `gpt-4o` and `text-embedding-ada-002`. Its own `docker/docker-compose.yaml` is Microsoft's upstream (RabbitMQ, Azure) and is not ours to
use. Requests 2 GiB, limit 4 GiB in the cluster (`chat-copilot-webapi.yml:153-157`).

**What exists for local runs.** `docker-compose.yml` already brings up frontend, api-service, postgres, chat-copilot-webapi (built from a
sibling checkout), qdrant, redis, the APISIX stack with its configure one-shot, mcp-shim and the nginx edge. It **mounts a real
service-account file by name** (`:45,66,103`) and passes `GCP_*` from `.env`; chat-copilot gets `GCP__SecretPath` (:114). There is no
worker service and no emulator. `docker-compose.local.yml` is only postgres, qdrant and redis. `scripts/setup-gcp-*.sh` create real cloud
resources. Seeds: `src/db/seeds/development.ts` and `scripts/seed-demo-channels.ts` (demo widgets); none creates a `/v1` API key.

**Auth.** There is no development bypass of Auth0 (grep for bypass/skip/mock auth in middlewares and config: none). The dashboard therefore
needs an Auth0 tenant. The `/v1` API does not: a key row plus a balance is enough, and `/v1/transcribe` → `get_status` → `query_collection`
is exactly the LEARN-01 and LEARN-02 path. **The smoke runs over `/v1`.**

**Emulators (library facts; the builder's first task is to prove them, §1.4 P1 step 1).** The official Pub/Sub emulator is in the
`google-cloud-cli` image (`gcloud beta emulators pubsub start`); the Node and Python Pub/Sub clients switch to it when
`PUBSUB_EMULATOR_HOST` is set and skip credentials. Topics and subscriptions do not exist until created (REST `PUT
/v1/projects/{p}/topics/{t}`, `PUT /v1/projects/{p}/subscriptions/{s}`), and dead-letter policies are not enforced. `fsouza/fake-gcs-server`
serves the JSON API over HTTP on :4443 (`-scheme http`); the Node client takes `STORAGE_EMULATOR_HOST` or `apiEndpoint`, the Python client
`STORAGE_EMULATOR_HOST`; resumable uploads need the server's `externalUrl` set to the address clients use (its `/_internal/config` endpoint
or `-external-url`); buckets are pre-created with `-data` seed directories or the API. Signed URLs are not validated, which does not matter
here (none are used).

### 1.2 Emulator vs adapter

| | **Emulators** (Pub/Sub emulator + fake-gcs-server, clients pointed by env) | **Adapter** (MessageBus / ObjectStore interfaces, Redis streams + filesystem, chosen by env) |
|---|---|---|
| Code touched | rag-widget: compose files, one init one-shot, one seed script, one smoke script; **zero** production call sites if the env variables are honoured (fallback: a 5-line client factory passing `apiEndpoint`). Worker: none (env only). chat-copilot: none (env only). | rag-widget: 4 Pub/Sub sites + 5 Storage sites behind two new interfaces, two implementations each, tests for both. Worker: 7 client sites, a Python bus and store, nack/redelivery re-implemented. chat-copilot: none. Two repos, ~15 call sites, two parallel code paths. |
| Fidelity to production | Same client libraries, same topic/subscription names, same ack/nack and redelivery, same `gs://` paths in results messages. Missing: dead-letter enforcement, IAM. | Different transport semantics unless rebuilt (ack deadlines, redelivery, ordering, the worker's nack-on-failure). A path production never runs, so the walkthrough would explain code the live site does not use. |
| What a reader must understand | Two extra containers and the idea of an emulator; everything else is the production code. | Two abstractions and their two implementations before seeing the real flow. |
| Risk | The env-variable claims above are unverified here; `externalUrl` for resumable uploads; the gcloud image is large (hundreds of MB) and Java-based. Mitigations: P1 step 1 probe; a slimmer community Pub/Sub emulator image is an allowed swap if the official one is too heavy. | Drift: every future Pub/Sub or GCS change must be made twice or the local stack silently breaks. |

**Decision: emulators.** It satisfies the packet's own rule ("replaced behind an interface, not forked; production code paths stay unchanged")
with the interface being the Google client libraries themselves. The adapter is kept only as the named fallback if P1 step 1 fails on
either library.

### 1.3 Decisions

- **D1 One command.** `docker compose up` at the rag-widget root is the no-cloud stack. The existing service-account mount and `GCP_*`
  cloud values move to a new override `docker-compose.gcp.yml` (`docker compose -f docker-compose.yml -f docker-compose.gcp.yml up`
  restores today's behaviour for anyone with a project). `docker-compose.local.yml` stays as is.
- **D2 New services:** `pubsub-emulator`, `gcs-emulator` (fake-gcs-server, `-scheme http -external-url http://gcs-emulator:4443`, seeded bucket
  directories for uploads, outputs, chunks), `stack-init` (one-shot, `curlimages/curl` like `apisix-configure`: creates the five topics and
  four subscriptions with the production names from `gcp-config.yaml`, waits for the emulators), `transcription-worker` (image
  `ghcr.io/randallgann/video-processing-service:<tag>` once the lead publishes it, with `build: ${WORKER_SRC}` as the documented
  alternative for a sibling checkout), and `chat-copilot-webapi` switched from a sibling build to `ghcr.io/randallgann/chat-copilot-webapi:<tag>`
  (option (a), pending the owner; `build:` stays as the fallback for the rig).
- **D3 Env.** api-service: `PUBSUB_EMULATOR_HOST=pubsub-emulator:8085`, `STORAGE_EMULATOR_HOST=http://gcs-emulator:4443`, `GCP_PROJECT_ID=local`,
  `GCP_SECRET_MANAGER_ENABLED=false`, no `GOOGLE_APPLICATION_CREDENTIALS`, production topic and bucket names. Worker: the same two emulator
  variables, `PROJECT_ID=local`, `REPLICATE_API_TOKEN=local-unused` (presence only; the captions path never calls Replicate),
  `DEFAULT_MODEL_TYPE=fast`, `CAPTIONS_ENABLED=true`, `MAX_MESSAGES=1`. chat-copilot: no `GOOGLE_PROJECT_ID`, no key mount,
  `KernelMemory__Services__OpenAI__APIKey=${OPENAI_API_KEY}` from the reader's `.env` (`.env.example` ships the variable empty). **The OpenAI key
  is the one external dependency** that stays: gpt-4o and ada-002 are what the chat service is configured for. A local model endpoint is out
  of scope for this packet.
- **D4 Seed.** `npm run seed:local` (new `src/scripts/seed-local.ts`, run by `stack-init` after migrations): one user `local@llmexpert.local`
  with the $5 signup credit, one `/v1` key with `query, read, ingest` scopes, printed **once** to the init container log and written to
  `.local-stack/api-key` (git-ignored). Idempotent: a second run prints the existing prefix and nothing else.
- **D5 Smoke.** `scripts/local-stack/smoke.sh`: reads the key file, `POST /v1/quote` for a short captioned video (a fixed id in the script, under
  five minutes, with uploaded captions), `POST /v1/transcribe` with the quote, polls `GET /v1/jobs/{id}` until completed (bound 10 minutes),
  `POST /v1/collections/{id}/query`, asserts `citations[0].start_seconds` is a number and `locator.url` contains `&t=`. Through the edge
  (`http://localhost:8080/v1`, so APISIX and forward-auth run as in production). Exit code is the bar.
- **D6 Plan B for YouTube.** If yt-dlp cannot reach YouTube from the reader's network, the smoke can run in **fixture mode**: `stack-init`
  seeds a prepared transcript JSON into the outputs bucket directory and the smoke publishes the matching results message to the emulator
  instead of transcribing. Same API path from there. This is a documented fallback, not the default bar.
- **D7 Production untouched.** Nothing under `kubernetes/` changes; `kubectl kustomize overlays/k3s` before and after is byte-identical.
  No `src/` change is expected; if P1 step 1 finds a client ignoring its env variable, the fix is a factory that passes `apiEndpoint` only
  when the variable is set, with its own unit test.
- **D8 Memory budget** for a 16 GB laptop: compose `mem_limit`s totalling under 9 GiB (chat-copilot 3 GiB, worker 1.5 GiB, api 1 GiB, qdrant
  1 GiB, postgres 512 MiB, redis 256 MiB, emulators 1 GiB, apisix+etcd+edge 512 MiB, frontend 128 MiB). The 15-minute target is checked
  from a cold pull on the lead's machine.

### 1.4 Plan

- **P1 (builder, rag-widget `feat/local-stack` off `origin/main`).** Step 1, before anything else: a throwaway probe (one Node script, one
  Python one-liner, against the two emulator containers) proving publish, pull, write and read work with the env variables alone; record
  the result in §2. Then D1-D5, D8, `.env.example`, `README.md` "Running it" rewritten around the one command, `.gitignore` for
  `.local-stack/`. The worker repo is touched only if the probe shows the Python client needs a code change (then `feat/local-stack` there too).
- **P2 (planner, llmexpert-platform).** `docs/learn/03-run-it-locally.md`: what starts, what each container is, the message flow mapped onto
  LEARN-01's diagram, what differs (emulators, no proxy chain, no Secret Manager, fixture mode), anchors at the P1 head.
- **P3 (reviewer).** Fresh clone, `GOOGLE_APPLICATION_CREDENTIALS` unset, `docker compose up`, `smoke.sh`, on the lead's machine, sequentially
  after any other heavy verify; then the cold read of 03.
- **Lead.** Publishes the two images on the owner's word (that is an outward publication: owner approval in chat first), merges, records
  here. Nothing deploys.

### 1.5 Bars (the packet's, made concrete)

Smoke exit 0 on a fresh clone with no GCP credentials; `docker compose up` to a ready API in under 15 minutes from a cold pull; jest
`--maxWorkers=2` 0 failed, lint 0 errors with no new warnings, tsc 0; `kubectl kustomize kubernetes/overlays/k3s` diff empty; gitleaks clean
on the branch; the seed prints the key once; `docker compose -f docker-compose.yml -f docker-compose.gcp.yml config` still renders the
cloud variant. Heavy verifies (jest, the compose stack, the smoke) one at a time across the rig, by the lead's slot.

### 1.6 Open points

1. **chat-copilot image** (the packet's blocker): assumed (a). If the owner picks (c), `docker compose up` still brings up ingest and search
   and the smoke stops after `get_status`; 03 says so. (b) changes nothing in this plan except the `build:` line becoming the default.
2. **The worker image.** Not private, but publishing it to GHCR is also an outward publication; same approval. Until then, readers clone the
   sibling repo and `build:`.
3. **The OpenAI key** stays a reader-supplied secret. If the owner wants a keyless demo later, Kernel Memory's OpenAI-compatible endpoint
   setting is the place to look; not in this packet.
4. **Emulator env support** is asserted from library documentation, not run here; P1 step 1 decides between D7's zero-change outcome and the
   small factory.

## §2 P1 step 1: the emulator probe (builder's result, recorded by the planner 2026-12-11 21:5xZ) and ruling R1

**Result.** Pub/Sub: Node `@google-cloud/pubsub` 4.11.0 and Python `google-cloud-pubsub` 2.38.0 publish, pull and ack against the emulator,
cross-language, with `PUBSUB_EMULATOR_HOST` alone (no credentials, empty `HOME`). GCS, Python `google-cloud-storage` 3.9.0: every operation
works with `STORAGE_EMULATOR_HOST` alone, including the worker's bare `storage.Client()` and resumable uploads, so **the worker repo is not
touched**. GCS, Node `@google-cloud/storage` 7.22.0: no single `STORAGE_EMULATOR_HOST` value works. Host only (`http://h:4443`): uploads
pass, `exists`/`download`/`copy` go to `/b/…` and 404. Host plus `/storage/v1`: reads pass, uploads 404 (`/storage/v1/upload/storage/v1/…`).
`new Storage({ apiEndpoint: 'http://h:4443' })` with the variable **unset**: all six operations pass with no credentials. With the variable
set as well, reads 404 again (the env variable overrides `apiEndpoint` for reads).

**Ruling R1 (planner; amends D3 and makes D7's factory the plan).**
- api-service does **not** set `STORAGE_EMULATOR_HOST`. It gets a new variable `GCS_API_ENDPOINT`, set only in compose
  (`http://gcs-emulator:4443`), unset everywhere else including production.
- One factory, `src/services/gcp/storageClient.ts` (or the nearest existing home), `createStorageClient(): Storage` returning
  `new Storage({ projectId, apiEndpoint })` when `GCS_API_ENDPOINT` is set and `new Storage({ projectId })` otherwise. The five call sites
  (`uploadService`, `documentProcessor`, `contentSourceService`, `transcriptCacheService`, `transcriptMemoryService`) call it; the bare
  `new Storage()` in `uploadService` gains the `projectId` the others already pass (same credentials path, no behaviour change in production).
- One unit test: with the variable set the options carry `apiEndpoint`, without it they do not, and `STORAGE_EMULATOR_HOST` is never read by
  api-service code.
- The worker keeps `STORAGE_EMULATOR_HOST` (D3 unchanged for it). `PUBSUB_EMULATOR_HOST` stays for both.
- Production unchanged: the variable is absent from every manifest, so the factory's second branch is the only one that runs there;
  `kubectl kustomize` stays byte-identical, as the §1.5 bar requires.
- The planner records this; the builder does not open a docs branch. Proceed.

### Rulings R2–R4 (planner, 2026-12-11 22:0xZ, on the builder's three findings)

**R2 Keys (amends D3 and §1.6.3).** `/v1/quote` and `/v1/transcribe` resolve the URL through the YouTube Data API
(`src/services/youtube/urlResolver.ts:252`, `config.youtube.apiKey` = `YOUTUBE_API_KEY`), so there are two external keys, not one.
Ruling: `OPENAI_API_KEY` is **required** (embeddings at import, answers at query); `YOUTUBE_API_KEY` is **optional**. Without it `smoke.sh`
runs **fixture mode** (D6) by default: `seed:local` also creates one collection, one video row and one job for a fixed video; the smoke
publishes the results message for the prepared transcript to the emulator and then polls and queries the same `/v1` path. With the key it
does the real transcribe. Fixture mode is announced on the first line of the smoke output so nobody mistakes it for the live path. The
fixture video must be under a Creative Commons licence (record its id and licence in §3 when chosen); its transcript is checked in as a
small JSON, not fetched. `.env.example` carries both variables with one line each saying which is required. A later packet may drop the Data
API dependency (yt-dlp or oEmbed for metadata); out of scope here, noted for LEARN-03.

**R3 `.dockerignore` (outside §1.4's list: approved).** The build stage's `COPY . .` would put a developer's `.env` and any key file into a
build-cache layer on a local compose build. Add `.dockerignore` with `.env*`, root-level `/*.json` except `/package.json`,
`/package-lock.json` and `/tsconfig*.json`, `node_modules`, `dist`, `.local-stack`, `.git`. Confirm `docker build` of the api-service image
still succeeds (a heavy verify, by the lead's slot) and that `public/` and `src/**` JSON the build needs are not under the root-level rule.
Production images are unaffected (the final stage copies only build output; webpack has no DefinePlugin reading `.env`).

**R4 Disk (lead's call, flagged).** The cold stack is 5–6 GB of images against 5.8 GB free. Two reductions the builder may take now: the
slimmer community Pub/Sub emulator image instead of the 1.7 GB `google-cloud-cli` (§1.2 allowed it), and building the chat-copilot image
once and tagging it rather than rebuilding per `up`. Whether to clear more disk or run the cold-pull bar elsewhere is the lead's decision;
the under-15-minutes bar is measured wherever the lead runs it.

## §3 P1 builder head `68321a2` (feat/local-stack, with the reviewer): judgement calls accepted (planner record, 2026-12-11 22:1xZ)

1. **OpenAI fail-fast lives in `stack-init`**, not in a compose `${VAR:?}` expansion, so `docker compose down` and `docker compose config` work
   without the key. Accepted: the failure still happens before any service does work, with a message naming the variable.
2. **Names are the code's unsuffixed defaults** (`environment.ts:142-146`, the worker's env), not the `-prod` names from `gcp-config.yaml`.
   Accepted; §1.3 D2 said "production names" and meant the code's defaults, which production overrides by suffix. LEARN-03 says so.
3. **A fifth subscription, `url-processing-requests-sub`**, for the URL-crawl topic that §1.1 missed (`scripts/setup-gcp-url-resources.sh`).
   Accepted; §1.1's table is short by that row.
4. **Fixture rows are created `queued`/`pending`**, not `processing`, because `staleVideoSweep` fails a `processing` row after 180 minutes
   (`staleVideoSweep.ts:120`). Accepted; the smoke's results message moves them forward as a real worker would.
5. **The frontend is behind compose profile `landing`.** Accepted: the smoke and the walkthrough need the API, not the marketing site, and it
   saves an image pull on a tight disk (R4). `docker compose --profile landing up` brings it back.
6. **The `.gitignore` line ignoring `.env.example` is removed**; it contradicted the `!.env.example` negation at :14 and would have hidden the
   file the reader needs. Accepted.

**Fixture video:** `f_uwKZIAeM0` (OxfordSparks, CC BY, 139 s); transcript checked in as JSON per R2.

## §4 P1 cleared (2026-12-11 22:14Z)

- Builder head rag-widget `feat/local-stack` @ `68321a2` (one commit off `origin/main` c3cbbbd, 22 named paths). Bar: tsc 0, eslint 0 errors /
  1100 warnings (= recorded bar), full jest `--maxWorkers=2` 2877 passed / 0 failed / 1 skipped suite, k3s kustomize render byte-identical,
  gitleaks clean on the range.
- Reviewer: no blocking finding (static read of every path; production storage defaults unchanged when `GCS_API_ENDPOINT` is absent; seed
  refuses production; generated key written 0600).
- **Not run yet, by design:** `docker compose up`, the API image build under `.dockerignore`, `stack-init`, `smoke.sh`. That is P3, run on the
  lead's machine with the owner present to export `OPENAI_API_KEY` (and optionally `YOUTUBE_API_KEY`) in the shell that starts compose, after
  the owner frees disk (cold stack 5–6 GB vs 5.6 GB free). The branch is **not merged** until P3 passes.
- P2 (LEARN-03 `docs/learn/03-run-it-locally.md`) starts now, anchored at `68321a2`.
