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

## §3 Plan for option B: documents-only Upload and Library for every account (planner, read-only at `25090a4`, 2026-10-22 21:0xZ)

### 3.1 Facts

- **The admin gate is client-only.**
  - `App.tsx:903` (`isAdmin`) redirects non-admins at `:1001` (`/upload`) and `:1016` (`/library`).
  - `DashboardLayout.tsx:54-55` marks Upload and Library `adminOnly`, and they are filtered at `:103`.
  - The APIs (`app.ts:360-362`: `/api/uploads`, `/api/folders`, `/api/library`) have only `validateAuth0Token, requireAuth`.
- **Every endpoint those pages call is already scoped to the caller** (all resolve `user.id` from the token):
  - uploads list, search, stats, get, delete, quote and status: `where {…, userId}` (`uploadService.ts:236,270-273,430-438,458`);
  - library list, stats and search: `WHERE (user_id = :userId OR parent_id IN (SELECT id FROM channels WHERE user_id = :userId))`
    (`libraryController.ts:95-97,171-173,276-278`);
  - folders: `userId: user.id` throughout `folderController.ts`.
  - **Not yet tested:** no test covers isolation.
- **Gaps that matter once every account can reach this:**
  1. **Cross-user path trust in widget content.** `POST /api/widgets/:widgetId/content/upload` (`contentController.ts:251`
     `addUpload`) checks widget access, but **takes `gcsPath`, `mimeType` and `format` from the client unchecked** (`:26-41`). A user
     could point their widget at another user's stored file, and the document processor would ingest it.
  2. **Media is accepted end to end:**
     - `upload.ts` `fileFilter` merges audio and video into `supportedFormats` (`:29-42,48`), and `uploadService.ts:26-29` has a duplicate
       list;
     - `startProcessing` charges media (`:342-344`);
     - widget `createUploadContent` charges a non-document `format` as media (`contentBilling.ts:97`), from a client-sent `format`;
     - the UI defaults (`upload-zone.tsx:31-39,207,279`, `UploadContext.tsx:7-10,262-265`, `views/upload/index.tsx:109-133`) offer
       media.
  3. `startProcessing`'s service re-lock is `Upload.findByPk(uploadId)` with **no `userId`** (`uploadService.ts:331`). That is safe
     only because the controller checks first (`uploadController.ts:207`).
  4. **The Library's YouTube "Delete" calls `DELETE /api/videos/:id`** (`views/library/index.tsx:68`), **which doesn't exist**
     (`videoRoutes.ts`). Today only admins see it; with #43 every customer would.

### 3.2 Plan

1. **Open the pages:** remove the two `App.tsx` redirects and the `adminOnly` flags on Upload and Library. Nothing else in the
   nav changes.
