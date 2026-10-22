# Issue #43: audio/video upload for every account (rag-widget)

**Owner's word (2026-10-22):** "make audio video upload for everyone."

**Repo / branch:** rag-widget, `feat/issue43-media-upload-all` off `origin/main` @ `25090a4` (= live).

## Today

- The media upload page `/upload` and `/library` are admin-only: `App.tsx:1001,1016` redirect non-admins to `/dashboard`, and the sidebar hides them. Every customer account is `role = user`, so no customer can upload audio or video.
- The API already accepts uploads from any signed-in user: `POST /api/uploads` is `requireAuth`, not admin.
- #34 P3 already built media upload charging:
  - the binding quote dialog;
  - `fast` priced at standard ($0.01/min), `accurate` at Whisper ($0.03/min);
  - the duration probe, which refuses an unreadable length;
  - a refund on failure.
- #38 made uploads stream to disk with a 100 MB cap.

## Intent and done

- Any signed-in account can open Upload and Library from the sidebar, upload audio or video (≤ 100 MB), see the price, process it, and use the result like any other content.
- **Isolation:** each user sees only their own uploads, in the library, search, stats, `GET /api/uploads/:id`, transcripts and audio paths. This was admin-only until now, so per-user scoping has to be verified, not assumed. Add tests: user A cannot list, read, process or delete user B's uploads.
- **Which surfaces:** decide whether media can also be added from Widget content (today that offers URL, document and YouTube) or only from the Upload page. Recommend the smallest change that lets a customer get an uploaded talk into a widget's knowledge, and show the path in screenshots.
- **Bars:**
  - jest full run, 0 failed
  - lint 0 errors, warnings ≤ 1102
  - tsc 0, build 0
  - screenshots of the sidebar, the upload with its price dialog, and the library, as a regular user at desktop and phone width

## Must answer before building (the dog's size)

**Real cost per minute for an upload:**
- A YouTube "standard" minute is cheap because it uses captions.
- An uploaded file has **no captions**, so even `fast` needs real speech-to-text.
- Find which engine `fast` and `accurate` uploads actually run (youtube-video-transcriptor path, model, provider) and its cost per audio minute.
- If `fast` at $0.01/min costs more than it earns, **stop and report**. Pricing is the owner's call, via the lead.

## Hard stops

The CLAUDE.md list applies: no push, deploy or real-DB write. Escalate a discovery that changes the owner's decisions.

## §1 Planner: the dog's size (read-only at rag-widget `25090a4` and youtube-video-transcriptor `3256da2`, 2026-10-22 20:5xZ)

### 1.1 Cost per minute: the margin is fine

- **The engine:** the transcriptor runs Whisper on Replicate, per 300-second chunk. It uses one of these, chosen by `model_type`
  (`cloud-vm-processor.py:148-178`):
  - **`fast`** = `vaibhavs10/incredibly-fast-whisper` (`FAST_WHISPER`, `base/youtube-video-transcriptor.yml:105-106`);
  - **anything else** = `openai/whisper` (`OPENAI_WHISPER`). The prod default is `DEFAULT_MODEL_TYPE: "openai"`
    (`overlays/production/gcp-config.yaml:41`).
