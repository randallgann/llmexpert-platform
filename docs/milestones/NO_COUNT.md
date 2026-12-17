# NO_COUNT — retire the talk count on every outward surface

Owner's word (Slack 2026-12-17 16:36Z): stop showing the "488" number; the talks keep growing and the number will not be maintained. At a
time of the owner's choosing a count may be established and posted again; until then no claimed number of talks anywhere outward.

Repos and order: rag-widget (one builder row), electric-landing-page-template (one row), the 488talks pilot (one row), then this repo's
docs (lead). Deploys only on the owner's word. Historical records (packets under `docs/milestones/`, posted comments and captions, shipped
films) stay as they are.

## §1 Planner facts, wording and scope (planner, 2026-12-17, read-only; anchors at rag-widget `origin/main` 80dafb7)

### 1.1 Facts, verified at source
- **Talks page.** The tagline is computed, not hard-coded: `src/services/search/adapters/talks.ts:149` builds
  `Ask ${count} talks from ${n} conferences of ${years}` from the live rows (`count` summed at line 134, `yearText` at 146). The page
  renders it as the header sub-line (`src/views/talks/index.tsx:258`) and as the `description` and `og:description` metas (lines 181-182),
  each followed by ". Answers cite each talk...". The conference filters on the page already list every conference by name with its own
  count per conference (`conferences[].count` at line 150; whether the filter UI shows the per-conference number is for the builder to
  check and is covered by R2). `houseCollections.ts:32` is a doc comment with the old example.
- **Tests asserting the wording:** `tests/unit/api/publicSearchRoutes.test.ts:166, 381` (mock summaries with the 488 tagline),
  `tests/unit/components/publicSearchPage.test.tsx:20, 92` (line 92 asserts the text `Ask 488 talks from 9 conferences of 2026` is on
  screen). `tests/unit/api/middlewares/x402Payment.search.test.ts:88` mocks a video count of 488 as data, not wording: untouched.
- **Landing.** `components/talks-search.tsx:51` hard-codes the h2; the eyebrow at line 50 says "Conference Talks 2026" and the section
  already lists the conferences by name (line 65) from its own `conferences` array (line 14).
- **Pilot.** `lib/short.py:200` is the `--v12-ending` default `end_sub` for rebuilding pre-v1.3 shorts; v1.3 shorts get `end_sub=''`
  (line 198) and no count. Eval S02 pins the v1.2 rebuild of a shipped film byte-identical, so that default must not change (R5).
  `NEW_SHORT.md:15` and `TEMPLATE_V1.md:53` carry the comment template with "488 others". Nine posted `renders/post/*-comment.txt` or
  `*-caption.txt` files contain 488 (history). `make_s07.v1.py`, `make_s08.py`, `make_s15.py` carry the old end card inline (pre-harness
  builders of shipped films; history).
- **Docs.** `docs/learn/01-url-to-answer.md:201, 208, 231`; `docs/LEARNING_PLATFORM_DIRECTION.md:17` ("a 488-talk corpus", missed by the
  inventory) and `:24`. `docs/learn/04-deploy-one-vm-k3s.md:69` contains `#L488` as a GitHub line anchor, not a count: untouched.
  `docs/learn/06-evals.md` has no count.
- **Not affected, confirmed by grep:** MCP tool descriptions, `/.well-known/x402`, the 402 body, `openapi/openapi-v1.yaml`.

### 1.2 Wording (lead default accepted: no numbers at all, conference count included, since it grows too)

