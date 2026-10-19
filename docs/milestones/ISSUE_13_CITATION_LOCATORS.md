# Issue #13 — citation locators are empty (rag-widget + chat-copilot)

Packet `qitem-20261019005259-f8e8890d8c4b849c` (lead → planner, 2026-10-19 00:52Z). GitHub issue
randallgann/llmexpert-platform#13. Repos: rag-widget `main` @ `0c4383b`, chat-copilot `main` @ `08d6e95`.
Hard stops per CLAUDE.local.md (no push, no deploy, no secrets, no transcriptor edits).

## 1. Baseline (planner, 2026-10-19, both trees clean)

| repo | item | value |
|---|---|---|
| rag-widget | lint | `npm run lint` → **0 errors, 1168 warnings** (the T1 bar) |
| rag-widget | citations suite | `npx jest --ci tests/unit/services/v1/v1QueryService.citations.test.ts` → **13 passed** (the table P1 extends) |
| rag-widget | full jest | not rerun by me; the lead's last full run was 116 suites / 1820 passed / 13 skipped / 0 failed (T4 §15.3, reskin branch, same tree) — builder records the full number |
| chat-copilot | build / tests | not rerun by me; **564 warnings / 0 errors, 70 passed / 1 skipped** per `ISSUE_2_CITATIONS.md` §1 + §5 at `497f0a5` (`08d6e95` is docs-only on it) |

## 2. Investigation (verified at the heads above)

**What is persisted today.** chat-copilot's `CitationSource` (`webapi/Models/Storage/CitationSource.cs`) has only
`Link, SourceContentType, SourceName, Snippet, RelevanceScore`; `FromKernelMemoryCitation(citation, text, relevance)`
(`:42-54`) copies them from the Kernel Memory `Citation`, which also exposes `DocumentId`, `FileId`, `Index`,
`SourceUrl` and, per partition, `Tags` (KM Abstractions 0.98.250508.3 XML doc) — none of which is kept. Both
construction sites have the partition in hand: `Agents/AgentMemoryPlugin.cs:277-280` and
`Plugins/Chat/KernelMemoryRetriever.cs:315-318` call it with `result.Citation, result.Memory.Text, result.Memory.Relevance`,
where `result.Memory` is the `Citation.Partition` carrying the import tags.

**What the import writes.** Every current rag-widget import goes to `POST /api/memory/import-content`
(`transcriptMemoryService.ts:1232`); the legacy `import-transcript` (`video_<id>_<NNN>`) is no longer called.
`TranscriptImportController.cs:276` sets `documentId = $"content_{request.ContentId}_{i:000}"`; `:280-286` prefixes
the partition text with a header:

```
Content: <ContentTitle>
URL: <ContentUrl>
Segment: <StartTime:F1> - <EndTime:F1>

<segment text>
```

**Erratum (planner, 2026-10-19 01:02Z, builder finding):** the header has **four** lines, not three: a
`Type: <SourceType>` line sits between `URL:` and `Segment:` (`:280-284`). P1 parses `Content`, `URL`, `Segment` with
`Type` optional between them and strips all four plus the blank line (R2). When Kernel Memory splits one segment
into several partitions only the first carries the header; the rest take the header-absent path (Video row title +
cache `start_seconds`), which §4.1 already covers.

**The partition text starts with a UTF-8 BOM (planner, 2026-10-19 01:52Z, from the P1 live check, §9):**
`TranscriptImportController.cs:290` writes each partition through `new StreamWriter(stream, Encoding.UTF8, leaveOpen: true)`;
the static `Encoding.UTF8` emits the preamble, so every persisted snippet begins with `\uFEFF` before `Content: `.
P1 (R8, `cb521fb`) skips a leading BOM/whitespace before parsing and strips it from header-less snippets too. P2 item 0
stops writing it.

**Uploads carry no time (planner, 2026-10-19 01:08Z, proof for R7):** the document pipeline sets
`start_time: index, end_time: index + 1` per chunk (`rag-widget/src/services/processing/documentProcessor.ts:344-345`,
comment "Using index as time"), and the content_source import forwards them unchanged
(`transcriptMemoryService.ts:475-476`). So the `Segment:` header line and the `start_time`/`end_time` tags of an
uploaded document hold chunk indices, not seconds. R7 (lead): timestamps only when the header `Type` is a video
source **and** the URL is `http(s)://`.

