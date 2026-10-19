# Issue #2 — citations empty on the keyed `/v1` query path (chat-copilot)

Packet: `qitem-20261018233456-80518edec97afe8b` (lead → planner, 2026-10-18 23:34Z). GitHub issue
randallgann/llmexpert-platform#2. Scope: chat-copilot only (`fix/keyed-citations` off `main` @ `e4beaf7`).
rag-widget and the transcriptor are out of scope. Hard stops per CLAUDE.local.md (no push, no deploy, no
secrets; `chat-copilot/scripts/.env` is never opened).

## 1. Baseline (planner, 2026-10-18, chat-copilot `main` @ `e4beaf7`, clean tree)

| item | value |
|---|---|
| SDK | `dotnet 10.0.103`; `webapi` and `integration-tests` both target `net8.0` |
| solution | `CopilotChat.sln`: webapi, memorypipeline, shared, plugins/shared, plugins/web-searcher, tools/importdocument, integration-tests |
| build | `dotnet build CopilotChat.sln` — **564 warnings, 0 errors** on the first (full) build of this session; an incremental rebuild reports 9 (analyzer-version notice). Compare like for like: `dotnet build CopilotChat.sln --no-incremental` |
| tests | `dotnet test integration-tests/ChatCopilotIntegrationTests.csproj --no-build` — **63 passed, 1 skipped, 0 failed** (726 ms). No running service needed; the "integration" tests are in-process with NSubstitute mocks |
| live config | agent path ON: `Service__UseAgentOrchestration: "true"` (rag-widget `kubernetes/base/chat-copilot-webapi.yml:48`). Logging `CopilotChat.WebApi` = Information (`webapi/appsettings.json:671`), so the memory plugin's search lines reach the pod log |
| bar | 0 errors, no new warnings over 564 (full build), 0 failing tests, the skipped one stays 1 |