2. **One documents-only allowlist, enforced on the server.**
   - A single exported constant (`pdf`, `docx`, `txt` plus their MIME types; reuse `uploadBilling.DOCUMENT_FORMATS` as the source) is used by:
     - `upload.ts` `fileFilter`;
     - `uploadService.validateFile`;
     - `startProcessing` and quote: refuse a non-document upload **before any lock or debit**;
     - `contentSourceService.createUploadContent`: refuse a non-document, **with no charge**.
   - Media is refused with **415** and "Audio and video upload is coming soon. You can upload PDF, DOCX or TXT files." The size
     message no longer mentions media.
   - The client lists (`UploadContext`, `upload-zone`) read the same set from `/api/config`, next to the #38 limits, or mirror it
     with a test that pins them equal.
   - The media code stays in place (probe, pricing, `chargeUploadAttempt`'s media branch) for #44, but is unreachable.
   - **Tests prove there is no debit for any media attempt:** a multer refusal, a direct `process` or `quote` on a pre-existing media
     row, and the widget path.
3. **Close the widget path-trust gap (in scope: it is upload isolation).**
   - `addUpload` takes the caller's **`uploadId`** (or validates that `gcsPath` equals the `filePath` of an `Upload` row where `userId = caller`).
   - It **derives `gcsPath`, `mimeType` and `format` from that row on the server**, never from the request.
   - Another user's upload is refused with 404 (no existence leak).
   - `ContentManager.tsx:239-268` sends the id returned by `/api/uploads`.
4. **Defence in depth:** `startProcessing`'s locked read becomes `Upload.findOne({where:{id, userId}, lock, skipLocked})`, keeping
   #34 R20c's SKIP LOCKED behaviour.
5. **The UI, for documents:**
   - The upload page title and copy become "Upload documents" with "PDF, DOCX or TXT, up to 100 MB", and media-specific options
     (model type, diarization, the "Transcribe this file" dialog) are hidden.
   - **Documents are free** (`quoteUpload` returns 0 for documents, `uploadBilling.ts:114`), so **no price dialog for documents**:
     process directly. The builder confirms the quote is 0 and skips the dialog only in that case.
   - Library copy stays "documents and YouTube videos".
6. **The Library's YouTube Delete:** hide the Delete action on YouTube rows in the Library (videos are managed from Channels). It
   points at a route that doesn't exist. **Don't add a delete-video route in #43.**
7. **Isolation tests,** following the two-user supertest pattern in `tests/integration/api/controllers/userApiKeyController.test.ts:6-22`
   (the `requireAuth` mock picks the user from a test header). **User A cannot see or touch user B's:**
   - uploads: list, search, stats, get, status, quote, process, delete;
   - library: list, stats, search;
   - folders: list, tree, get, update, delete, and uploading into B's folder;
   - widget `content/upload` with B's upload id or B's `gcsPath`.

   Each refusal is 404 (or absent from the list). B's rows and the ledger are unchanged.
8. **Screenshots, as a regular `role = user` account, at 1440 and 390:**
   - the sidebar with Upload and Library;
   - the upload page with a document selected and its completed state;
   - the media refusal message;
   - the Library list;
   - the widget "add document" path ending in the document as widget content, showing that an uploaded talk transcript or slide
     PDF reaches a widget's knowledge.

### 3.3 Scope, branch, bar

- **Branch:** `feat/issue43-media-upload-all` (the packet's name) off `origin/main` @ `25090a4`.
- **Paths:**
  - `src/views/App.tsx`, `src/components/DashboardLayout.tsx`;
  - `src/api/middlewares/upload.ts`, `src/services/uploadService.ts`, `src/services/uploads/uploadBilling.ts` (the shared constant);
  - `src/api/controllers/uploadController.ts`, `src/api/controllers/contentController.ts`, `src/services/content/contentSourceService.ts`;
  - `src/api/controllers/configController.ts`;
  - `src/contexts/UploadContext.tsx`, `src/components/upload-zone.tsx`, `src/components/upload-progress.tsx` (hide media bits only);
  - `src/views/upload/index.tsx`, `src/views/library/index.tsx`, `src/views/widgets/components/ContentManager.tsx`;
  - tests.
- **Not in scope:** no migration, no k8s, no transcriptor, no media processing (#44), no new delete-video route.
- **Bar:** jest full run 0 failed; lint 0 errors, ≤ 1102 warnings; tsc 0; build 0; the screenshots above. Heavy runs take the lead's slot.

### §3.4 R1: the documents-only guard versus the #34 media-charging tests (planner, 2026-10-22 21:0xZ)

**The builder's question:** the guard in `uploadService.startProcessing` (§3.2 step 2) would turn the #34 media-charging tests into
415s:
- the reviewer repros in `tests/unit/services/reviewerUpload.test.ts` (concurrent quotes, rollback);
- the media cases in `uploadService.billing.test.ts`.

The builder proposed converting them to refusal tests.

**Ruling, option (c): keep the #34 tests as they are, against a guard mocked open; add new unmocked refusal tests.**
1. **Guard placement as the builder proposed:** in the controller before the lock, **and** in the service after the locked read and
   before any debit.
2. **Put the guard in its own small module** (e.g. `src/services/uploads/documentOnly.ts`: `assertDocumentUpload(format)` plus the
   allowlist), so a test can replace it.
3. **In the existing media-charging suites only,** `jest.mock` that module so media passes. Each such file gets a one-line comment:
   "#43: media is refused in prod; this suite keeps #34's charging guarantees covered for #44". **The test bodies and every money
   assertion stay byte-for-byte.** The only addition is the mock line. The reviewer confirms that at review, as with #34's R20a.
4. **New, unmocked tests** prove the production behaviour: every media path (multer, process, quote, widget `createUploadContent`) answers
   415 with **ledger empty, nothing published, no lock taken**.
5. **Rejected:**
   - **converting the #34 tests to refusals:** it deletes the only proof of the R20/R21/R22 claim, rollback and attempt guarantees,
     while that code stays in production (unreachable, but live), and #44 would have to restore them from history;
   - **an env flag (`UPLOAD_MEDIA_ENABLED`):** I agree with the builder. It is a production switch that could charge with no consumer.

## §4 Builder head `4771264`: planner verification (read-only, 2026-10-22 21:3xZ)

- `25090a4` is an ancestor of `4771264`, which is one commit with 27 files (+984/−141). There is no migration, k8s or media-processing change.
- **R1 as ruled:**
  - the guard lives in `src/services/uploads/documentOnly.ts`;
  - in `reviewerUpload.test.ts` and `uploadService.billing.test.ts` **the only diff is the comment line plus the `jest.mock` of `documentOnly`**,
    so the bodies and money assertions are byte-for-byte unchanged;
  - `contentSourceService.billing.test.ts` **only gains** new unmocked refusal tests (widget media create gives 415 with nothing created,
    charged or published; retrying a pre-existing media source gives 415 with no charge and the row unchanged).
- **New suites:** `uploadIsolation.test.ts` (two-user integration), `contentController.uploadOwnership.test.ts` (the path-trust fix),
  `uploadController.documentsOnly.test.ts`, `uploadService.documentsOnly.test.ts`, and `uploadFormats.pin.test.tsx` (the client and server
  lists are pinned equal).
- **Builder notes, accepted:**
  - The documents list lives in `uploadLimits.ts` (`uploadBilling` re-exports it), so the multer middleware loads no DB models.
  - **`src/components/content-library.tsx`, outside the §3.3 file list:** a one-line change hides Delete on YouTube rows. It is the only
    place Delete is rendered, so §3.2 step 6 needs it.
  - **`views/library/index.tsx` showed uploads twice** (every `/api/library` row was treated as a video). Fixed; it is customer-visible
    with #43, so it is in scope.
- **Not verified by me:** the bar, the isolation runs and the screenshots, which are the reviewer's.
- **The reviewer's must-fix (lead FYI, 21:32Z):** `quoteWidgetContent` (`:92-99`, the retry-quote branch) still prices existing media sources. The ruling
  is **415 there too**: under §3.2 step 2, every pricing entry refuses media. The planner concurs; it is a miss of step 2, not a new
  decision. Add an unmocked test: a retry quote on a media source gives 415 with no quote stored.

## §5 Reviewer clearance and artifacts (planner record, 2026-10-22 21:4xZ)

- **Cleared by review-reviewer at `43773c4`.** That is the MF1 fix on `4771264`: 3 files, `contentController.ts` plus 2 test files. The
  retry quote on an owned media source gives the same 415 before `quoteContent`.
- The artifacts are committed docs-only at `49388b2`, under `docs/review/`. Ancestry `4771264` → `43773c4` → `49388b2` holds, and nothing
  outside `docs/review/` changed.
- **Gates:**
  - **Reviewer, at `4771264`:** jest 2613 / 13 / 0, lint 0 errors / 1100 warnings, tsc and build 0.
  - **At `43773c4`:** a focused delta proof by the lead's grant, 4 suites with 37/0, tsc 0. The builder reports the full run at 2618/13/0;
    the reviewer did not repeat it.
- **R1:** the mock-only edits are confirmed and every money assertion is unchanged. The unmocked gates and the two-user tests pass.
  The isolation tests use model fakes that respect the `WHERE` clause, not real Postgres.
- **Browser proof** (the built bundle, `role:user`, dark mode, 390 and 1440, all APIs mocked locally), 14 screenshots:
  - **Upload:**
    - Upload and Library show in the sidebar;
    - a PDF upload goes upload → free quote → process, with no price dialog;
    - an mp3 gets the coming-soon refusal;
    - the completion is a **synthetic** event.
  - **Library:** no duplicate rows and no YouTube Delete.
  - **Widget:** "Add Content → Document" sends only `{title, uploadId}`, with no client path, format or MIME.
  - No page-level overflow.
  - **Noted, not blocking:** the existing duplicate Library heading.
- **Not verified:** a real DB, GCS, Pub/Sub, the worker and knowledge-query behaviour, and the live deploy. Media is #44.
- **Deploy:** the lead's: an api-service image only, with no migration, k8s or ingress change.

## §6 Lead's independent run at `43773c4` (2026-10-22 ~21:5xZ)

- eslint 0 errors / 1100 warnings; tsc 0; jest 166 + 1 skipped suites, 2618 passed / 13 skipped / 0 failed; build 0.
- Deploy from `49388b2` (= `43773c4` plus docs), api-service image only.
- Cosmetic, not blocking:
  - The Library shows its "Content Library" heading twice.
  - The media refusal on Upload is a native browser `alert()` ("Audio and video upload is coming soon…"), not an inline message.
- Waiting on the owner's word.