and `:308-330` tags each partition with `content_id, content_title, content_url, start_time, end_time,
timestamp_position, content_type, channel_id, user_id, import_id` (+ `channel_name`, `upload_date` when known).
rag-widget sends, on the video path (`transcriptMemoryService.ts:751-760`): `contentId = completion.video_id ?? video.id`
("frequently a DB UUID", `:628`; a YouTube id for older imports), `contentTitle = video title`,
`contentUrl = watch URL`, `startTime/endTime` per segment; on the content_source path (`:466-469`):
`contentId = content_source id`, `contentUrl = content://<source_type>/<id>` (not a watch URL).

So the KM link rag-widget receives is `<index>/<documentId>/<fileId>` =
`cc-<user>-<ctx>-default/content_<ref>_<NNN>/<hash>` (matches ISSUE_2 §6), `SourceName` = `content_<ref>_<NNN>.txt`,
and the snippet starts with the header above. **Everything the goal needs is already in the persisted message**:
`<ref>` (video uuid or YouTube id) and `<NNN>` in the link, the title, the watch URL and the exact start/end
seconds in the snippet header.

**Why the mapper yields nothing.** `v1QueryService.ts:216` `DOCUMENT_ID = /^video_(<uuid>|<ytid>)_(\d{3})$/` is
tested against `source.documentId`, which `widgetService.ts:467` sets to `citation.link` (the whole KM path). It
never matches, so `source_id` falls through as the raw link, `title` stays `content_…txt`, `fromVideoDoc` is
false, and the video lookup, `locator.url` and the cache-based `start_seconds` (`citationLocator.ts`) are all
skipped. The resolution pipeline behind the regex is intact and tested (13 cases).

**Consumers of the persisted citations.** rag-widget `widgetService.fetchLatestAssistantMessage` (`:482-534`) is
the only reader; chat-copilot has no `webapp/` in this checkout, and no rag-widget view renders
`relevanceScore`/`documentId` (`src/views` grep: only "content sources" pages). The embeddable-widget controllers
pass `result.sources` through unchanged (`widgetChatController.ts:898,934`, `publicWidgetController.ts:284`), so
additive fields on the persisted citation cannot break them. The MCP shim's `query_collection` is a pass-through
of the `/v1` body (`mcp-shim/src/tools.ts:379-400`): no change there.

## 3. Decision 1: where the identity travels — **both, (b) then (a)**

- **(b) first, rag-widget only (P1):** parse the document id out of the KM link (or `SourceName`), accept the
  `content_` prefix, and read title / URL / start–end from the snippet header. Ships the whole goal for YouTube
  content with no chat-copilot deploy, exact `start_seconds` without a cache read, and keeps the cache lookup as
  the fallback. Stopgap only in the sense that it depends on the header format the import writes.
- **(a) second, chat-copilot (P2):** carry the tags on `CitationSource` so the identity is structured, uploads get a
  title without parsing, and the header can change later without breaking `/v1`. rag-widget P1 already prefers
  these fields when present, so P2 is chat-copilot only.

## 4. Phase plan

### 4.1 P1 — rag-widget `feat/issue13-citation-locators` off `main` @ `0c4383b`

Files: `src/services/widget/widgetService.ts` (`PersistedCitation` + `fetchLatestAssistantMessage` + the
`sources` mapping), `src/services/v1/v1QueryService.ts` (`mapCitations`), `src/services/v1/citationLocator.ts`
unchanged, tests.

1. `PersistedCitation` gains optional `documentId, contentId, contentTitle, contentUrl, startSeconds, endSeconds`
   read from the persisted JSON when present (P2 will write them; today absent). `sources[]` items gain the same
   optional fields plus `link` (raw) so the mapper sees both the parsed and the structured form. `documentId`
   stays `citation.link || citation.sourceName` for compatibility (widget controllers pass it through).
2. `mapCitations`:
   - **document id**: the structured `documentId` if present, else the middle path segment of `link`
     (`<index>/<documentId>/<fileId>`, split on `/`, exactly three parts), else `sourceName` minus `.txt`;
     `DOCUMENT_ID` becomes `/^(?:video|content)_(<uuid>|<ytid>)_(\d{3})$/i`. Any other id falls through raw, as today.
   - **header**: when the snippet starts with `Content: ` parse the three lines (`Content:`, `URL:`,
     `Segment: <start> - <end>`); strip them (and the blank line) from `snippet` (ruling R2). Values: `title`
     (structured `contentTitle` first, then header, then the Video row's `title`, then today's `sourceName`),
     `url` (structured `contentUrl`, then header), `start/end` (structured, then header, then the cache lookup
     `segmentStartsFor` as today).
   - **locator**: `url` = the watch URL when the header/structured URL is `http(s)://` (a `content://` URL is never
     emitted; `url` absent), with `&t=<floor(start)>` appended when `start_seconds` is known (ruling R3); the Video
     row lookup still runs for `fromVideoDoc` ids and wins for `url` when the header has none; `start_seconds` =
     the number (one decimal as imported).
   - `source_id` = `<ref>` as today (video uuid / YouTube id / content_source id); dedupe unchanged.