- **Cost,** from the lead's `PRICING_COST_ANALYSIS.md` §2 (Replicate model pages fetched 2026-10-19; the owner's Replicate invoice is
  authoritative):
  - incredibly-fast-whisper is about $0.0043 per run (one per 5-minute chunk), so **about $0.0009/min on long audio, and at most about
    $0.0043 for a short file**;
  - openai/whisper is about $0.0017 per run, so **about $0.0004/min**;
  - an uploaded file costs the same as YouTube Whisper. There are no captions, but the live YouTube path never used captions either
    (issue #3), so nothing changes there.
- **Against the price:** `fast` → $0.01/min and `accurate` → $0.03/min (#34 R6) is a **2×–10× and 7×–75× margin**. Nothing to stop on.
- **One mismatch for later:** an upload's `fast`/`accurate` would have to map to the transcriptor's `fast`/`openai`. That is moot
  until 1.2 is fixed.

### 1.2 STOP: audio and video uploads have no processor

The owner's decision assumed media upload works and is only hidden behind admin. **It does not work end to end.**
- **Dashboard media uploads** publish to `UPLOAD_PROCESSING_TOPIC` (`uploadService.ts:360-377`). **Widget-content media** does the same
  (`contentSourceService.ts:529-541`: anything that isn't youtube or url goes to the upload topic).
- **The only subscriber on that topic in our config is api-service's `documentPubSubHandler`** (`overlays/production/kustomization.yaml:256-260`,
  `gcp-config.yaml:28`). It **nacks every non-document format**, with the comment "this message is for the audio/video transcriptor
  service" (`documentPubSubHandler.ts:145-151, 214-217`).
- **The transcriptor subscribes only to `video-processing-requests-prod-sub`** (`base/youtube-video-transcriptor.yml:45-49` →
  `TRANSCRIPTION_SUBSCRIPTION`). Its code has no upload handling at all: no `upload_id`, `filePath` or upload topic.
- **So a media upload's message is nacked and redelivered until the topic's retention drops it, and it is never transcribed.**
- **#34 P3 charges for it anyway.** The debit happens before publish (`uploadService.ts:343`), and the refund runs only on a failure
  status (R22), **which never comes**. Opening Upload to every account as asked would take $0.01–0.03/min from customers for nothing.
- **Exposure so far:** none. Production has had 0 uploads, and the page is admin-only.
- **Not verified:** the live cluster's subscriptions (no kubectl). It is possible something outside these manifests consumes the
  topic. The lead can check with `gcloud pubsub subscriptions list --filter=topic:upload-processing-requests-prod` (read-only).

### 1.3 What it would take (planner proposal; the owner decides through the lead)

- **Option A, the smallest real fix: route media uploads into the existing transcriptor path.**
  - For an audio or video upload, publish to `video-processing-requests` with:
    - `video_url` = a short-lived **signed GCS URL** of the stored file;
    - `model_type`: fast → `fast`, accurate → `openai`;
    - `correlation: {upload_id}` or `{content_source_id}`.
  - Then teach the completion and status paths to route by `upload_id`. `transcriptMemoryService` already routes
    `content_source_id`; uploads would need the same.
  - **Unknowns to settle before building:**
    - whether the transcriptor's downloader (yt-dlp) accepts a plain HTTPS GCS URL. That needs a probe, or a small transcriptor
      change, which is the transcriptor repo and outside rag-widget;
    - how its status messages (keyed by `video_id`) map to an upload row.
  - **Effort:** medium, possibly 2 repos.
- **Option B: ship #43 for documents only first, and hide audio/video upload** (fileFilter and UI) until A lands. Small, safe now.
- **Either way, before anyone can upload media:** media processing must not charge until a consumer exists. Today's code would debit an
  admin who tried.

**Recommendation:** B now, so every account gets Upload and Library for documents, with isolation tests, as planned for #43. Then A
as its own issue, including the yt-dlp-on-GCS-URL probe. If the owner wants media in #43 itself, it becomes an A-sized packet across
two repos.

## §2 Owner decision (2026-10-22, via the lead)

- **Option B approved.** #43 ships Upload and Library for **documents** to every account, with isolation tests. Audio and video upload stay hidden (fileFilter and UI) and **cannot be charged** until a consumer exists.
- Option A (route media to the transcriptor) is 44 (https://github.com/randallgann/llmexpert-platform/issues/44).
- Lead's check (gcloud, project rag-widget): `upload-processing-requests-prod` has exactly one subscription, `upload-processing-requests-prod-sub` (pull). No push endpoint and no other consumer, which confirms §1.2.