| surface | today | new |
|---|---|---|
| Talks page tagline (`talks.ts:149`) | Ask 488 talks from 9 conferences of 2026 | `Ask the ${yearText} conference talks` → "Ask the 2026 conference talks"; with no year, "Ask the conference talks" |
| Talks page header sub-line and metas | tagline + ". Answers cite each talk..." | unchanged suffix; the tagline change flows through |
| `houseCollections.ts:32` comment | e.g. "Ask 488 talks from 9 conferences of 2026" | e.g. "Ask the 2026 conference talks" |
| Landing h2 (`talks-search.tsx:51`) | Ask 488 talks from 9 conferences of 2026 | Ask the 2026 conference talks |
| Shorts end_sub (v1.3) | already empty | unchanged |
| Shorts comment template (`NEW_SHORT.md:15`, `TEMPLATE_V1.md:53`) | Ask this talk and 488 others yourself, free: llmexpert.io/talks | Ask this talk and the rest of the collection yourself, free: llmexpert.io/talks |
| Shorts caption guidance (`NEW_SHORT.md:14`) | (no count rule) | add: no claimed number of talks in caption, comment or on screen (E17) |
| `01-url-to-answer.md:201` | public (488 talks, nine 2026 conferences) | public (the 2026 conference talks; the page lists the conferences) |
| `01-url-to-answer.md:208` | Expect `count: 488`, the nine conferences with counts | Expect `count` (the current number of talks), the conferences with their counts |
| `01-url-to-answer.md:231` | how the 488 talks were ingested | how the talks were ingested |
| `LEARNING_PLATFORM_DIRECTION.md:17` | a 488-talk corpus | a growing talk corpus |
| `LEARNING_PLATFORM_DIRECTION.md:24` | the corpus we already serve, 488 conference talks about | the corpus we already serve, conference talks about |

### 1.3 Rulings
- **R1 The API keeps `count`.** `summary().count` and `conferences[].count` stay in the JSON: they are data for clients and for the
  owner's later decision. Only rendered prose changes. The `01` walkthrough therefore keeps its `count` example, described as the current
  number.
- **R2 Per-conference numbers on the Talks page.** If the filter chips or the landing's conference list render a number beside each
  conference, that is also a claimed count and comes off in the same change (label only). The builder checks `views/talks/index.tsx`'s
  conference filter rendering and `talks-search.tsx:65-…` and records which it was.
- **R3 Tests follow the wording.** `publicSearchPage.test.tsx:92` asserts the new tagline text; the mock taglines at the four sites become
  the new form. Add one assertion that the rendered header sub-line contains no digit followed by `talk` (`/\d+\s+talks?/` absent), so
  the count cannot creep back through a template edit.
- **R4 Year stays.** "2026" is a fact that changes once a year and is already the eyebrow on the landing; it stays in both taglines. When a
  second year appears, `yearText` already renders a range ("2026–2027").
- **R5 The pilot's v1.2 default stays.** `lib/short.py:200` is the frozen rebuild of shipped films (eval S02). Changing it would alter
  shipped artefacts and fail S02. v1.3 shorts have no end_sub. The pilot change is the two templates, the NEW_SHORT caption rule, and E17.
- **R6 Eval E17** (pilot, fast tier): for every `renders/post/*-caption.txt`, `*-comment.txt` and `*-title.txt` of a short posted on or
  after 2026-12-17 (ids listed in a `NO_COUNT_FROM` set in `evals/run.py`, starting with `c01`), and for every v1.3 `make_*.py`'s `kicker=`,
  `end_big=`, `end_sub=` strings: no match for `/\b\d[\d,]*\s+(?:talks?|others|more|transcripts?|conferences?)\b/i`. Posted files from before
  that date are history and skipped. Fixture `evals/fixtures/count-claim.txt` ("Ask this talk and 488 others") must fail. CASES.md row E17.
- **R7 Order and deploys.** rag-widget first (the live tagline), landing second, pilot third; the lead edits the docs on main after the
  rag-widget row clears, so the walkthrough never describes a page that still shows the number. Each deploy on the owner's word, with a
  `pre-nocount` rollback tag per the deploy checklist.