Not verified: which commit the live `chat-copilot-webapi` image was built from (no deploy record in the
platform docs; `main` has nothing after 2026-10-04, so it is `e4beaf7` unless the image predates it — the
lead can compare `kubectl -n rag-widget get deploy chat-copilot-webapi -o jsonpath='{..image}'` with the
node's image list). An untracked `.clone/` copy of integration-tests sits in the repo; ignore it.

## 2. Investigation

### 2.1 rag-widget sends the keyed and keyless paths through identical code (verified, read-only)

- `src/services/v1/v1QueryService.ts:76-131` — `query(params)` is the single entry for `POST /v1/query` and
  `POST /v1/collections/{id}/query`, keyed or x402; the principal only decides billing (`authMode !== 'x402'`
  at line ~134). Both call `widgetService.createChannelSession(channel, keyId)` then `widgetService.executeQuery`.
- `src/services/widget/widgetService.ts:145-199` — the chat-copilot session is created with
  `X-User-Id: channel.userId` and `contextId` from `resolveForChannel` (the same resolver the transcript
  import uses, `transcriptMemoryService.ts:448-465`). `executeQuery` (`:214-260`) posts to
  `POST /chats/{chatId}/messages` (chat-copilot `ChatController`), never `/agent/chats/...`.
- `widgetService.ts:446-534` — `fillFromPersistedMessage` / `fetchLatestAssistantMessage` read
  `citations[]` from the newest `authorRole 1` message of `GET /chats/{chatId}/messages?skip=0&count=3`.
  Correct for the shape chat-copilot persists (`CitationSource { link, sourceContentType, sourceName,
  snippet, relevanceScore }`, `webapi/Models/Storage/CitationSource.cs:42-54`).

So "keyed vs keyless" is not a code fork anywhere in rag-widget. Whatever differs between the T2 keyed
run (empty) and the T3 x402 run (citations) happened inside chat-copilot per request.

### 2.2 chat-copilot: on the live (agent) path, citations are opportunistic, not guaranteed

The chain, `webapi/`:

1. `Controllers/ChatController.cs:166-191` — with `UseAgentOrchestration` the request goes to
   `ChatCopilotAgent.ChatAsync` (factory `Agents/ChatCopilotAgentFactory.cs:32`, `AgentMemoryPlugin`
   resolved **scoped per request**, `Extensions/ServiceExtensions.cs:336`). T2 §26's persisted shape
   (`tokenUsage: {responseCompletion}` only) is exactly what this path writes
   (`Agents/ChatCopilotAgent.cs:362-366`), which confirms the live traffic takes it.
2. `Agents/ChatCopilotAgent.cs:126-158` `CreateAgentAsync` — clones the cached user kernel, imports the
   request's plugin as `Memory`, and sets `FunctionChoiceBehavior.Auto()`. **Nothing retrieves memory
   before the model runs.** Retrieval happens only if the model decides to call `Memory.SearchMemories`.
3. `Agents/ChatCopilotAgent.cs:160-200` `BuildAgentInstructions` — the model is *asked* to pass
   `chatId`, `userId`, `contextId` verbatim. `Agents/AgentMemoryPlugin.cs:69-74` takes them as LLM-supplied
   strings; an empty `userId` **skips the transcript collection entirely** (`:107-110`), and a mangled
   GUID or `"default"` contextId searches a collection that does not exist (`:163-166`, `:215-216`).
4. `Agents/AgentMemoryPlugin.cs:120-132` — `LastCitationMap` is assigned only when `relevantMemories.Count > 0`;
   otherwise it stays the empty dictionary it was constructed with (`:32`).
5. `Agents/ChatCopilotAgent.cs:385-388` — `botMessage.Citations` is set only when `LastCitationMap.Count > 0`.
   Line 329 seeds the initial streamed message from the same map, which is always empty at that point
   (fresh scoped plugin) — harmless, but it shows the map is per request, so no cross-request leak either.
6. `Agents/ChatCopilotAgent.cs:117` persists `botMessage` → `citations: []` whenever (2), (3) or (4) went
   the empty way.

The legacy path does not have this property: `Plugins/Chat/ChatPlugin.cs:295` runs
`KernelMemoryRetriever.QueryMemoriesAsync` on **every** turn with server-trusted ids, and `:315` passes its
`citationMap` into the persisted message. The agent migration moved retrieval behind the model's tool choice
and dropped the guarantee.

**Root cause:** on the agent path (live), citations exist only when the model elects to call
`SearchMemories` *and* passes the exact ids *and* the search returns ≥ 1 partition. Any other outcome
persists `citations: []` with no error. The gap is run-to-run, not keyed-vs-keyless: the x402 run in T3
happened to get a tool call with good arguments; the keyed runs in T2 did not (or the model answered from
the history without searching). "Path-specific" is therefore not supported by the code; §2.5 is the live
test that settles it.

### 2.3 Ruled out (checked, with where)

- Transcript partitions *are* citable on both retrievers: `AgentMemoryPlugin.cs:285-288` and
  `KernelMemoryRetriever.cs:334-336` add `TranscriptContent` to the map, keyed by `Citation.Link`.
- `content_type` matching: imports tag `content_type = request.SourceType`
  (`Controllers/TranscriptImportController.cs:315`); rag-widget sends `youtube` / `upload`
  (`transcriptMemoryService.ts:754, 997, 1285`); `Plugins/Chat/TranscriptContentTypes.cs` accepts
  `video_transcript, youtube, upload, url` since `b5b0a94` (2026-10-04, before T2). Not the cause.
- `CitationSource.FromKernelMemoryCitation` copies `Link/SourceName/SourceContentType` as-is; Kernel
  Memory always sets `Link` (`index/document/file`), so `TryAdd(null)` is not in play.
- The rag-widget reader (§2.1) and the kernel clone (the per-request plugin instance is the one the
  model's tool call hits) are correct.
- Relevance: the transcript search uses a flat 0.3 threshold (`AgentMemoryPlugin.cs:218`), same as before.

### 2.4 What the keyed answers looked like is unknown

T2 §26 recorded only `citations: []`; it did not record whether the answers were grounded in the
transcript. If they were, the tool was called and found memories but the map was lost (not reachable in
the code as read); if they were generic, the tool was not called or found nothing. §2.5 distinguishes.

### 2.5 Decisive live evidence (lead, read-only, five minutes; ruling R1)

Run one keyed `POST /v1/collections/b9d2edf4/query` (the T3 keyed collection on the fixture user, or any
transcript-backed keyed collection), then:

```
kubectl -n rag-widget logs deploy/chat-copilot-webapi --since=5m | grep -E 'ChatCopilotAgent.ChatAsync|SearchMemoriesAsync called|relevant memories|Error searching'
```

| log shows | meaning | plan effect |
|---|---|---|
| `ChatAsync started` but **no** `SearchMemoriesAsync called` | model never searched | §3 as written |
| `SearchMemoriesAsync called … userId: "" ` or a wrong/`default` contextId | model mangled the ids | §3 as written |
| `No relevant memories found` | search ran against the right collection and found nothing | §3 as written for citations, **plus** a collection-content question for the lead (is the collection actually populated? `QDRANT_RESULTS` at Debug would say) |
| `Found N relevant memories` and the persisted message still has `citations: []` | map lost between search and persist | **stop; re-plan** — the code as read cannot produce this |

Nothing in §3 depends on which of the first three rows it is; the fourth changes the plan.

## 3. Phase plan — `fix/keyed-citations` (chat-copilot, one phase)

### 3.1 Change: retrieve before the model runs, keep the tool

`Agents/ChatCopilotAgent.cs`

- In `ChatAsync`, after `GetSystemDescriptionAsync` and before `CreateAgentAsync`: call
  `this._memoryPlugin.SearchMemoriesAsync(message, chatId, userId, contextId)` with the **server-trusted**
  ids the controller already passed in. Wrap in try/catch → empty string on failure (the plugin already
  catches, this is belt and braces); log one Information line with the memory count, never the text.
  Status update to the client: "Searching memories" (same helper as the other stages).
- Pass the result into `CreateAgentAsync` → `BuildAgentInstructions(systemDescription, chatId, userId,
  contextId, retrievedContext)`. When non-empty, append after the numbered rules:
  `Relevant context already retrieved for this question (cite it when you use it):` + the text, and change
  rule 1 to "call Memory.SearchMemories again only if the context above does not answer the question".
  When empty, instructions are byte-identical to today's. `FunctionChoiceBehavior.Auto()` stays; the tool
  stays registered.
- Lines 385-388 stay as they are; the map is now populated by the pre-retrieval, and by any later tool
  call. Line 329 may pass `null` (the initial streamed message never has citations) — cosmetic, builder's call.

`Agents/AgentMemoryPlugin.cs`

- `LastCitationMap` accumulates within the request: replace `this.LastCitationMap = citationMap` (`:126`)
  with a `TryAdd` merge into the existing dictionary (ruling R3). The plugin is scoped per request, so the
  map is bounded by that request's searches.
- Constructor parameter `QdrantCollectionManager` → `IQdrantCollectionManager` (ruling R4). DI already
  registers both (`ServiceExtensions.cs:329-330`); `AgentChatController.cs:94` passes the concrete class,
  which still satisfies the interface. This is what makes §3.2 T1–T3 writable without
  `FormatterServices.GetUninitializedObject`.

Nothing else moves: no controller, legacy `ChatPlugin`, retriever, import, or rag-widget change. The
legacy path (`UseAgentOrchestration=false`) is untouched.

Cost note (R6): every agent turn now carries the retrieved text in the prompt, as the legacy path always
did; `ProcessAndFormatMemories` caps it at ~4000 estimated tokens (`AgentMemoryPlugin.cs:258`).

### 3.2 Tests (`integration-tests/`, xunit + NSubstitute, existing seams)

Seam: `ChatCopilotAgentTests.BuildMinimalAgentWithStorage` (`:67-137`) + a fake `IChatCompletionService`
registered through `BuildKernel` (`:46-49`); a transcript partition fixture is at
`DualCollectionMemoryTests.cs:192-209` (a `Citation` with one `Partition` tagged `content_type=youtube`).

1. **T1 citations persist without a tool call** — `IKernelMemory.SearchAsync` returns that fixture
   (relevance 0.8); the fake chat service streams a plain answer and never emits a function call; assert the
   bot message passed to the storage `UpsertAsync` has `Citations.Count == 1` with `Link`, `SourceName`,
   `Snippet`, `RelevanceScore` from the fixture.
2. **T2 empty search → empty citations, no throw** — `SearchAsync` returns no results (and, in a second
   case, throws); `ChatAsync` still returns the answer with `Citations` empty/null.
3. **T3 the context reaches the model** — capture the `ChatHistory` the fake service receives; its system
   message contains the fixture's partition text and the "already retrieved" marker; with an empty search
   the instructions equal today's text exactly (snapshot the current `BuildAgentInstructions` output in the
   test).
4. **T4 map accumulates** — direct `AgentMemoryPlugin` test: two `SearchMemoriesAsync` calls returning
   different `Link`s → `LastCitationMap.Count == 2`; the same `Link` twice → 1.
5. Existing 64 stay green; the `GetUninitializedObject` helper is replaced by `Substitute.For<IQdrantCollectionManager>()`
   (returns a collection name; `EnsureCollectionExistsAsync` completes).

### 3.3 Done criteria

- `dotnet build CopilotChat.sln --no-incremental`: 0 errors, ≤ 564 warnings.
- `dotnet test integration-tests/ChatCopilotIntegrationTests.csproj`: 0 failed, 1 skipped, 63 + new passed.
- Committed on `fix/keyed-citations`; never pushed; `CLAUDE.md` (chat-copilot) gets one line under the agent
  section stating that retrieval runs before the model on the agent path and citations come from it.
- Builder reports what was not verified (no live LLM in the tests; the live check is §3.4).

### 3.4 Deploy and live checks (lead; after review)

- Image `llmexpert.local/chat-copilot-webapi:latest` from the branch head; tag the running image
  `chat-copilot-webapi:pre-issue2` first; `scripts/production/k3s-push-image.sh … chat-copilot-webapi`.
  Known rollout gotcha: the RWO `chat-copilot-data` PVC blocks a rolling restart (multi-attach); the recorded
  fix is scale 0 → 1 (project memory `chat-copilot-rwo-pvc-deadlock`).
- Live, in this order:
  1. keyed `POST /v1/collections/{id}/query` on a transcript-backed keyed collection → `citations[]`
     non-empty, each with `source_id`, `snippet`, `score`, `locator.url`;
  2. keyed `POST /v1/query` on a transcript-backed channel → same;
  3. keyless x402 `$0.05` `query_collection` from the throwaway buyer on its own collection (`d7a35b6c`) →
     settles as in T4 §15 and still returns citations;
  4. the pod log for (1) shows the pre-retrieval line (`Found N relevant memories`) **before** the
     completion starts;
  5. a dashboard chat turn still answers (same code path; smoke).
- Rollback: re-push `pre-issue2`.

### 3.5 Rulings requested

- **R1 (first, cheap):** run §2.5 before the builder starts and paste the grep result into this file.
  Rows 1–3 confirm the plan; row 4 stops it.
- **R2 shape:** pre-retrieval with trusted ids (planned) **vs** `FunctionChoiceBehavior.Required` for the
  first call. Recommend pre-retrieval: deterministic, no extra model round trip, and immune to the model
  mistyping the ids. `Required` still leaves (3) in §2.2.
- **R3 accumulate** `LastCitationMap` across the request's searches (planned). The alternative (last search
  wins) can drop the pre-retrieval's citations when the model searches again with a narrower query.
