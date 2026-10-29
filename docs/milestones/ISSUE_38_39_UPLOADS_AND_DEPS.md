# Issues #38 + #39: upload memory safety and dependency advisories (rag-widget)

**Owner's word (2026-10-22):** "go ahead with 38 and 39". One packet and one branch, because the multer upgrade (#39) and the upload path (#38) touch the same code.

**Repo / branch:** rag-widget, `fix/issue38-39-uploads-deps` off `origin/main` @ `ef28f2c` (= live). Paths: `src/api/middlewares/upload.ts`, the upload controller and services, `src/services/uploads/*` (the #34 duration probe), `package.json` / `package-lock.json`, and tests. Nothing outside rag-widget. mcp-shim, widget-vanilla and k8s manifests only if the planner shows they're needed. Any k8s change is a deploy-time item for the lead.

## Why

**#38:**
- Uploads use multer `memoryStorage` (`upload.ts:5`) with a 2 GB media limit (`upload.ts:30,68`), so the whole file sits in the Node heap.
- api-service runs with a memory **limit of 1Gi** (request 512Mi; the GitHub issue text said 512Mi, which is the request).
- Since #34 P3, the duration probe also writes the buffer to a temp file.
- A media upload of a few hundred MB can OOM-kill the pod, and every in-flight request on it fails.
- Production has had 0 uploads so far, so this is latent.

**#39:**
- `npm audit --omit=dev` at the live commit: 28 advisories (1 critical, 9 high, 18 moderate). npm reports a fix for each.
- critical: proxy-addr (transitive)
- high, direct: axios, joi, multer
- high, transitive: @grpc/grpc-js, @xmldom/xmldom, brace-expansion, fast-xml-parser, follow-redirects, undici

## Intent and done

**#38:**
- An upload of any allowed size must not grow the api-service heap by its file size.
- Stream media to disk (multer `diskStorage`, or a temp file under a bounded directory) and hand later steps a path, not a buffer.
- The #34 duration probe already takes a temp-file path; reuse it rather than copying.
- Clean up temp files on every path: success, refusal, error, client abort.
- **Size limit:** keep 2 GB only if the disk path makes it safe. Check the pod's ephemeral-storage and `/tmp` (emptyDir?) budget, and how the file reaches GCS (stream it).
- **Ingress:** check whether the request-body limits at the ingress (Traefik and APISIX, both ingress files) already cap uploads lower. The cap the user sees must match the real one.
- If 2 GB isn't safe, the planner proposes a lower cap with the reason. **That's an owner decision:** the lead brings it.
- **Proof:** a test (or a measured local run) that a large upload, hundreds of MB, keeps RSS roughly flat, plus the temp-file cleanup tests.

**#39:**
- `npm audit --omit=dev` comes back with 0 critical and 0 high, or every remaining one is named with a reason (no fix upstream, dev-only, not reachable).
- Major-version bumps (e.g. multer, joi, axios) only with tests covering what they touch.
- No new young dependencies without the #34 R16-style check (age, maintainer, deprecation), recorded in the hand-off.

**Bars (unchanged):**
- jest full run, 0 failed
- lint 0 errors, warnings ≤ 1102
- tsc 0, build 0
- mcp-shim and widget-vanilla builds still pass if the lock change touches them
- no migration expected; if one appears, the usual both-orders Docker validation

Heavy verifies need the lead's slot: `--maxWorkers=2`, `NODE_OPTIONS=--max-old-space-size=2048`, and one at a time. Another rig shares this Mac, and the disk was full today; it has about 18 GB free now. Remove throwaway containers and worktrees when done.

## Hard stops

The CLAUDE.md list applies. In particular: no push, no deploy, no real-DB write, no k8s edits applied, no new public listing. Escalate a discovery that changes the owner's decisions; don't improvise.

## §1 Planner (read-only at rag-widget `ef28f2c`, 2026-10-22 17:3xZ)

### 1.1 Facts

**Upload path (#38):**
- **One multer instance** (`src/api/middlewares/upload.ts`): `memoryStorage()` (:5), a flat `fileSize: 2GB`, `files: 1` (:67-70), and an
  extension and MIME `fileFilter` (:8-27, :48-61).
  - It is used **only** by `POST /api/uploads` (`uploadRoutes.ts:23-29`).
  - Widget content uploads go through `/api/uploads` first and then post the returned `gcsPath` as JSON
    (`ContentManager.tsx:239-268`; `widgetRoutes.ts:180` has no multer).
- **In the request:**
  1. `uploadService.validateFile` (:70-89) applies 100 MB for documents and 2 GB for media, *after* the whole file is in the heap.
  2. `uploadToGCS` does `blob.save(file.buffer)` (:107-124).
  3. The DB row is created.
  4. For media, `probeMediaDuration(file.buffer, …)` (:200-224) writes the buffer to `os.tmpdir()/upload-probe-*`
     (`mediaDurationProbe.ts:82-89`), a second full copy, then runs the #34 worker on that path.
- **Effective prod cap today: 100 MB.** `rag-widget-ingress` has `proxy-body-size: "100m"` (`overlays/production/ingress-prod.yaml:66`).
  - `/api` goes straight to api-service; **not through APISIX**, which only carries `/v1`, `/mcp` and `/.well-known/x402`.
  - Traefik is disabled on the k3s node (`--disable traefik`), so the nginx ingress is the only body limit.
  - `proxy-request-buffering` is unset, so nginx spools each body to its own disk first.
  - **But the UI and the server say 2 GB:** `upload-zone.tsx:36-37,85-86,322`, `UploadContext.tsx:13-15,211-218`, `upload.ts:80` and
    `uploadService.ts:84-87`. Media between 100 MB and 2 GB gets a bare nginx 413 today. The cap users see does not match the real one.
- **Pod:**
  - prod/k3s api-service is 512Mi request / **1Gi limit**, 1 replica (`overlays/production/kustomization.yaml:70-78`; the k3s HPA is
    1/1);
  - **there is no `ephemeral-storage`, no `emptyDir`, and no `TMPDIR`**, so `/tmp` is the container's writable layer on node disk, without
    a bound.
- **A separate risk, outside the request:** document extraction (`documentProcessor.ts:270,452`) downloads the whole file from GCS into a
  Buffer for pdf-parse, mammoth or chardet, inside api-service's own pubsub handler, with `maxConcurrent = 3`
  (`documentPubSubHandler.ts:22`). That is up to about 3 × 100 MB, plus parser overhead. **It is not the upload path. §1.4 proposes a
  follow-up.**
- **Small mismatch:** `AddContentModal.tsx:362,367` accepts `.doc`, which the server filter rejects.

**Advisories (#39),** from `npm audit --omit=dev` at `ef28f2c`: 28 = 1 critical, 9 high, 18 moderate.
- **Every critical and high has a fix inside the existing semver range:**
  - direct: `multer` 2.2.0 → **2.4.0** (^2.0.2), `joi` 17.13.4 → **17.13.8** (^17.10.2), `axios` 1.18.1 → **1.20.0** (^1.8.1);
  - transitive: `proxy-addr` 2.0.8, `undici` 6.28.1, `follow-redirects` 1.16.1, `fast-xml-parser` 5.10.1, `@xmldom/xmldom` 0.8.15,
    `brace-expansion` 2.1.5+, `@grpc/grpc-js` 1.14.5.
- **Ages (npm registry, today 10-22):** all of these are 14 days old or more, **except `multer` 2.5.0 (published 10-22, today)**, so pin
  2.4.0 (09-14), which already carries the fix.
- **Moderates:**
  - **in-range fixes:** `body-parser`/`qs`/`express` (qs), `morgan`, `moment`, `gaxios`;
  - **major or bogus "fixes" only:**
    - `@google-cloud/pubsub` → 6 and `@google-cloud/storage` → 8 (via `google-gax`, `retry-request`, `teeny-request`, `uuid`);
    - `auth0` → 7 (uuid);
    - `sequelize` and `connect-session-sequelize`, where npm suggests *downgrades* to 3.30 / 6.1.1;
    - `mammoth`/`argparse`/`sprintf-js`, a downgrade to 0.3.29.

### 1.2 Plan (#38)

1. **Stream to disk.** `upload.ts` uses multer `diskStorage`:
   - the destination is `UPLOAD_TMP_DIR` (default `path.join(os.tmpdir(), 'llmx-uploads')`, created at start), with multer's random
     filenames and the same `fileFilter`;
   - `limits.fileSize` = **`UPLOAD_MAX_MEDIA_BYTES`** (§1.3);
   - the 100 MB document limit stays in `validateFile`, now checked on `file.size` from disk.
2. **GCS from the path:** `uploadToGCS` streams it, using `bucket.upload(path, {resumable: true, …})`, or `fs.createReadStream` →
   `blob.createWriteStream()` with `stream/promises.pipeline`. **No `file.buffer` anywhere on the path:** add a test asserting that
   multer gives no `buffer`.
3. **The probe takes the path:** `probeMediaDuration(filePath, …)` passes it straight to the worker, and **the probe's own temp write and
   `rm` are removed**. The R15 limits are unchanged: 10 s, 256 MB worker, one at a time. The probe never deletes a file it doesn't own.
4. **One owner for cleanup.** The upload controller removes `req.file.path` in a `finally` (`fs.promises.rm(path, {force: true})`), on
   success, refusal (validation or size), GCS error, DB error, probe refusal and client abort.
   - multer's own error path (a size limit hit mid-stream, or the client aborting mid-stream) must leave no partial file. Assert it in
     a test; multer 2.x removes it, but verify it rather than assume.
   - A **startup and hourly sweep** deletes files in `UPLOAD_TMP_DIR` older than 1 h, for crash leftovers.
5. **The cap users see = the real cap.** One source: `UPLOAD_MAX_MEDIA_BYTES` and `UPLOAD_MAX_DOCUMENT_BYTES` (100 MB), served by the
   existing `GET /api/config`.
   - `upload-zone.tsx`, `UploadContext.tsx` and `AddContentModal.tsx` read them (with a fallback to the defaults while loading).
   - The server messages in `upload.ts:80` and `uploadService.ts:84-87` format the same values.
   - `AddContentModal` drops `.doc`.
6. **Proof (the packet's ask):** `scripts/upload-memory-proof.ts`, run by the builder with the lead's slot and recorded in the
   hand-off.
   - It drives the real middleware, controller and service with a **300 MB** generated file, GCS stubbed to a stream that discards,
     and the probe stubbed.
   - It reports `rss`/`heapUsed` before, at peak and after. **Pass: peak RSS growth under 100 MB**, against about 300 MB+ at `ef28f2c`,
     which the same script shows on the old code for contrast.
   - It is not part of jest, to keep the suite light on this 16 GB host. Delete the generated file after.
   - Jest gets the cleanup tests (every path above), "no buffer", the config-driven limit messages, and the probe-by-path test.

### 1.3 The cap (an owner decision, brought by the lead)

- **Recommendation: ship #38 with `UPLOAD_MAX_MEDIA_BYTES` = 100 MB,** today's real limit.
  - The UI and messages will finally say 100 MB.
  - It needs **no k8s or ingress change**.
  - With disk streaming, 100 MB costs about a buffer's worth of heap, not 100 MB.
  - Media from 100 MB to 2 GB was never accepted in production (nginx 413), so nothing users had is lost.
- **To offer 2 GB for real later (owner's choice), all of this, at deploy time by the lead:**
  - the ingress `proxy-body-size: "2g"` **and** `proxy-request-buffering: "off"` (or nginx spools 2 GB to its own disk) on
    `rag-widget-ingress`, in **both** ingress files;
  - api-service gets an `emptyDir` at the upload dir with a `sizeLimit` of about 6Gi (two concurrent 2 GB uploads plus margin), an
    `ephemeral-storage` request and limit, and `UPLOAD_TMP_DIR` pointed at it;
  - `UPLOAD_MAX_MEDIA_BYTES=2147483648`;
  - **a check of the Vultr node's free disk** (unknown to me);
  - the code from #38 needs no change for this.

### 1.4 Plan (#39)

1. **Fix every critical and high in range, pinned to aged versions.**
   - Update the lock with targeted installs: `multer@2.4.0` (exact: **not** 2.5.0, today's), `joi@^17.13.8`, `axios@^1.20.0`; the
     transitive ones by `npm update <name>`, or `overrides` only if a parent's range blocks them.
   - **Every version the lock changes must be ≥ 14 days old.** The hand-off lists each changed package with its old version, new version and
     publish date (the #34 R16 check), and flags any younger one.
   - No majors.
2. **Moderates with in-range fixes:** fix them the same way (`qs` via body-parser/express, `morgan`, `moment`, `gaxios`), under the same age rule.
3. **Left unfixed, named with reasons (owner decision, brought by the lead):**
   - `@google-cloud/pubsub` (→6), `@google-cloud/storage` (→8), `google-gax`, `retry-request`, `teeny-request`, and their `uuid`: major SDK
     upgrades across the pubsub and storage code;
   - `auth0` (→7, uuid): a major;
   - `sequelize` and `connect-session-sequelize` (uuid < 11.1.1): no fixed release in the current line; npm's "fix" is a downgrade;
   - `mammoth`, `argparse`, `sprintf-js`: npm's "fix" is a downgrade to 0.3.29.
   - **For each, the builder records whether our code reaches the vulnerable function**, e.g. `uuid` v3/v5 with a buffer offset, and
     `sprintf-js` through mammoth's CLI only. Unknown is recorded as unknown.
   - I propose one follow-up issue: **"GCP SDK + auth0 majors"**.
4. **Done:** `npm audit --omit=dev` shows **0 critical, 0 high**, and the remaining moderates are exactly the named list. Paste the output
   into the hand-off.
5. **Tests:** the existing suites cover multer (upload tests), joi (validation) and axios (outbound calls). Run the full bar. A minor
   or patch bump that breaks a test is a finding, not something to skip.

### 1.5 Scope, branch, bar

- **Branch:** `fix/issue38-39-uploads-deps` off `origin/main` @ `ef28f2c`.
- **Paths:**
  - `src/api/middlewares/upload.ts`, `src/api/controllers/uploadController.ts`, `src/services/uploadService.ts`, `src/services/uploads/*`;
  - `src/api/controllers/configController.ts` (the two limits);
  - `src/components/upload-zone.tsx`, `src/contexts/UploadContext.tsx`, `src/views/widgets/components/AddContentModal.tsx`;
  - `package.json`, `package-lock.json`, `scripts/upload-memory-proof.ts`, and tests.
- **Not in scope:** no k8s or ingress edits (§1.3 is deploy-time and owner-gated), no migration, no mcp-shim or widget-vanilla change
  unless the lock moves them, and no `documentProcessor` change.
- **Bar:** jest full run 0 failed; lint 0 errors, ≤ 1102 warnings; tsc 0; build 0; the proof script recorded. Heavy runs take the lead's slot.
- **Follow-ups (lead):**
  - (a) the document-extraction memory risk (§1.1): stream or cap the concurrency, e.g. `maxConcurrent` 1 for files > 25 MB;
  - (b) the GCP SDK + auth0 majors (§1.4.3).

## §2 Owner decisions (2026-10-22, via the lead)

- **Cap: 100 MB** (§1.3 recommendation). `UPLOAD_MAX_MEDIA_BYTES` = 100 MB; no k8s or ingress change. 2 GB stays a later option.
- **Leftover moderates:** accepted as follow-ups. The GCP SDK + auth0 majors are 41; document-extraction memory is 42.

## §3 Builder head `65b0e41`: planner verification (read-only, 2026-10-22 17:4xZ)

- `ef28f2c` is an ancestor of `65b0e41`, which is one commit with 18 files (+972/−220). **All files are inside §1.5's path list**, plus a new
  `src/services/uploads/uploadLimits.ts` (the shared cap source) and its tests. There is no k8s, ingress, migration, `documentProcessor`,
  mcp-shim or widget-vanilla change.
- No `memoryStorage` or `file.buffer` remains in `upload.ts`, `uploadService.ts`, `uploadController.ts` or `src/services/uploads/`.
- Pins: `"multer": "2.4.0"` (exact, not today's 2.5.0), `"joi": "^17.13.8"`, `"axios": "^1.20.0"`.
- **A correction to §1.1, accepted:** `gaxios` is **not** an in-range moderate. 6.7.1 is the last 6.x, flagged only through `uuid` ^9, and its
  parents require ^6, so it joins the leftovers under **#41**.
- `useUploadLimits` falls back to the defaults when `fetch` is missing or throws (found by the jsdom suite). This is in line with §1.2.5.
- **Builder-reported, not rerun by me:** the bar, the audit output, the changed-package age table and the 300 MB proof are in the
  hand-off; they are the reviewer's to confirm.

## §4 Reviewer clearance and artifacts (planner record, 2026-10-22 17:4xZ)

- **Cleared by review-reviewer at `65b0e41`.** The artifacts are committed docs-only at `25090a4`: 5 files under `docs/review/issue-38-39-p1/`.
  `65b0e41` is an ancestor of `25090a4`, and nothing outside `docs/review/` changed.
- **Gates, run by the reviewer with the exclusive slot, sequentially:**
  - lint: 0 errors / 1102 warnings;
  - jest: 2564 passed / 13 skipped / 0 failed (160 suites, 1 skipped);
  - tsc and build: 0.
- **Audit:** `npm audit --omit=dev` shows **0 critical, 0 high**. 13 moderates remain: exactly the #41 set, including `gaxios`.
  - The reviewer's scoped source reachability: callers use `uuid` v4 (Sequelize v1/v4), not the flagged v3/v5/v6 buffer API, and
    mammoth's `argparse` is CLI-only.
- **Ages:** all 19 changed package versions are 21–69 days old, none deprecated, and `multer` is exactly 2.4.0. `@nodable/entities` 2→3 is a
  transitive update of `fast-xml-parser`, disclosed.
- **300 MB HTTP memory proof:** 201; all 300 MB reached the stubbed GCS stream; RSS 141.0 → peak 212.7 MB, **growth 71.7 MB** (< 100 MB);
  heap peak 37.5 MB; 0 temp files left.
  - The builder's "old code" comparison was simulated, not a measured baseline. The reviewer didn't treat it as one.
- **Not verified:** a real GCS upload, the production ingress path, and document-extraction memory (#42). **The lead's live upload check
  after deploy.**
- **Deploy:** the lead's, with no k8s or ingress change (the cap is 100 MB, §2).

## §5 Lead's independent run at `65b0e41` (2026-10-22 ~17:5xZ)

Throwaway worktree, one slot:
- eslint 0 errors / 1102 warnings; tsc 0
- jest 160 + 1 skipped suites, 2564 passed / 13 skipped / 0 failed
- `npm run build` 0
- `npm audit --omit=dev`: 0 critical / 0 high / 13 moderate (the #41 set)

Deploy from `25090a4` (= `65b0e41` plus docs). No migration, no k8s change. Live check after deploy: one real GCS upload and the 100 MB cap shown in the UI. Waiting on the owner's word.

## §6 Deployed (owner's word "deploy 38/39", 2026-10-22 18:14Z)

- Built from `25090a4` (= `65b0e41` plus docs); the image carries multer 2.4.0, joi 17.13.8, axios 1.20.0.
- Rollback: `api-service:pre-issue38` = `sha256:950f78d8ba9a…` (the #34 P3 image). Live image: `sha256:31226333889c…`. Rolling restart; no migration, no k8s change.
- Live checks:
  - `GET /api/config` → `uploadLimits {maxMediaBytes: 104857600, maxDocumentBytes: 104857600}` (100 MB)
  - the upload temp dir exists and is empty
  - pod `/tmp` overlay has 108 GB free
  - 0 error lines after the start
- **Pending:** one real upload by the owner, to confirm the streamed GCS write, the duration probe on a path, and no temp leftovers.
- Local Docker hygiene: build cache and image pruned.
- **Real-upload check (owner, 20:40Z): PASSED.** A 5,225-byte PDF went through widget content → `POST /api/uploads` 201 (446 ms), then into `gs://rag-widget-prod-uploads/uploads/…/…-day-one-tool-buy-checklist.pdf`. Extraction read it back from GCS and imported 8 segments into the widget's collection, so the streamed object is complete. The upload temp dir is empty afterwards. Not exercised live: the media duration probe on a path (media upload is admin-only in the UI); covered by tests.