3. Never fails the answer: a malformed header → no header values, the existing paths apply.
4. Tests (`tests/unit/services/v1/v1QueryService.citations.test.ts`, extend the table; `tests/unit/services/widget/widgetService.citations.test.ts`):
   - link `cc-u-c-default/content_<uuid>_007/abc` + header snippet → `source_id` uuid, `title` from header,
     `locator.url` `…watch?v=<yt>&t=12`, `start_seconds 12.3`, snippet without the header; no cache read made.
   - same with `sourceName` only (no link) and with a YouTube-id ref.
   - structured fields present (P2 shape) win over the header.
   - header absent → Video row title + cache `start_seconds` (today's R6 path), `&t=` from it.
   - `content://` URL (upload) → `source_id` = content id, title from header, no `url`.
   - legacy `video_<id>_NNN` ids: the 13 existing cases unchanged.
   - malformed `Segment:` line → no `start_seconds` from the header, cache fallback still tried.
   - widgetService: the persisted JSON with and without the new fields maps to `sources` with them optional.
5. Done: lint 0 errors, no new warnings over 1168; full `npx jest --ci` 0 failed, 13 skipped, no new failures;
   committed on the branch, unpushed; handoff lists what was not verified (no live chat-copilot).
6. Live (lead, after the rag-widget deploy): keyed `POST /v1/collections/b9d2edf4/query` → each citation has
   `source_id` (uuid), `title` "Me at the zoo", `locator.url` `https://www.youtube.com/watch?v=jNQXAC9IVRw&t=<n>`,
   `locator.start_seconds`; keyed `/v1/query` on channel `cc29b8c3` → same shape, ≥ 1 citation with a `t=`;
   keyless x402 `$0.05` `query_collection` over MCP from the throwaway buyer on `d7a35b6c` → same shape, settles;
   the dashboard widget chat still answers with `sources` (unchanged fields).

### 4.2 P2 — chat-copilot `feat/issue13-citation-fields` off `main` @ `08d6e95`

0. (added 01:52Z, from R8) `TranscriptImportController.cs:290`: write partitions with `new UTF8Encoding(false)` so new
   imports carry no BOM. Existing partitions keep theirs (no re-ingest; P1 tolerates both). Test: the uploaded stream's
   first bytes are `Content: `, not `EF BB BF`.
1. `CitationSource` gains nullable `DocumentId, ContentId, ContentTitle, ContentUrl, StartSeconds, EndSeconds`
   (`double?`), and a `FromKernelMemoryCitation(Citation citation, Citation.Partition partition)` overload that fills
   them from `citation.DocumentId` and the partition tags `content_id, content_title, content_url, start_time,
   end_time` (parse `F1` with invariant culture; missing/garbage → null). The three-argument overload stays.
2. Both construction sites (`AgentMemoryPlugin.cs:277`, `KernelMemoryRetriever.cs:315`) use the new overload.
   Persisted JSON is additive (System.Text.Json camelCase, as `tokenUsage`/`citations` already are); the
   filesystem chat store needs no migration.
3. Tests (`integration-tests/`, NSubstitute; fixture `DualCollectionMemoryTests.cs:192-209` plus the tags):
   overload fills every field from tags; absent tags → nulls and the legacy five fields unchanged; the
   `AgentPreRetrievalTests` T1 bot message's citation carries `contentUrl` and `startSeconds`; JSON round-trip
   shows camelCase names rag-widget P1 reads.
4. Done: `dotnet build --no-incremental` 0 errors ≤ 564 warnings; tests 0 failed, 1 skipped, 70 + new; one line
   in chat-copilot `CLAUDE.md`; unpushed.
5. Live (lead, after the chat-copilot deploy; RWO PVC rollout note from issue #2 applies): `GET /chats/{id}/messages`
   for a fresh keyed query shows the new fields; `/v1` citations unchanged in shape (P1 now reads the structured
   fields); the two phrasings from ISSUE_2 §4 still cite.

Deploy order: P1 (rag-widget image) first and verify; P2 later, independently.

## 5. Decision 3: contract wording (`openapi/openapi-v1.yaml`, lead edits)

`CitationBase.source_id` description →
"The cited source's id in LLMExpert: the video's id (or its YouTube id for imports made before T0) when the
citation resolves to a video of the queried collection or channel; the content source's id for an uploaded
document; otherwise the retriever's document id."

`CitationBase.title` → add `description: The video or document title as imported.`

`CitationBase.snippet` → add `description: The cited passage, without the import header.`

`VideoCitation.locator.start_seconds` description →
"Start offset of the cited passage in seconds, from the imported segment (exact) or the transcript cache (T2).
Absent only when neither is available."

`VideoCitation.locator.url` description →
"The video's watch URL, with `&t=<seconds>` when `start_seconds` is known. Absent when the citation did not
resolve to a video (for example an uploaded document)."

Add `VideoCitation.locator.end_seconds` (number, optional): "End offset of the cited passage in seconds, when the
import recorded it." (ruling R5; P1 emits it only if accepted.)

Example for `VideoCitation`: `{ "type": "video", "source_id": "6f1c…", "title": "Me at the zoo",
"snippet": "…the elephants…", "score": 0.81, "locator": { "url": "https://www.youtube.com/watch?v=jNQXAC9IVRw&t=12",
"start_seconds": 12.3 } }`.

## 6. Rulings requested

- **R1** both fixes in order, P1 rag-widget now, P2 chat-copilot after (recommended).
- **R2** strip the import header from `/v1` `snippet` (recommended; the widget `sources.snippet` stays as persisted).
- **R3** `&t=` carries `floor(start_seconds)` as an integer (YouTube accepts integers; recommended).
- **R4** uploads: `source_id` = content source id, title from the header, no `url`; the citation `type` stays
  `video` until a type-derivation ruling (out of scope here; note for the contract).
- **R5** add `locator.end_seconds` to the contract (recommended; cheap, the import already records it).
- **R7 (lead ruled 01:04Z; planner's guard merged):** timestamps only when the header `Type` is a video source AND the URL is `http(s)://`. Planner's original proposal: uploaded documents carry the **chunk index** in
  `start_time`/`end_time` (`src/services/processing/documentProcessor.ts:344-345`, "Using index as time"), so P1 must
  emit `start_seconds`, `end_seconds` and `&t=` only when the citation's URL is `http(s)://` (a video); never for a
  `content://` source. P2 inherits the same rule when it maps the tags. Recommended; small rework.
- **R6** P2 field names as in §4.2 (camelCase on the wire: `documentId, contentId, contentTitle, contentUrl,
  startSeconds, endSeconds`).

Planner did not verify: the full rag-widget jest run and the chat-copilot build/tests (recorded numbers reused);
anything live; that every live collection was imported through `import-content` (a pre-T0 `video_` document still
maps as before).

## 7. Lead rulings and clearance (2026-10-19 01:00Z)

R1 both, P1 rag-widget first then P2 chat-copilot. R2 strip the header from `/v1` `snippet` (widget `sources`
unchanged). R3 `&t=` = `floor(start_seconds)`. R4 accepted for now: uploads keep `type: video` with no `url`;
type derivation is a later ruling and the contract says so. R5 add `locator.end_seconds`. R6 field names as
§4.2. The lead edits `openapi/openapi-v1.yaml` per §5 now (same docs branch). **P1 cleared for the builder.**
rag-widget branch off `main` `0c4383b` (the shared tree is on `feat/issue3-proxy-chain-env` = main; the builder
may switch it). Live check after deploy: keyed + x402 query each return a title, a watch URL with `&t=`, and
`start_seconds`; the dashboard still renders citations.

**Shape note (builder, 01:02Z, accepted):** the import header is four lines (`Content:`, `URL:`, `Type:`,
`Segment: <start> - <end>`), not three; P1 parses Content/URL/Segment with the optional Type line and strips
all of it. Only the first partition of a split segment carries the header; the rest take the row title +
cache start path. Lead: keep the parsed `Type` value in the struct, unused, for the later R4 ruling.

**R7 (lead, 01:05Z, builder flag 4, rework):** header `Segment` values are emitted as `start_seconds` /
`end_seconds` / `&t=` only when the header `Type` is a video source; uploads and urls get title, `source_id`
and the header URL only. Flags (1)–(3) accepted (`&t=` on row URLs; `memoryDocumentId` on the internal widget
`sources` only; a header watch URL is a video URL even without a matching row).

## 8. P1 closed (lead, 2026-10-19 01:35Z)

rag-widget `feat/issue13-citation-locators` @ `90fe96c` (P1 `12c8a20` + R7 `90fe96c` on `main` `0c4383b`; 4 files,
`src/services/v1/v1QueryService.ts`, `widgetService`, tests). Reviewer (fresh pinned worktree after the host
restart): jest 1849 passed / 13 skipped / 0 failed, lint 0/1168, build 0, boundary checks pass. Lead's
independent run (throwaway worktree): same jest numbers, lint clean, `tsc --noEmit` clean. One rework (R7,
builder-flagged, planner-proven). **Closed.** Not verified: live. Deploy = api-service image from this head
(no migration, no config), then live checks: keyed + x402 query citations carry title, `&t=` URL and
`start_seconds`; the dashboard still renders citations. Branch unmerged/unpushed.

Host note: the 2026-10-18 20:11 CDT kernel panic (verified panic report) came from overlapping jest runs across
seats; a host resource rule is now in CLAUDE.local.md (one verify at a time, `--maxWorkers=2`).

## 9. Deployed P1, partial pass; R8 rework (lead, 2026-10-19 01:50Z, owner "deploy")

Image `llmexpert.local/api-service:latest` from `90fe96c` (clean worktree; Docker Desktop had to be restarted after
the host reboot), running `sha256:1eaa3a56…`, rollback tag `api-service:pre-issue13` (= `e3ef71f2…`). Key
`issue13-live` seeded on the fixture user (deactivated after the rework check).

| check | result |
|---|---|
| keyed collection query `b9d2edf4` | **title** "Me at the zoo", **source_id** = video uuid `81b8b91b…`, **locator.url** `…watch?v=jNQXAC9IVRw&t=0`, `start_seconds 0` — pass; **snippet still begins with the import header** (`﻿` BOM + `Content: … URL: …`) — R2 not met live |
| keyed channel query `cc29b8c3` | title "Ship your first Managed Agent", source_id video uuid, url (no `&t=`: legacy import, no segment) — pass; snippet header present — same defect |
| x402 query from the throwaway buyer | **not run**: the buyer key file lived only in the session scratchpad under `/private/tmp`, which macOS cleared on the panic reboot. Buyer `0xeDba…8fcC` (0.70 USDC mainnet, ~19 Sepolia USDC) is unrecoverable. A replacement key now lives at `~/.config/llmexpert/x402-buyer.env` (mode 600, never printed), address `0xE21e8E9065208db7C3504374d731dD7D88050bA8`, unfunded; funding is the owner's call |
| dashboard renders citations | owner smoke requested |

Kept deployed: strictly better than before (titles, ids, urls present; snippet unchanged from the prior state).
**R8 (rework):** strip the header when preceded by a BOM/whitespace; test with `﻿`. Lesson recorded: throwaway
secrets go under `~/.config/llmexpert/`, never the scratchpad.

## 10. R8 deployed; P1 live pass (lead, 2026-10-19 01:58Z)

`cb521fb` (R8: parse and strip the header after a BOM; builder found the parse itself failed on the BOM, so §9's
title/url came from the Video-row + cache fallback). Reviewer: 1851/13/0 with `--maxWorkers=2`; lead: same, lint
clean, tsc clean (sequenced, one at a time). Image from `cb521fb`, running `sha256:c25bb42a…` (rollback tag
`pre-issue13` unchanged).

| check | result |
|---|---|
| keyed collection `b9d2edf4` | **pass** — title "Me at the zoo", source_id video uuid, snippet starts at the passage ("Spoken Words: Alright, so here we are…"), `url …&t=0`, `start_seconds 0`, `end_seconds 19` |
| keyed channel `cc29b8c3` | **pass** — title "Ship your first Managed Agent", snippet starts at the passage, `url …watch?v=19HDQ9HppOA&t=2176`, `start_seconds 2176.4`, `end_seconds 2224.2` |
| x402 path | **not verified** (no funded buyer; same mapper code as the keyed path) |
| dashboard citations render | owner smoke requested |

Key `issue13-live` deactivated, plaintext deleted. **P1 done.** P2 (chat-copilot: structured citation fields +
write partitions without a BOM, §4.2) is cleared to plan/build next; branch `feat/issue13-citation-locators` @
`7dad2c1` (code `cb521fb`) unmerged/unpushed.

## 11. P2 closed (lead, 2026-10-19 03:30Z)

chat-copilot `feat/issue13-citation-fields` @ `d2934ef` (one commit on `main` `08d6e95`, 8 files): `CitationSource`
gains `documentId, contentId, contentTitle, contentUrl, startSeconds, endSeconds` from the partition tags at both
construction sites (`AgentMemoryPlugin.cs:278`, `KernelMemoryRetriever.cs:315`), additive JSON; the import writer
uses `new UTF8Encoding(false)` (`TranscriptImportController.cs:291`) so new partitions carry no BOM (existing ones
keep it; P1 tolerates both; no re-ingest). Builder: build 0/564, tests 84 passed / 1 skipped / 0 failed (14 new).
Reviewer (single-node, after an interrupted first build caused by the builder killing idle MSBuild nodes — recorded,
not a code failure): 0 errors / 563 warnings, 84/1/0, cleared. Lead's independent run (throwaway worktree,
`-m:1`, sequenced): 564 warnings / 0 errors, 84/1/0; BOM-free writer confirmed by reading the line. **Closed.**
Not verified: live. Deploy = chat-copilot-webapi image from `d2934ef` (scale 0 → 1), rollback tag `pre-issue13-p2`;
live check: a fresh import's partition has no BOM and a keyed query cites with the structured fields (no fallback
needed), dashboard still renders citations. Awaiting the owner's "deploy".

## 12. P2 deployed; live pass; #13 closed (lead, 2026-10-19 14:25Z, owner "deploy")

Image `llmexpert.local/chat-copilot-webapi:latest` built from a throwaway worktree at `abd85ce` (code `d2934ef`,
`docker/webapi/Dockerfile`, linux/amd64), pushed with `k3s-push-image.sh`, rolled with scale 0 → 1 (RWO PVC);
running config `sha256:1d0ec306…`. Rollback tag `chat-copilot-webapi:pre-issue13-p2` (= the prior `2ec2259d…`).
Key `issue13-p2-live` seeded on the fixture user; deactivated after, plaintext deleted (lived under
`~/.config/llmexpert/`, never the scratchpad).

| check | result |
|---|---|
| chat-copilot persisted citation, existing collection `b9d2edf4` (direct in-cluster call, `Authentication__Type=None`) | **pass** — `documentId content_81b8b91b…_000`, `contentId 81b8b91b…`, `contentTitle "Me at the zoo"`, `contentUrl …watch?v=jNQXAC9IVRw`, `startSeconds 0`, `endSeconds 19` alongside the legacy `link/sourceName/snippet`; snippet still carries the old partition's BOM (expected: no re-ingest) |
| fresh import without a BOM | **pass** — `POST /v1/transcribe` (jNQXAC9IVRw, title `issue13-p2-bom-check`, $0.10, job `3f0d02ae` completed) created collection `7b6060ae…`; the Qdrant point in `cc-42e73aa9…-7b6060ae…-default` has payload text starting `Content: Me at the zoo` (no `﻿`); chat-copilot's citation snippet from it starts `Content: …` with the structured fields populated |
| keyed `/v1` query, old and new collection | **pass** — one citation each: title, `source_id` video uuid, snippet starts at the passage, `locator.url …&t=0`, `start_seconds 0`, `end_seconds 19` (P1 mapper unchanged, now fed by the new webapi) |
| dashboard renders citations | owner smoke requested (not run by the rig) |
| x402 path | **not verified** (buyer unfunded; same code path) |

Observation (pre-existing, not P2): on the first kernel creation for a new context the webapi logs
`Failed to create collection …-default` right after `Created new collection …` — a second create attempt against
the collection the import just made. Harmless; noted for a later issue if it recurs as a real failure.
Side effect: one more collection row (`issue13-p2-bom-check`) on the fixture user — the #14 dashboard case.

**#13 closed.** Unmerged/unpushed until the owner's "push": rag-widget `feat/issue13-citation-locators` @ `7dad2c1`
(code `cb521fb`), chat-copilot `feat/issue13-citation-fields` @ `abd85ce` (code `d2934ef`).

Pushed 2026-10-19: rag-widget main `7dad2c1`, chat-copilot main `abd85ce`, platform main `6f3cdd6`.
