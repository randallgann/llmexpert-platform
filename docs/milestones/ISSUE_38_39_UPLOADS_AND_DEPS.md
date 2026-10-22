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