- **R4 interface** in the plugin constructor (planned; mechanical, no behaviour change).
- **R5 out of scope, noted:** rag-widget's streaming `/v1/chat` still hardcodes `sources: []` (T2 F10);
  this phase does not touch it.
- **R6 cost:** accept the per-turn prompt growth (bounded, same as the legacy path).

Planner did not verify: anything live (the pod image, the logs, collection contents); the model's actual
behaviour on the keyed runs; that `Kernel.Clone()` copies the plugin collection (the existing KbStats guard
at `ChatCopilotAgent.cs:138` and the absence of duplicate-plugin crashes in production say it does).

## 4. R1 live evidence and rulings (lead, 2026-10-18 23:46Z)

Five keyed `POST /v1/collections/b9d2edf4…/query` calls (fresh key `issue2-live` on the fixture user,
deactivated after; plaintext deleted) against the T3 keyed collection ("Me at the zoo"), then the §2.5 grep
on `deploy/chat-copilot-webapi`:

| query | citations | `SearchMemoriesAsync called` | answer |
|---|---|---|---|
| What is said about the elephants and their trunks? | 1 | yes, `Found 1 relevant memories` | correct, quotes the transcript |
| Summarize this video in one sentence. | 0 | **no** | "Could you please provide me with the title or some details about the video…" |
| Where was the video filmed? | 0 | **no** | "Could you please specify which video you are referring to?" |
| Give me three facts from the transcript. | 1 | yes, `Found 1` | correct |
| hello | 0 | **no** | "Hello! How can I assist you today?" |