### 1.4 Scope per row
- **rag-widget** (`feat/no-count` off `origin/main` 80dafb7): `src/services/search/adapters/talks.ts` (line 149), `src/services/search/houseCollections.ts`
  (comment), `src/views/talks/index.tsx` only if R2 finds a number, `tests/unit/api/publicSearchRoutes.test.ts`, `tests/unit/components/publicSearchPage.test.tsx`.
  Bar: tsc 0, eslint 0 errors / no new warnings over 1100, full jest `--maxWorkers=2` no new failures over the recorded bar, on the lead's slot.
- **landing** (`feat/no-count` off `origin/master`): `components/talks-search.tsx` line 51 (and 65-… only under R2). Bar: `pnpm build` 0,
  `tsc --noEmit` 0, screenshot at 1440 of the section, on the lead's slot.
- **pilot**: `NEW_SHORT.md` (lines 14-15), `TEMPLATE_V1.md:53` (as a dated v1.3.1 note, since v1 text is frozen: add the note, do not edit the
  frozen line silently), `evals/run.py` (E17 + `NO_COUNT_FROM`), `evals/CASES.md`, `evals/fixtures/count-claim.txt`. `c01`'s caption and
  comment drafts in `mine/plans/c01-widen-the-view.md` already carry no count (its comment says "Ask 488 conference talks yourself": fix
  that one line to "Ask the conference talks yourself, free: llmexpert.io/talks" in the same row). `python3 evals/run.py` all PASS.
- **docs** (lead, on main): the five lines in 1.2.

### 1.5 Not verified here
- Whether the Talks page filter chips show per-conference numbers (R2 decides at build time).
- The landing's live build is 614e87e plus the videos deploy; the line number 51 is at the current master head and may shift.

## §2 Shipped (lead, 2026-12-17)

Owner's word: "deploy" (Slack, 2026-12-17 17:38Z). Reviews: 1/3 rag-widget clear at `88590b3`, 2/3 landing clear at `d6f8f9e`, 3/3 pilot clear at `2446eab` (all full bar; the reviewer seat was handed to a fresh occupant at 17:19Z after its predecessor had sat at a session lock since 2026-12-13).

- rag-widget `main` fast-forwarded to `88590b3` and pushed; landing `master` fast-forwarded to `d6f8f9e` and pushed; pilot `2446eab` is local (no deploy needed).
- Landing: `llmexpert.local/frontend:latest` built `--platform linux/amd64` from a clean `git archive` of `d6f8f9e`, digest `sha256:4bf012b8c68f…`; local smoke showed the new heading and no count; rollback tag on the node `frontend:pre-nocount` = `sha256:fadd3644da6a…` (the 2026-12-14 videos build); push + rollout complete, pod `frontend-7b76f754cc-94mrj`; live `https://llmexpert.io/` h2 "Ask the 2026 conference talks", no "488".
- Talks page: `llmexpert.local/api-service:latest` built from a clean `git archive` of `88590b3`, digest `sha256:2f9e38fb3ecb…`; rollback tag `api-service:pre-nocount` = `sha256:f12434b27d6d…` (the EVAL_FIX_1 build); push + rollout complete, pod `api-service-74cf9bc67c-8qb66`, 0 errors in the first 3 minutes of log; live `GET /api/public/search/talks/meta` tagline "Ask the 2026 conference talks" with `count` still present as data (R1); `/talks` HTML carries no "488".
- Host disk hit 186 MB free during the image stream (the Mac's disk is the owner's to widen); local Docker cleaned after: built tags removed, builder prune 2.16 GB, Docker now holds no images.
- Found during TALKS_REFRESH planning, outside this packet's inventory: `mcp-shim/src/tools.ts:420` still says "about 490 curated 2026 conference talks"; it ships with the TALKS_REFRESH batch-1 shim change.

Rollback: `ssh root@llmexpert.io 'k3s ctr -n k8s.io images tag llmexpert.local/<svc>:pre-nocount llmexpert.local/<svc>:latest'` then `kubectl -n rag-widget rollout restart deployment/<svc>` for `api-service` and `frontend`.
