# LANGCHAIN_SERVICE_PLAN — LangChain as a first-class RAG service beside chat-copilot

Owner (Slack 2026-12-17 22:41Z): "explore the possibility of adding langchain as a service … how a service like langchain would fit in a
project like this, what advantage/disadvantages would it bring if we were using a project like langchain instead of the semantic kernel
… its own kubernetes container … a first class service along side chat-copilot. what could we learn about RAG architectures if we added
langchain, we would run comparisions between the two and present useful findins to the community".

This is an exploration plan, not a build packet. Direction: teach, don't sell (`README.md:6`, `docs/LEARNING_PLATFORM_DIRECTION.md:3-5`);
the findings become walkthrough 07 and shorts.

## §1 Plan (planner, 2026-12-17, read-only; anchors at rag-widget `origin/main` d1dc33b, chat-copilot `origin/main` b615678)

### 1.1 Where the seam is today

The RAG engine is already behind one narrow seam in api-service, which is what makes a second engine cheap to try:

- **Query.** `v1QueryService.query` (`src/services/v1/v1QueryService.ts:202-247`) never touches Qdrant or an LLM; it calls
  `widgetService.createChannelSession` and `widgetService.executeQuery`. Those make two HTTP calls to chat-copilot at
  `KERNEL_API_URL` (`src/config/environment.ts:133`; cluster `http://chat-copilot-webapi:3080`): `POST /chats {title, contextId}`
  (`widgetService.ts:187-198`) and `POST /chats/{chatId}/messages {input, contextId, variables[messageType, systemPrompt, contentIds?]}`
  (`:268-280`). The answer is read from the response (`:441-454`), token usage from the `tokenUsage` variable (`:457-470`), and the
  citations from a third call, `GET /chats/{chatId}/messages?skip=0&count=3`, picking the assistant message's `citations`
  (`:479-570`). `/v1` then maps citations by the document-id regex and the import header (`v1QueryService.ts:57-95, 412-470`).
  Every caller (dashboard chat, widget, `/v1`, MCP, public Talks search, the eval runner) goes through `executeQuery`.
- **Ingest.** `transcriptMemoryService.importToChatCopilot` → `POST /api/memory/import-content` (`transcriptMemoryService.ts:1330-1343`)
  with `{userId, channelId (= contextId), contentId, contentTitle, contentUrl, sourceType, segments[{text,startTime,endTime}]}`. Chat-copilot
  writes each segment as document `content_{contentId}_{NNN}` with the header `Content:/URL:/Type:/Segment:` and tags `content_id,
  content_title, content_url, content_type, start_time, end_time, user_id, channel_id, …` (`TranscriptImportController.cs:275-334`).
- **The vectors.** Kernel Memory 0.98 on Qdrant: one unnamed 1536-d cosine vector per point (`QdrantCollectionManager.cs:24, 294-300`),
  embeddings `text-embedding-ada-002`, answers `gpt-4o` (`appsettings.json:439-447`; no overlay overrides a model). Collections
  `cc-{userId}-{contextId}-default` from the resolver (`QdrantCollectionName.cs:89-120`). A point is `{id "d=<doc>//p=<n>", vector,
  payload{text, file, url, …}, tags ["content_id:<id>", "__document_id:<doc>", …]}` (`MetadataAuditAggregator.cs:45-90`;
  `SK_QDRANT_DATA_FLOW.md:55-80`). Retrieval filters ORed `content_id` tags, `minRelevance 0.3` (`KernelMemoryRetriever.cs:254-285`,
  `ContentIdFilter.cs:23-32, 108`). Partition size is Kernel Memory's default (no `TextPartitioning` in appsettings); segments arrive
  unchunked from rag-widget (`transcriptMemoryService` does not import `chunker.ts`).