Every call logged `ChatCopilotAgent.ChatAsync started … context b9d2edf4…` with the right user and
context ids. **Row 1 of §2.5:** the model simply does not call the tool on most phrasings; when it does,
the ids are passed correctly and citations flow through to the keyed `/v1` response. The gap is
run-to-run, exactly as §2.2 says, and it is worse than "no citations": a paid $0.05 keyed query can
return an answer that has not read the collection at all. Each call billed `fee_usd 0.05`.

**Rulings:** R1 confirmed, plan stands. R2 pre-retrieval with trusted ids (not `Required`). R3 accumulate.
R4 interface. R5 noted; `/v1/chat` `sources: []` stays out (track as a later issue if wanted). R6 accepted.
**Cleared for the builder.** Live check after deploy must repeat the "Summarize this video in one
sentence." and "Where was the video filmed?" phrasings and get citations ≥ 1 and an answer about the video.

## 5. Phase closed (lead, 2026-10-18 23:58Z)

chat-copilot `fix/keyed-citations` @ `497f0a5` (one commit on `main` `e4beaf7`; six files, all in
`webapi/Agents/` and `integration-tests/`). Builder: full build 0 errors / 564 warnings (set identical),
tests 70 passed / 1 skipped / 0 failed (7 new). Reviewer (pinned worktree): same numbers; plus an
independent control through the real `ChatAsync` on the fake seams: a question containing conflicting
user/context ids produced five `IKernelMemory.SearchAsync` calls, all against the trusted
`cc-user-alice-ctx-1-*` collections, none redirected by the question text. No reviewer edits.
Lead's independent run (throwaway worktree `/private/tmp/i2-lead-497f0a5`): `dotnet build --no-incremental`
564 warnings / 0 errors; `dotnet test --no-build` 70 passed / 1 skipped / 0 failed. Lead read the diff:
pre-retrieval with controller ids before agent creation, instructions byte-identical when nothing is
retrieved, map accumulates with `TryAdd`, interface in the constructor; the `-memory` search drops the
extension's duplicate name re-resolution only, filters unchanged. **Closed.** Not verified by anyone yet:
a real model run (next: deploy + §3.4 live checks).

