# 03. Run it locally, without a cloud account

*For a developer who has read [the tour](./00-tour.md) and [walkthrough 01](./01-url-to-answer.md). This is the same system as 01, on your
laptop: one `docker compose up`, a short YouTube video in, a timestamped answer out, and no Google Cloud project anywhere.* Anchors are
pinned at rag-widget [`68321a2`](https://github.com/randallgann/rag-widget/tree/68321a2b99104862fd8086889be20e141331ce31) (branch `feat/local-stack`, cleared by the reviewer on 2026-12-11), worker
[`f1f775e`](https://github.com/randallgann/video-processing-service/tree/f1f775e573c991c6d19d5b632aa1ee69e9180109) and chat-copilot `62c9466`
(private repo: path and line only).

> **Status.** The stack, its one-shots and the smoke were built and unit-tested, and the production manifests were shown byte-identical,
> but **the full compose run and the smoke have not yet been executed on the project's machine**: the disk was short of the 5 to 6 GB the
> images need and the owner's OpenAI key was pending. The reviewer's cold run (P3 of the packet) fills this in.
> **Verified on: _pending_** (the lead replaces this line with the date, the machine, the mode that ran, and the wall-clock time to a
> passing smoke).

```mermaid
%% Source: docs/learn/diagrams/03-run-it-locally.mmd
flowchart LR
    subgraph oneshots[one-shots, exit when done]
        INIT[stack-init<br/>refuses without OPENAI_API_KEY<br/>creates 5 topics + 5 subscriptions]
        SEED[local-seed<br/>account, $5 credit, one /v1 key<br/>fixture collection + job]
    end
    subgraph emu[in place of Google Cloud]
        PS[(pubsub-emulator<br/>:8681)]
        GCS[(gcs-emulator<br/>fake-gcs-server :4443<br/>3 seeded buckets)]
    end
    subgraph same[the production services, unchanged images]
        EDGE[edge nginx :8080] --> GW[apisix :9080]
        GW -->|forward-auth| API[api-service :3001]
        GW --> SHIM[mcp-shim :8090]
        API --> PG[(postgres)]
        API --> R[(redis)]
        API --> CC[chat-copilot :3080<br/>OPENAI_API_KEY from your shell]
        CC --> Q[(qdrant)]
        W[transcription-worker<br/>captions only, no Replicate]
    end
    INIT --> PS
    INIT -.-> GCS
    SEED --> PG
    API -->|publish request| PS
    PS -->|pull| W
    W -->|transcript JSON| GCS
    W -->|progress, results| PS
    PS -->|pull| API
    API -->|download gs:// path| GCS
    API -->|import-content| CC
    SMOKE[smoke.sh<br/>real: quote, transcribe<br/>fixture: publish the results message] --> EDGE
    SMOKE -.->|fixture mode| PS
```

## 1. What you need, and the one command

Docker with Compose, about 6 GB of disk for images, a 16 GB machine (the compose file caps every container; the limits add up to about
9 GB), and two keys that are yours to supply ([`.env.example`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/.env.example#L1-L7)):

- `OPENAI_API_KEY`, **required**. The chat service embeds every transcript chunk with `text-embedding-ada-002` and writes answers with
  `gpt-4o` (chat-copilot `webapi/appsettings.json:439-443`). There is no local-model path in this packet.
- `YOUTUBE_API_KEY`, **optional**. `/v1/quote` and `/v1/transcribe` look a URL up through the YouTube Data API
  ([`urlResolver.ts:252`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/services/youtube/urlResolver.ts#L252)). Without it, the smoke runs in **fixture mode** (§5).

```bash
git clone https://github.com/randallgann/rag-widget && cd rag-widget
export OPENAI_API_KEY=sk-...
export YOUTUBE_API_KEY=...        # optional
docker compose up -d --build
scripts/local-stack/smoke.sh
```

That is the whole procedure ([`README.md`, "Running it"](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/README.md#L75)). `docker compose down -v` removes everything, including the
seeded account. The marketing site is behind a profile (`docker compose --profile landing up`), because the walkthrough needs the API, not
the landing page, and the image pull is not free on a small disk.

## 2. What starts

Fifteen services in one file ([`docker-compose.yml`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml)), plus the marketing site behind its profile. Ten are the
production images or their local builds, unchanged; two stand in for Google Cloud; three run once and exit (`stack-init`, `local-seed`, and
`apisix-configure`, which was already a one-shot in walkthrough 02).

| Container | What it is | Where |
|---|---|---|
| `pubsub-emulator` | Google's Pub/Sub emulator (a community image, 768 MB limit) on :8681 | [line 24](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L24) |
| `gcs-emulator` | `fake-gcs-server` on :4443, in-memory, seeded from `scripts/local-stack/gcs-data/` where each folder is a bucket | [line 31](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L31) |
| `stack-init` | one-shot: refuses to start without the OpenAI key, waits for both emulators, creates the topics and subscriptions, checks the three buckets | [line 42](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L42), [`stack-init.sh`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/stack-init.sh) |
| `local-seed` | one-shot: the local account, its $5 signup credit, one `/v1` key, the fixture rows | [line 59](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L59), [`seed-local.ts`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/scripts/seed-local.ts) |
| `api-service` | the API and dashboard, as in production, pointed at the emulators by two variables | [line 83](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L83) |
| `transcription-worker` | the Python worker, captions only | [line 149](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L149) |
| `chat-copilot-webapi` | the chat service, your OpenAI key from the shell, no Secret Manager | [line 176](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L176) |
| `postgres`, `qdrant`, `redis` | the stores | lines 196–245 |
| `apisix-etcd`, `apisix`, `apisix-configure` (one-shot), `mcp-shim-svc`, `edge` | the gateway path from walkthrough 02, verbatim | lines 252–324 |
| `frontend` | the landing page, only with `--profile landing` | [line 328](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L328) |

Two images come from sibling checkouts today (`WORKER_SRC`, `CHAT_COPILOT_SRC`; [lines 148–179](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L148-L179)) or from
published images once the owner approves publishing them (`WORKER_IMAGE`, `CHAT_COPILOT_IMAGE`). The chat service's repo is private, so
until an image is published a reader without access gets ingest and search but no generated answers; the smoke stops at the job status.

## 3. How Google Cloud was replaced without changing the code

Walkthrough 01 had one cloud hop: the API publishes to Pub/Sub, the worker pulls, uploads the transcript to Cloud Storage, publishes
progress and a result, and the API downloads the `gs://` path the result names. All of that still happens here, against two containers.

**Pub/Sub.** Both client libraries switch to the emulator when `PUBSUB_EMULATOR_HOST` is set and stop looking for credentials. The compose
file sets it once for everyone ([`x-local-gcp`, line 14](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L14)). The emulator starts empty, so `stack-init` creates
the five topics and five subscriptions the code names, with the code's own defaults rather than production's `-prod` suffixes
([`stack-init.sh:43-47`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/stack-init.sh#L43-L47); the defaults are
[`environment.ts:142-146`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/config/environment.ts#L142-L146)). A `PUT` that answers 409 means "exists", so the one-shot is idempotent.
Dead-letter policies are not enforced by the emulator; nothing in the demo depends on them.

**Cloud Storage.** The Python client honours `STORAGE_EMULATOR_HOST`, so the worker is untouched ([line 155](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L155)).
The Node client does not: the builder's probe found that no value of that variable works for both uploads and reads against
`fake-gcs-server`, while an explicit `apiEndpoint` with the variable unset works for everything. So the API has a four-line factory,
[`createStorageClient`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/services/storage/storageClient.ts#L14-L28), that adds `apiEndpoint` only when `GCS_API_ENDPOINT` is set.
Compose sets it ([line 100](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L100)); no production manifest does, so production constructs the client exactly as before.
The five call sites use the factory ([`uploadService.ts`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/services/uploadService.ts#L20),
[`transcriptMemoryService.ts`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/services/transcription/transcriptMemoryService.ts#L224)), and a unit test pins both branches
([`storageClient.test.ts`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/tests/unit/services/storage/storageClient.test.ts#L11-L19)). Buckets are the seed directories under
[`gcs-data/`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/gcs-data/rag-widget-uploads/README.txt); `-external-url` and `-public-host` are set to the container's
name so resumable uploads come back to the right address ([lines 33–34](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L33-L34)).

**Secrets.** The API consults Secret Manager only when `GCP_SECRET_MANAGER_ENABLED=true`
([`environment.ts:156`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/config/environment.ts#L156)); compose leaves it off. The chat service fetches its keys from Secret Manager
only when `GCP:ProjectId` is set (chat-copilot `webapi/Extensions/ConfigurationExtensions.cs:21-25`); compose leaves it unset and passes
`KernelMemory__Services__OpenAI__APIKey` from your shell ([line 187](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L187)). The worker refuses to start without a
`REPLICATE_API_TOKEN`, but only checks that it is present (worker `cloud-vm-processor.py:1849`); compose gives it `local-unused`
([line 162](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.yml#L162)) because the captions path never calls Replicate.

**Why not an adapter.** The packet weighed a message-bus and object-store interface with Redis and filesystem implementations. It would have
touched about fifteen call sites in two repos and created a path production never runs, so the walkthroughs would be explaining code the live
site does not use. The emulators keep the Google client libraries as the interface. The comparison is
[`LEARN_LOCAL_STACK.md` §1.2](../milestones/LEARN_LOCAL_STACK.md).

## 4. What differs from production

| | Production (walkthrough 01) | Here |
|---|---|---|
| Transport | Pub/Sub, topics suffixed `-prod` | the emulator, unsuffixed names |
| Object store | three GCS buckets | `fake-gcs-server`, in memory, seeded from a folder |
| Transcription | captions first, then yt-dlp + Replicate Whisper through a residential proxy | captions only; a video without captions fails the job (and the smoke) |
| Secrets | k8s Secrets, Secret Manager | two variables in your shell |
| Keys | Auth0 login, keys from the dashboard | the seed's one key, printed once to `docker compose logs local-seed` and saved to `.local-stack/api-key` (git-ignored, [`.gitignore:121`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/.gitignore#L121)) |
| Gateway | APISIX behind ingress-nginx | the same APISIX behind the `edge` nginx on :8080 |
| Billing | real | the seed grants the $5 signup credit; the smoke's job is a $0 fixture or a real quote paid from that credit |
| Build context | CI image build | `COPY . .`, so a new [`.dockerignore`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/.dockerignore) keeps `.env*` and key files out of the layer |

Nothing under `kubernetes/` changed: `kubectl kustomize kubernetes/overlays/k3s` renders byte-identical before and after.

## 5. The smoke, in both modes

[`smoke.sh`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/smoke.sh) is the bar: exit 0 means a question was answered with a citation whose
`locator.start_seconds` is a number and whose `locator.url` carries `&t=` ([lines 108–114](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/smoke.sh#L108-L114)). It
talks to `http://localhost:8080/v1` with the seeded key ([lines 17–19](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/smoke.sh#L17-L19)), so APISIX, forward-auth,
the pre-gate and the debit all run as in walkthrough 02. The mode is announced on the first line ([line 25](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/smoke.sh#L25)).

**Real mode** (`YOUTUBE_API_KEY` set): `POST /v1/quote` for the fixed video, `POST /v1/transcribe` with the quote, poll `GET /v1/jobs/{id}`
up to ten minutes, `POST /v1/collections/{id}/query` ([lines 53–58](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/smoke.sh#L53-L58)). The worker pulls the
request, fetches the captions, writes the transcript to the outputs bucket and publishes the result; the API downloads it and imports it into
the chat service, which chunks and embeds it. That is walkthrough 01 end to end.

**Fixture mode** (no YouTube key): the seed has already created the collection, the job and the video row that `/v1/transcribe` would have
created, as `queued` and `pending` ([`seed-local.ts:105-140`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/scripts/seed-local.ts#L105-L140)); the stale-video sweep leaves a pending
row alone, where a `processing` one would be failed after 180 minutes. The smoke then publishes the worker's completion message for the
checked-in transcript to the results topic ([lines 60–91](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/smoke.sh#L60-L91)) and polls and queries exactly as in real
mode. From the API's point of view the two modes are identical after the message lands. The transcript is
[`f_uwKZIAeM0.json`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/gcs-data/rag-widget-transcription-outputs/fixtures/f_uwKZIAeM0.json): "What is Machine
Learning?" by OxfordSparks, 2 minutes 19 seconds, CC BY ([`FIXTURE.md`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/scripts/local-stack/FIXTURE.md)), in the worker's own output
shape, 60-second windows with `Spoken Words:` text and a `metadata.timestamp_start`.

The seed is idempotent ([`seed-local.ts:45-90`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/src/scripts/seed-local.ts#L45-L90)): a second run finds the account and the key and prints
only the key's masked prefix. It refuses to run with `NODE_ENV=production`.

## 6. Try it

1. Run the four commands in §1. `docker compose logs stack-init local-seed` should end with `stack-init: done` and the seed's one-time key
   line. If `stack-init` exits 1 naming `OPENAI_API_KEY`, export the key and `docker compose up -d` again.
2. `scripts/local-stack/smoke.sh`. First line: `smoke: REAL mode` or `smoke: FIXTURE mode`. Last line: `smoke: PASS`. In fixture mode this
   takes as long as the embedding and the answer; in real mode add the captions fetch and the worker's progress messages.
3. Watch the hop: `docker compose logs -f transcription-worker api-service` during a real run shows the request pulled, the captions
   stage, the upload and the result, then the API's download and import.
4. Ask again with the key: `curl -s -X POST http://localhost:8080/v1/collections/<id>/query -H "X-API-Key: $(cat .local-stack/api-key)"
   -H 'Content-Type: application/json' -d '{"query":"What is overfitting?"}'`. The collection id is in `.local-stack/fixture.json`.
5. Point an MCP client at `http://localhost:8080/mcp` with `Authorization: Bearer <that key>`: walkthrough 02's path, on your machine.
6. Switch back to the cloud variant if you have a project: `docker compose -f docker-compose.yml -f docker-compose.gcp.yml up`
   ([`docker-compose.gcp.yml`](https://github.com/randallgann/rag-widget/blob/68321a2b99104862fd8086889be20e141331ce31/docker-compose.gcp.yml#L1-L7)) turns the emulators off and restores the service-account mount.

## 7. What we would do differently

1. **Probe the client libraries before writing the plan.** The plan assumed both Google clients would follow their emulator variables; the
   Node storage client does not, and the builder's first-step probe was what caught it. The packet made the probe step one precisely
   because the claim was unverified; next time the probe comes before the decision table, not after it.
2. **Count the external keys from the code, not the architecture.** The plan named the OpenAI key as the one dependency. The URL resolver's
   YouTube Data API call was in the facts table's blind spot because it is not a cloud *service*, only a key. Fixture mode is the honest
   answer, and it is now the keyless default.
3. **Say what has not run.** This page ships before its own smoke has been executed here. The marker at the top is deliberate: a walkthrough
   that claims a working `docker compose up` it has not seen is the kind of document this project exists to replace.

To render this page with its diagram: `./diagram-viewer/serve.sh`, then `http://localhost:8000/diagram-viewer/?src=../docs/learn/03-run-it-locally.md`.