- **LangChain's Qdrant store cannot read those points as-is.** `langchain-qdrant`'s `QdrantVectorStore.from_existing_collection` takes
  `content_payload_key`, `metadata_payload_key` and `vector_name` (reference.langchain.com, read 2026-12-17), but it expects the text
  as a plain payload string and the metadata as one dict under one key; Kernel Memory keeps the text inside a JSON `payload` and the
  metadata as `key:value` strings in a `tags` array. So the honest shared-vector path is a **custom LangChain retriever** (about 60
  lines over `qdrant-client`): embed the question with `text-embedding-ada-002`, `search` the `cc-…-default` collection with a
  `tags` match-any filter on `content_id:<id>`, parse `payload.text`, strip the header into metadata. Read-only against the collection;
  it never writes.

### 1.2 What a LangChain service would own, and the plug

- **Owns:** retrieval over the shared vectors (1.1), prompt assembly, the answer call, citation extraction (document id, start/end from
  the header or tags), token accounting. Later, optionally, its own ingest into its own collections (1.4 D5).
- **Does not own:** auth, pricing, quotas, sessions, billing, the Talks adapters, the public page. All of that stays in api-service, as
  it does for chat-copilot; the gateway and `/v1` contract do not change shape.
- **Shape:** Python 3.12, FastAPI, `langchain` 1.x + `langchain-openai` + `qdrant-client`; LangGraph only if the comparison wants an
  agentic variant later; not LangServe (maintenance-only). One endpoint,
  `POST /query {question, collection, contentIds?, systemPrompt?, model?}` → `{answer, citations[{documentId, text, score, startSeconds,
  endSeconds, contentId, title, url}], usage{prompt, completion}}`, synchronous (chat-copilot answers whole too: `v1ChatController.ts:58`
  "fake-chunk today"). A `GET /health`. Lives at `rag-widget/langchain-rag/` beside `mcp-shim/` (own Dockerfile, tests, k8s base
  manifest), so one repo, one image pipeline, one `k3s-push-image.sh` ship.
- **The plug (api-service):** an `engine` resolved once in `widgetService.executeQuery`: `RAG_ENGINE_DEFAULT` env (`sk`), overridable per
  request. For `langchain` it makes the one call above instead of the three chat-copilot calls, and returns the same internal shape
  (answer, sources, usage), so `/v1` citation mapping, pricing, events and the eval runner are untouched. Override surfaces: an
  `engine` field on the eval-run body (`POST /api/widgets/:id/eval/runs {suiteIds, trials, engine}`, `validate.ts:176-186`), and, if the
  owner wants the public A/B, an optional `engine` field on `/v1` query bodies (OpenAPI change, lead) rather than a header, because
  bodies are logged in events and headers are not. Sessions: the LangChain engine is single-turn per call; `chat_sessions` rows are
  still written by api-service for the ledger, with no chat-copilot chat id.