## 6. Deployed (lead, 2026-10-19 00:05Z; owner pre-authorized "push and deploy")

Image `llmexpert.local/chat-copilot-webapi:latest` built from the cleared code `497f0a5` (throwaway worktree),
index `8f365e84…`, running image `sha256:d17de355…`, pod `chat-copilot-webapi-6c866dccb5-kjckm`. Rollback tag
`chat-copilot-webapi:pre-issue2` (= `063d3fcc…`). Rolled with scale 0 → 1 (RWO PVC); ~40 s gap.

| # | check | result |
|---|---|---|
| 1 | keyed collection query, the two phrasings that failed in §4 | **pass** — "Summarize this video in one sentence." → 1 citation, answer about "Me at the zoo"; "Where was the video filmed?" → 1 citation, "in front of the elephants at a zoo". ("hello" also gets 1 citation now: pre-retrieval always runs; harmless.) Fields: `type, source_id, title, snippet, score, locator` |
| 2 | keyed `/v1/query` on channel `cc29b8c3` | **pass** — 12 citations (36 memories found, 12 citable), grounded answer |
| 3 | keyless x402 `$0.05` `query_collection` from the throwaway buyer on `d7a35b6c` | **pass** — settled, tx `0x3eb8f2073cd8ead76c3ecf3e9dfb398a5911feed2caa8774458cb83713d26874` on `eip155:8453`, 1 citation, grounded answer |
| 4 | pod log order | **pass** — for every call: `ChatAsync started` → `SearchMemoriesAsync called` (correct user/context) → `Found N` → `pre-retrieval … N citable sources` → `ChatAsync completed` |
| 5 | dashboard chat smoke | **not run by the rig** (no Auth0 session); same `ChatAsync` path as 1–3. Owner smoke requested |

Key `issue2-live-2` seeded on the fixture user and deactivated after; plaintext deleted. Buyer 0.75 → 0.70 USDC.

**New finding (not #2):** citation items carry `locator: {}`, `source_id` = the Kernel Memory document path
(`cc-…-default/content_<uuid>_000/<hash>`) and `title` = `content_<uuid>_000.txt`. There is no video URL,
youtube id or `start_seconds` for a consumer to use. This is the T2 F10 open question answered live:
chat-copilot's `CitationSource.Link` is the KM document id, not `video_<id>_<NNN>`, so rag-widget's mapper has
nothing to derive a locator from. Filed as a new issue.

**Pushed (owner "push for the chat-copilot", 2026-10-19 00:26Z):** chat-copilot `main` `e4beaf7` → `08d6e95` (fast-forward by refspec; branch pushed too). Issue #2 fully done.
