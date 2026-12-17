# 01. A YouTube URL becomes a timestamped answer

*For a developer who has read [the tour](./00-tour.md). This is §2.1 and §2.2 of the tour at full depth: one URL in, one answer out that
opens the video at the second it was said. Four services, both stores, one Google Cloud hop.* Pinned heads (read 2026-12-11):
rag-widget [`c3cbbbd`](https://github.com/randallgann/rag-widget/tree/c3cbbbddfa827ad1d234d6053c4181797d315506), worker
[`f1f775e`](https://github.com/randallgann/video-processing-service/tree/f1f775e573c991c6d19d5b632aa1ee69e9180109) (local folder
`youtube-video-transcriptor`), chat-copilot `62c9466` (private repo; the links open only with access, the paths work in a local clone).

```mermaid
%% Source: docs/learn/diagrams/01-url-to-answer.mmd
sequenceDiagram
    autonumber
    participant D as Dashboard (browser)
    participant API as api-service
    participant PG as PostgreSQL
    participant PS as Pub/Sub
    participant W as transcriptor worker
    participant GCS as Cloud Storage
    participant CC as chat-copilot-webapi
    participant Q as Qdrant
    participant V as Widget / Talks page

    D->>API: POST /api/channels {channel URL}
    API->>PG: channels row + videos rows (YouTube Data API list)
    D->>API: POST /api/channels/{id}/quote, then /process {videoIds, quote_id}
    API->>PG: ingest_jobs row, debit balance (row lock)
    API->>PS: publish video-processing-requests (one message per video)
    PS-->>W: streaming pull (requests-prod-sub)
    W->>W: captions first, else yt-dlp audio, 5-min chunks, Whisper on Replicate
    W->>GCS: transcript JSON (60-second windows)
    W->>PS: progress, then completion result
    PS-->>API: progress to videos.processing_status, WebSocket to dashboard
    PS-->>API: result to download transcript from GCS
    API->>CC: POST api/memory/import-content {userId, channelId, segments[]}
    CC->>Q: one document per segment: embed (OpenAI) + upsert into cc-{userId}-{contextId}-default
    V->>API: question (widget message or POST /api/public/search/talks)
    API->>CC: POST chats/{id}/messages (+ contentIds restriction)
    CC->>Q: cosine search, minRelevance 0.3, tags start_time/end_time
    CC-->>API: answer + citations (link, snippet, StartSeconds)
    API-->>V: answer + sources[].locator.url = watch?v=ID&t=floor(start)
```

## 1. The request

A signed-in owner pastes a channel URL in the dashboard. Two calls: `POST /api/channels/validate`
([`channelRoutes.ts:26`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/channelRoutes.ts#L26)) checks the URL and shows the channel, then `POST /api/channels`
([line 40](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/channelRoutes.ts#L40)) creates it. [`createChannel`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/channelController.ts#L179)
takes `channelDetails`, an optional `folderId` and a `channelType` ([line 181](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/channelController.ts#L181)),
checks the folder belongs to the user ([line 235](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/channelController.ts#L235)) and hands the YouTube Data API key ([line 227](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/channelController.ts#L227)) to [`channelService.createChannelWithMetadata`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/channelController.ts#L280), which writes one `channels` row ([`channelService.ts:89`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/youtube/channelService.ts#L89)) and one `videos` row per listed video ([line 197](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/youtube/channelService.ts#L197)), each `processing_status = 'pending'` ([`init.sql:163`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L163)). Nothing is transcribed yet.

Transcription is a second, priced step. `POST /api/channels/{id}/quote` ([line 68](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/channelRoutes.ts#L68)) prices
the selected videos by duration and stores a binding quote in Redis; `POST /api/channels/{id}/process`
([line 75](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/routes/channelRoutes.ts#L75)) hands the quote id to
[`ingestJobService.acceptExisting`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/ingest/ingestJobService.ts#L1056), which spends the quote once
([line 1094](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/ingest/ingestJobService.ts#L1094)), opens a transaction
([line 1105](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/ingest/ingestJobService.ts#L1105)), creates the `ingest_jobs` row
([line 1108](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/ingest/ingestJobService.ts#L1108)), claims the selected pending videos, and debits the owner's balance under
the user row lock ([line 1146](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/ingest/ingestJobService.ts#L1146)) before commit. Money moves before any work is queued; a
video that later fails is refunded, once.

The same URL can enter through `/v1` (`POST /v1/transcribe`, the `transcribe` MCP tool, or a keyless x402 call). That entrance parses and
expands the URL itself ([`parseYouTubeUrl`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/youtube/urlResolver.ts#L134),
[`resolveChannel`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/youtube/urlResolver.ts#L350)), skips Shorts under 180 s
([line 89](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/youtube/urlResolver.ts#L89)) and joins the pipeline at the same `videos` rows.

## 2. The hop to the worker

[`queueVideosForProcessing`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcessor.ts#L24) runs per video. First it asks the **transcript cache**
whether this YouTube id was already transcribed for anyone ([`claim`, line 87](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcessor.ts#L87)); a hit
([line 92](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcessor.ts#L92)) skips the worker entirely and queues an import from the cached transcript
([line 101](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcessor.ts#L101)). Otherwise it publishes
([line 134](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcessor.ts#L134)) through
[`pubSubService.publishVideoProcessingMessage`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/messaging/pubSubService.ts#L77) to the topic
`video-processing-requests-prod` ([`gcp-config.yaml:10`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/gcp-config.yaml#L10)).

**The message** is JSON with `video {id, url, title, duration}`, `channel {id, name}`, `user {id}`, an optional `quality`
(`standard` = captions first, `whisper` = always Whisper; [line 93](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/messaging/pubSubService.ts#L93)) and `language`,
`model_type` ([line 119](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/messaging/pubSubService.ts#L119)), a `correlation {video_id, job_id}`
([line 122](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/messaging/pubSubService.ts#L122)) and a `storage` block naming the output bucket and prefix
([line 123](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/messaging/pubSubService.ts#L123)). The worker reads the URL, the database video id and the correlation back
out ([`cloud-vm-processor.py:1346`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1346), [1354](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1354),
[1359](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1359)). There is one publisher and one subscriber; the worker never touches PostgreSQL for this path.

**Failure and duplicates.** Pub/Sub redelivers an unacknowledged message. The worker counts deliveries
([`DEFAULT_MAX_DELIVERY_ATTEMPTS = 5`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L75)), acks on success ([line 1321](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1321))
and nacks a retryable failure ([line 1826](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1826)); past the cap it publishes `failed` and acks, so a poison
video cannot loop. On the API side every status message is checked against the attempt that is actually in flight
([`isFromEarlierAttempt`, `videoProcStatusSubscriber.ts:269`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcStatusSubscriber.ts#L269)), so a late
message from a retried run cannot overwrite a newer one. Two real stories live here:

- **The stale-job sweep (ISSUE_8).** A transcript could succeed and the import never run, leaving the video `processing` forever. The
  sweep ([`staleVideoSweep.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/staleVideoSweep.ts#L40)) runs every 10 minutes under a Postgres advisory
  lock ([line 102](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/staleVideoSweep.ts#L102)) and fails and refunds a video stuck in an import stage for 30
  minutes, or in any stage for 180 ([line 120](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/staleVideoSweep.ts#L120)). The packet's erratum: the first
  version keyed on a stage only the Whisper path published, so captioned videos were missed until `captions` at progress 90 was added
  ([line 43](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/staleVideoSweep.ts#L43)).
- **Fail fast before spending (hotfix and T2).** The worker refuses a video over `MAX_VIDEO_DURATION_SECONDS` (14400)
  before any download or Replicate call ([`check_duration`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1241)), and a caption attempt is capped at one
  try instead of walking the whole proxy pool for three minutes first (`HOTFIX_CAPTIONS_FAILFAST.md`).

## 3. Transcription

The worker image's entry point is [`cloud-vm-processor.py`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/Dockerfile#L41); it opens a streaming pull on `SUBSCRIPTION_ID`
([line 55](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L55), set to `video-processing-requests-prod-sub` by
[`gcp-config.yaml:19`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/kubernetes/overlays/production/gcp-config.yaml#L19)) and handles up to ten messages at once. Per message,
[`process_message`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1324):

1. **Captions first** for `standard` quality ([line 1418](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1418)):
   [`fetch_captions`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/captions.py#L243) asks yt-dlp for the video's caption track, prefers a human track in the requested language
   over a machine translation ([`pick_track`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/captions.py#L116)), converts YouTube's json3 cues to timed segments and de-duplicates
   the rolling overlaps ([`dedupe_rolling`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/captions.py#L173)). No audio is downloaded and nothing is paid.
2. **Whisper fallback.** With no usable track, yt-dlp downloads audio with the bitrate capped at 64 kbps
   ([`ytdlp_opts.py:209`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/ytdlp_opts.py#L209)): the proxy bills per gigabyte and Whisper resamples to 16 kHz mono anyway, so a
   higher bitrate bought nothing (ISSUE_18 cut a 308-video batch from an estimated 5.7 GB to about 2). ffmpeg splits the audio into
   five-minute chunks ([line 1537](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1537), [`CHUNK_LENGTH_SECONDS`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L61)), the
   chunks go to the temp bucket ([line 1562](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1562)), Replicate's Whisper transcribes them in parallel
   ([`transcribe_chunks_parallel`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L832)), and the pieces are re-offset and merged
   ([`combine_transcription_results`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L886)).
3. **Why there is a proxy chain.** YouTube rate-limits and bot-checks datacenter IPs; from the VM, every caption fetch through the
   first proxy pool got 429 or a bot check (T2 §26, "captions-first needs a residential proxy plan"). [`proxy_chain.py`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/proxy_chain.py#L69)
   holds an ordered list of providers with per-provider concurrency, a 300 s cooldown and IP pinning per attempt
   ([`ytdlp_opts.py:30`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/ytdlp_opts.py#L30)), with state in a file so a cooldown learned by one yt-dlp subprocess outlives it. Both the
   caption fetch and the audio download go through the same options ([`ytdlp_opts.py:2`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/ytdlp_opts.py#L2)), and credentials are
   redacted from every yt-dlp line ([`redact`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/proxy_chain.py#L54)).
4. **Output.** Either path ends in [`window_segments`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/captions.py#L43): the timed segments are grouped into 60-second windows
   ([`WINDOW_SECONDS`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/captions.py#L18)) so captions and Whisper produce byte-identical transcript JSON. It is uploaded to the output
   bucket under `{message_id}/results/` ([`upload_results`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1155)), progress is published along the way, and
   [`publish_completion_result`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/cloud-vm-processor.py#L1042) sends `status`, `transcript_location`, `transcript_source`
   (`captions` or `whisper`) and the correlation back on the results topic.

## 4. Chunks and vectors

Two subscribers in api-service consume what the worker publishes. [`videoProcStatusSubscriber`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcStatusSubscriber.ts#L97)
reads the progress topic and updates `videos.processing_status` and `processing_stage` ([`init.sql:160`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L160)),
broadcasting each change to the dashboard over WebSocket ([`handleMessage`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/processing/videoProcStatusSubscriber.ts#L155)).
[`transcriptMemoryService`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L291) reads the results topic, ignores anything
that is not `completed` with a location ([line 325](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L325)), downloads the
transcript JSON from the bucket ([line 1201](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L1201)) and calls
[`importTranscriptForVideo`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L761).

**Naming the collection.** The import resolves the video's channel to a knowledge context
([`resolveForChannel`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/context/knowledgeContextResolver.ts#L433)): a channel in a folder uses the folder's slug, otherwise
its own id ([lines 380–384](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/context/knowledgeContextResolver.ts#L380-L384)). The Qdrant collection is then
[`collectionName`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/context/knowledgeContextResolver.ts#L162) = `cc-{userId}-{contextId}-{type}`, and rag-widget never
sends that string across: it posts the raw `(userId, contextId)` pair and chat-copilot rebuilds the same name with
[`GetCollectionNameString`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Services/QdrantCollectionManager.cs#L70). The two functions must stay byte-identical, which is why
renaming a collection by hand is forbidden in this project: the name is derived state, not a stored key, and `channels.qdrant_collection_name`
([`init.sql:1087`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/database/init.sql#L1087)) only mirrors it. [`WIDGETS_VS_CHANNELS.md`](../../WIDGETS_VS_CHANNELS.md) explains why
channels and widgets share this one template; its resolver rules match the code above, but the three hand-duplicated resolvers it
describes have since been replaced by the single `knowledgeContextResolver`, so read its "Current state" section, not the older paths.

**The import call.** The request body carries `userId`, `channelId` (the raw contextId), `contentId` (the video), `sourceType: 'youtube'`
and the segments as `{text, startTime, endTime}` ([lines 793–802](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L793-L802)),
posted to [`api/memory/import-content`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/transcription/transcriptMemoryService.ts#L1332). In chat-copilot,
[`TranscriptImportController`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L214) ensures the collection exists
([line 247](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L247)), then for each non-empty segment builds a document id
`content_{contentId}_{i:000}` ([line 276](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L276)), a text body with a four-line
header (content, URL, type, segment times) above the words, tags it with `content_id`, `content_url`, `start_time`, `end_time`
([lines 309–314](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L309-L314)) and `timestamp_position`
([line 331](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L331)), and hands it to Kernel Memory with the steps
`extract, partition, gen_embeddings, save_records` ([line 305](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Controllers/TranscriptImportController.cs#L305)).

So "a chunk" has two layers. The worker's 60-second window is the unit the citation points at; Kernel Memory may partition a long window
into more than one point, each embedded with `text-embedding-ada-002` and upserted into Qdrant with the same tags. One segment, one
document, one or more vectors. [`SK_QDRANT_DATA_FLOW.md`](../../SK_QDRANT_DATA_FLOW.md) draws the point shape; note that its
`video_{id}_{i}` document ids belong to the older `import-transcript` route, while this path uses `import-content` and `content_` ids.

## 5. The question

The widget half is §2.1 of the tour; here is what happens inside the chat service. The widget message or the Talks page's
`POST /api/public/search/talks` ([`postPublicSearch`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/api/controllers/publicSearchController.ts#L131)) becomes one
`POST chats/{id}/messages` to chat-copilot, with a `contentIds` list when the caller restricted the search to named videos.

1. **Retrieve before the model speaks (ISSUE_2).** On the agent path the model used to decide whether to search at all, and three of five
   phrasings never did: a paid answer could ignore the collection. Now [`ChatCopilotAgent`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/ChatCopilotAgent.cs#L110)
   pre-retrieves with the server-trusted ids ([`PreRetrieveMemoriesAsync`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/ChatCopilotAgent.cs#L137)) before the agent
   is created, and the agent can still call `SearchMemories` itself.
2. **The search.** [`SearchMemoriesAsync`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/AgentMemoryPlugin.cs#L85) runs Kernel Memory's cosine search on
   `cc-{userId}-{contextId}-default` with `minRelevance 0.3` and no result cap ([line 254](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/AgentMemoryPlugin.cs#L254)),
   one `content_id` filter per allowed video, ORed ([`ContentIdFilter`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Plugins/Chat/ContentIdFilter.cs#L26)). Every returned
   partition becomes a [`CitationSource`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Models/Storage/CitationSource.cs#L81) whose `StartSeconds` is read from the
   `start_time` tag ([line 92](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Models/Storage/CitationSource.cs#L92)); they accumulate in `LastCitationMap`
   ([line 34](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/AgentMemoryPlugin.cs#L34)) and are attached to the bot message
   ([`ChatCopilotAgent.cs:437`](https://github.com/randallgann/llmexpert-chat-service/blob/75825a03c71f1b5450e9c65a91e7d30c74588245/webapi/Agents/ChatCopilotAgent.cs#L437)).
3. **From citation to deep link (ISSUE_13).** rag-widget reads the persisted message's citations back
   ([`fillFromPersistedMessage`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/widget/widgetService.ts#L469) for the widget, the same shaping in
   [`v1QueryService`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L483) for `/v1` and the Talks page). The bug the packet fixed: a regex expected
   `video_…` document ids, so no citation ever matched and every `locator` was empty. Now the `content_` id is parsed from the Kernel
   Memory link, the header is stripped from the snippet, citations below 80 % of the top score are dropped
   ([line 483](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L483)), and the URL gets `&t=<floor(start_seconds)>`
   ([`withStart`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L128), [line 134](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L134); assembled at
   [line 548](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/v1QueryService.ts#L548)). When the message carries no start, the transcript cache's segment starts are
   read instead ([`citationLocator.ts:55`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/citationLocator.ts#L55)).
4. **Rendering.** The embedded widget prints each source as a link ([`message-list.ts:44`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/widget-vanilla/src/ui/message-list.ts#L44));
   the Talks page shows thumbnail, title, snippet and the `m:ss` of `start_seconds`
   ([`talks/index.tsx:407`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/talks/index.tsx#L407), [line 420](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/views/talks/index.tsx#L420)). Clicking opens YouTube
   at that second.

## 6. Try it

No account. The Conference Talks collection is public (the 2026 conference talks; the page lists the conferences), and every stage of the retrieval half is visible
from a terminal. Anonymous web calls have a free allowance of 10 per address per day; each response tells you what is left.

1. **What is there.**
   ```bash
   curl -s https://llmexpert.io/api/public/search/talks/meta | python3 -m json.tool | head -40
   ```
   Expect `count` (the current number of talks), the conferences with their counts, the filter values, and example questions.
2. **Ask, and read the locator.**
   ```bash
   curl -s -X POST https://llmexpert.io/api/public/search/talks \
     -H 'Content-Type: application/json' \
     -d '{"question":"What did speakers say about running Kubernetes on a single node?"}' \
     | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["answer"][:300]); c=d["citations"][0]; print(c["title"]); print(c["locator"]); print(d["allowance"])'
   ```
   Expect an `answer`, `citations[]` each with `title`, `snippet` beginning `Spoken Words:` (the worker's window text, [`captions.py:92`](https://github.com/randallgann/video-processing-service/blob/f1f775e573c991c6d19d5b632aa1ee69e9180109/captions.py#L92)), `score`,
   `facets.conference`, and `locator: {url: "https://www.youtube.com/watch?v=<id>&t=<seconds>", start_seconds, end_seconds}`; and
   `allowance: {kind: "anon", limit: 10, remaining: 9}`. On 2026-12-11 this returned a KubeCon EU talk at `&t=851` with
   `start_seconds: 851.3`: the floor from §5.3, the window start from §3.4.
3. **Open the link.** Paste `locator.url` into a browser. YouTube starts at that second; the snippet's words are what is said next.
4. **The same thing with a UI.** Open `https://llmexpert.io/talks?q=How+do+teams+run+LLM+inference+on+Kubernetes%3F`. The question runs
   on arrival. After the answer streams, five citation cards follow; each has an "Open at m:ss" link whose `href` is that
   citation's `locator.url`, so a card's timestamp is exactly the `&t=` of step 2. Add `&conference=kubecon-eu` to restrict the search: that is the
   `contentIds` list of §5 at work, resolved from the facet by the Talks adapter.
5. **The metered entrance.** `POST https://llmexpert.io/v1/search/talks` with the same body and no API key answers while a small
   per-address free allowance lasts. The `answer` and `citations` fields match the web search's; the envelope differs (`matched`,
   `session_id` and `usage`, no `allowance`). The allowance is kept in Redis by [`publicAllowance.ts`](https://github.com/randallgann/rag-widget/blob/c3cbbbddfa827ad1d234d6053c4181797d315506/src/services/v1/publicAllowance.ts); once it is spent the call
   answers 402 with an x402 `PaymentRequired` document naming the price in USDC. Nothing is charged for reading the 402.
6. **The ingest half** needs money or a key, so it is not in this list. Its evidence is in the packets: the worker log lines, the
   `transcript_source` on the completion, the sweep's failures and refunds (`T2_P1_DEPLOY_CHECKLIST.md`, `ISSUE_8_STALE_JOB_SWEEP.md`,
   `TALKS_COLLECTION_PLAN.md` §10 for how the talks were ingested).

## 7. What we would do differently

Three notes the packets record, not invented here.

1. **Captions-first was shipped before it could work from the VM.** T2 §26: every caption fetch through the datacenter proxy pool got a 429
   or a bot check, so "every `standard` sale still costs Whisper" until a residential egress existed. The proxy chain, the one-attempt
   hotfix and the bitrate cap are all consequences of discovering that after deploy. Check the egress before building the feature that
   depends on it.
2. **Citations were decorative for weeks.** ISSUE_2 found answers that never read the collection; ISSUE_13 found that even when they did,
   `locator` was always `{}` because a regex matched an id format no longer produced. Both were invisible to the test suite and found by
   reading live responses. A contract test on the public response shape, run against the live site, would have caught both.
3. **A sweep that watched the wrong stage.** ISSUE_8's first version keyed on `transcription_completed`, a stage only the Whisper path
   publishes; captioned videos stuck at `captions` were missed until the erratum. When two code paths must converge, verify the
   convergence with both inputs, not the one that was easier to produce.

Related, from the same packets: a throwaway buyer key kept only in a session scratchpad was lost in a host reboot (ISSUE_13 §9), and a
plan prescribed `logger.warning` for a file that has no logger (ISSUE_18 §6). Small, and both now recorded as rules.

To render this page with its diagram: `./diagram-viewer/serve.sh`, then `http://localhost:8000/diagram-viewer/?src=../docs/learn/01-url-to-answer.md`.