- **Cluster:** Deployment + Service `langchain-rag-svc:8000`, NetworkPolicy: ingress only from api-service; egress to qdrant and the
  OpenAI endpoint. The OpenAI key from a k8s Secret (the same pattern as chat-copilot's), never in a manifest.

### 1.3 The comparison design

- **Corpus:** the Talks collection as it is (500+ talks), shared vectors. **No re-ingest, no new collection names** (hard stop): the
  only honest A/B on day one is both engines reading the same `cc-…-default` points with the same embedding model. That holds
  chunking, embeddings and the index constant, so what differs is retrieval logic (filter, top-k, score floor, re-ranking), prompt
  assembly, generation and citation extraction. That is the comparison worth publishing first: "same vectors, two orchestrators".
- **Questions:** one eval suite of about 40 questions over the talks (expected answers written from the transcripts by the lead, with
  the planner's review), scoring `llm-judge` + `faithfulness` (EVAL_FIX_1 R3-R5), 3 trials, `min_pass_rate 0.67`. The runner targets a
  **widget** (`evalRunnerService.ts:103-104`), not a collection: the comparison needs a widget bound to the Talks collection's context
  (WIDGETS_VS_CHANNELS: channel-backed widgets exist; **not verified** that one can be bound to this collection without ingest; if not,
  P2 adds an optional `channelId` target to the runner, a small change).
- **Metrics, where each comes from:**
  | metric | source | note |
  |---|---|---|
  | answer quality | judge pass rate per scenario, both engines, same rubric | `eval_run_results.strategy_results` |
  | faithfulness | faithfulness pass rate, same grader | the grader reads `sources`, so both engines must return snippets the same way |
  | latency | `eval_run_results.duration_ms` per query (p50, p95) | includes the engine's own retrieval + generation; the judge is outside it |
  | cost per query | engine-reported prompt/completion tokens × gpt-4o price; embedding tokens | chat-copilot: `tokenUsage` variable; LangChain: `usage` |
  | memory / CPU | `kubectl top pod` during a run; pod requests | chat-copilot today 512Mi/1Gi req/limit |
  | operational burden | image size, build time, lines of code in the engine path, secrets count, time-to-first-answer for a new reader (LEARN-03 local stack) | qualitative, published as a table |
- **Confounds to state in the write-up:** prompts (publish both system prompts verbatim; use the same `systemPrompt` text), top-k and
  score floor (match chat-copilot's 0.3 and its k, then vary as a second experiment), the judge model (gpt-4o judging gpt-4o answers;
  run the judge once on `claude-sonnet-4-5` too, `judgeClient.ts:40-43`), citation count caps (`v1QueryService.ts:108-115`), warm vs
  cold pods. A **second experiment**, only after the first is published: LangChain's own ingest from the stored transcripts into
  `lc-`-prefixed collections (a new resolver prefix, never a rename), to compare chunking strategies; embedding 500 talks with ada-002
  is about 5M tokens ≈ $0.50, no YouTube traffic, but it is a second index on the node and needs the owner's funds and word.

### 1.4 Resources on the node

- The node is a Vultr `vc2-4c-8gb`: 4 vCPU, **8 GB**, not 16 (`docs/learn/04-deploy-one-vm-k3s.md:41`; the 16 GB in the docs is the
  build Mac). Last recorded: 3.0 of 7.9 GB used, 2026-11-09 (`:43`). Rendered requests 3296Mi, limits 12288Mi over nine Deployments
  (`overlays/k3s` on `overlays/production` on `base`; chat-copilot 512Mi/1Gi, api-service 512Mi/1Gi, qdrant 512Mi/2Gi); the lead's
  count is about 163 % limit over-commit (`04-deploy…md:59-61`).
- A FastAPI + LangChain pod idles at 250-400 MB and peaks under 700 MB on a 1-concurrency query path (Python + the OpenAI and Qdrant
  clients; no local model). **Request 256Mi, limit 768Mi: it fits** on usage (≈ 3.3 of 7.9 GB used after it) and on requests (≈ 3.5
  GiB), and raises limit over-commit to about 170 %. No VM upgrade is needed for a comparison run serially (one query at a time);
  concurrent public traffic on both engines would be the point to revisit. `kubectl top` during P2 is the measurement.

### 1.5 Phases

- **P0 spike (owner's Mac or the local stack, 1-2 days, no cluster change):** a Python script with the custom retriever (1.1) against
  Qdrant over a read-only `kubectl port-forward` (the lead's machine, owner's word; nothing written) or the local stack's fixture
  (LEARN_LOCAL_STACK, once P3 passes), the OpenAI key from the shell. For 20 talks questions print, side by side, the `/v1` answer +
  citations and the LangChain answer + citations. Output: a short note with the diffs and the retriever's actual code. Decides whether
  the shared-vector retriever is faithful enough to continue.
- **P1 service + plug (rag-widget, ~3 days):** `langchain-rag/` with tests (retriever parsing against a recorded Qdrant response,
  citation extraction, the FastAPI contract), the k8s base manifest + NetworkPolicy, the `engine` switch in `widgetService.executeQuery`
  with `RAG_ENGINE_DEFAULT=sk` so production behaviour is unchanged, the eval-run `engine` field, compose entry for the local stack.
  Bar: the full rag-widget bar plus `pytest` for the service. Ship on the owner's word, `pre-langchain` rollback tag; default stays
  `sk`.
- **P2 comparison (1 week elapsed):** the Talks eval suite, two runs per trial set (engine `sk`, engine `langchain`), the judge on two
  models, `kubectl top` captured, results exported as JSON into `docs/review/LANGCHAIN_VS_SK_<date>.md` with the raw tables.
- **P3 write-up:** walkthrough `docs/learn/07-two-rag-engines-one-index.md` + diagram (the seam, the shared points, the two paths), two
  shorts (the finding and the confound), and the second-experiment decision for the owner.

### 1.6 Owner decisions

- **D1 Framework:** LangChain only, as said. LlamaIndex later as a third engine only if the `engine` seam proves generic in P1
  (recommended: not now).
- **D2 Runtime:** Python 3.12 + FastAPI + LangChain 1.x in `rag-widget/langchain-rag/` (recommended over a new repo: one image
  pipeline, one bar).
- **D3 Models:** embeddings **must** be `text-embedding-ada-002` for shared vectors; answers `gpt-4o` for parity in experiment one.
  The existing OpenAI key, through a k8s Secret.
- **D4 Budget cap for comparison runs:** about 40 scenarios × 3 trials × 2 engines = 240 answers plus 480 judge calls: roughly $8-15
  of OpenAI at gpt-4o prices, plus the internal $0.02 debits. Recommended cap **$25** per full comparison, and the second-experiment
  ingest (≈ $1 of embeddings) as its own yes.
- **D5 Shared vectors first, own ingest second** (recommended), or own ingest only (not recommended: it confounds everything and
  needs the funds and the no-re-ingest exception up front).
- **D6 Public exposure:** engine override on `/v1` for anyone (an OpenAPI change) or internal to evals and the dashboard only
  (recommended for P1; public after the write-up).

**Owner (Slack 2026-12-17 23:03Z): "LC1-6 as recommended"**: D1 LangChain only; D2 Python 3.12 + FastAPI + LangChain 1.x in `rag-widget/langchain-rag/`; D3 ada-002 embeddings, gpt-4o answers, existing key via k8s Secret; D4 $25 cap per full comparison, second-experiment ingest its own yes; D5 shared vectors first; D6 engine switch internal until the write-up.

### 1.7 Risks
- **Two engines to keep green:** every ingest-path change must keep the shared-point schema readable by both; the retriever's tests pin
  the point shape, and the watch (OBSERVABILITY) should count the engine's error lines like the transcriptor's. Default stays `sk`;
  the second engine can be scaled to zero without touching api-service.
- **Secrets:** one more consumer of the OpenAI key; k8s Secret only, the compose override pattern from LEARN_LOCAL_STACK.
- **No re-ingest, no rename:** the retriever is read-only; the second experiment uses new `lc-` names from a resolver, never a rename,
  and needs the owner's explicit word.
- **The eval runner is widget-scoped** (1.3); a small runner change may be needed, and a run is unbilled and Auth0-only, so the
  comparison is owner-run from the dashboard or by the lead with the owner's session.
- **LangChain churn:** pin exact versions in the service's lockfile; the 1.x line changed imports from 0.x, so docs read must be 1.x.
- **Fairness:** a comparison that differs in prompt or k is a prompt comparison, not an engine comparison; 1.3's confound list goes in
  the write-up verbatim.

### 1.8 Not verified here
- That a widget can be bound to the Talks collection's context without ingest (P2's first check).
- Kernel Memory's default partition size (affects nothing in experiment one; matters for the second).
- The Python pod's memory figures (estimates from typical FastAPI + LangChain deployments; `kubectl top` in P2 measures).
- The OpenAI price arithmetic in D4 (order of magnitude; the lead's billing read settles it after the first run).
- Nothing was run: no port-forward, no Python, no cluster read.
