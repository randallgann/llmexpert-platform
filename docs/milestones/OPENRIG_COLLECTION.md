# OPENRIG_COLLECTION: a second house collection from youtube.com/@openrig

Owner (Slack 2026-12-20 17:18Z): ingest all videos from the OpenRig YouTube channel, a dedicated widget/channel/chat for
it, and social posts that track the open-source project. Day one needs no code: the lead created the collection and
ran the ingest through `/v1` on the owner's go (17:21Z). This packet plans the durable part only: the weekly refresh,
the shorts target, the public surface, and what the dashboard widget needs.

Planner, 2026-12-20. Facts at rag-widget `origin/main` (post-`42aa0a3`, TALKS_INGEST_AGENT P1 merged), platform `main`
`1ab1d1b`, pilot `~/llmx-pilot/tiktok/488talks` at `f62a02c`. Read-only; nothing was run, paid or deployed.

## §1 Plan

### 1.1 Facts

**The collection.** `b0290acf-cfec-4ff6-af2f-a1dfac0e61f3`, title OpenRig, `kind: collection`, on the owner's account.
Channel `UCtVTmZdo7U1RzUWm4F0WWBQ`, 8 videos, 125 billed minutes, quote $1.25 (internal grant, TALKS_COLLECTION_PLAN §3).
Ingest job `e173bb77` running at 17:21Z. Its collection token lives outside the repos (lead's machine); it is the
pilot's read credential for this collection, as `~/llmx-pilot/collection.json` is for Talks.

**What a second house collection needs in rag-widget** (the registry was built for it; only `talks` is wired):
- Registry: one record per slug with `env`, `adapter`, `description`, `title`, `exampleQuestions`, `pagePath`
  (`src/services/search/houseCollections.ts:65-88`); the file's own note at `:9-10`: "one entry here, one adapter and one
  MCP tool: no new route and no new billing code". The env value must be a UUID or the slug answers 503 (`:101-104`).
- Adapter interface `SearchAdapter<F>` (`:39-49`): `filterFields`, `validate`, `resolve`, `facets`, `summary`. The talks
  adapter is talk-specific: filters conference/year/speaker, `resolve` and `summary` read `talk_metadata`, tagline "Ask the
  2026 conference talks" (`adapters/talks.ts:22-26, 107, 122-125, 150`).
- The page: `src/views/talks/index.tsx` is slug-parametrized (`:16, 152`, meta from `/api/public/search/${slug}/meta`
  `:171`), but the route is the constant `/talks` with `slug="talks"` (`App.tsx:891-895`), the SPA list has `/talks`
  (`app.ts:403`), and both ingress files route `/talks` to api-service (`kubernetes/ingress.yml:80`,
  `overlays/production/ingress-prod.yaml:208`); the prod catch-all `/` goes to the landing frontend. Two strings on the
  page are talk-specific: "Answers cite each talk…" (`:181-182, 258`) and the placeholder "Ask a question about the talks".
- Meta and search routes already take `:slug` (`publicSearchRoutes.ts:17-18`; `publicSearchController.ts:209-232`).
- MCP: `search_talks` is one fixed tool at `/search/talks` (`mcp-shim/src/tools.ts:417, 447`).
- Config: `TALKS_COLLECTION_ID` is in `overlays/production/gcp-config.yaml:64` and reaches the pod through
  `overlays/production/kustomization.yaml:333-337`; not in `kubernetes/base`.

**Ingest tooling is playlist-shaped.** `TalkSource.playlistId` must match `^PL…` (`src/scripts/talks/sources.ts:94,
110-111`), so a channel's uploads list (`UU…`) is rejected; `channelHandle` only pairs with `titleContains` to pick one
playlist by title (`curate.ts:60-75`). `curate` drops videos under 600 s, keynotes and highlights, ranks by views and
keeps `take` (`curate.ts:5-12, 116-126`): Conference Talks rules, wrong for a project channel whose every upload is wanted.
`scripts/talks/ingest.ts` is collection-agnostic (`--csv --collection [--apply]`, one add-sources job per conference,
`:47-64`). `metadata.ts` writes `talk_metadata` rows (conference, slug, year, speakers, event_label; `:15-19, 55-72`): a
talks concept. TALKS_INGEST_AGENT P2 `discover.ts` and P3 `select.ts` are not built yet (no file on origin/main), so
the per-collection shape below costs nothing extra if it lands before P2 starts.

**Dashboard.** `createWidget` requires `name` and `channelId`, checks ownership only, no `kind` check
(`widgetController.ts:137-200`), so a collection id is accepted by the API; the widget-create dropdown fetches
`/api/channels`, which filters `kind: 'channel'` (`channelController.ts:93-95`; `views/widgets/index.tsx:197`), so the UI
never offers a collection. Daily cap `widgets.daily_cap_usd_micros`, NULL = $1.00 (`Widget.ts:100, 374-380`). Allowed
domains live on API keys, not widgets (`apiKeyController.ts:157, 204`). A `/v1` collection is listed on `/collections`,
not `/channels` (`channelController.ts:93-95`); whether `/collections` offers chat was not checked (1.5).

**Pilot mining is single-target.** `mine/fetch.py` hard-codes the Talks collection id and token path (`:4-5`) and
`corpus/`; `windows.py`, `rank.py` read and write fixed paths (`corpus/*.json`, `candidates.json`, `judged/`,
`catalog.json`, `top20.md`); `rank.py:25` writes "from 488 talks" into the internal top20 header.

### 1.2 Rulings

- **R1 Per-collection seeds, one file.** `docs/talks/seeds.yml` gains a top-level `collections:` map and keeps the
  current playlists under `talks`. Each collection names `id` (the collection UUID, public), `policy`, `window_days`, and
  sources of two kinds: `playlists` (today's rows) and `channels` (`url` to the channel, `channel_id` `UC…`). Shape:
  ```yaml
  version: 2
  collections:
    talks:
      id: 4282d397-a7f1-4e9f-bd3a-cdb4fc81887f
      policy: curated      # judge + caps + conference rules (TALKS_INGEST_AGENT 1.7, D1-D3)
      window_days: 60
      playlists: [...]     # unchanged rows
    openrig:
      id: b0290acf-cfec-4ff6-af2f-a1dfac0e61f3
      policy: all          # every new upload, no judge, no curate rules
      window_days: 30
      channels:
        - channel_id: UCtVTmZdo7U1RzUWm4F0WWBQ
          url: https://www.youtube.com/@openrig
          label: OpenRig
          active: true
  ```
  "Playlists only" (seeds.yml `8b39d8b`) was the owner's Conference Talks ruling and stays true for `talks`; channels
  are a source kind, allowed per collection. The loop never adds a collection or a source itself.
- **R2 Policy `all`.** For a `policy: all` collection the loop's steps are: discover (yt-dlp over the channel's uploads,
  no key, ids newer than the last landed `published_at`), dedupe against `/v1` sources of that collection, cap (R3),
  propose in the digest, ingest through `scripts/talks/ingest.ts --collection <id>` from a one-column ids CSV (a
  `--ids` input, P2 scope: the CSV's conference columns are optional for `policy: all`), verify, report. No judge, no
  curate, no `talk_metadata` rows, no shorts-candidate judging in the loop (R6 handles shorts).
- **R3 Caps for openrig.** 10 videos or 120 billed minutes per week, within the shared 0.5 GB weekly proxy cap and the
  wallet grant (TALKS_INGEST_AGENT 1.7). Above the cap the digest lists the rest and the owner picks. Apply gate: same as
  Talks (owner "go" per week for the first four weeks, then auto-apply within caps). This is the owner's own channel, so
  auto-apply carries no curation risk; the gate exists for the money only.
- **R4 Public surface, deferred to the owner (D1).** If the owner wants `/openrig` public: a registry entry (`env:
  OPENRIG_COLLECTION_ID`, `pagePath: '/openrig'`, title "OpenRig"), a filter-less adapter (`filterFields: []`, `validate`
  rejects any filter with 400, `resolve` returns null, `facets` returns `published_at` and `title` from the video row,
  `summary` counts completed videos with tagline "Ask the OpenRig videos"), the page's two talk strings moved into the
  registry record (`citationNoun`, `placeholder`) so the component stays shared, route `/openrig` in `App.tsx`, `app.ts`
  SPA list and BOTH ingress files, configmap + kustomization entries, `search_openrig` MCP tool (shim 0.3.3), the
  OpenAPI path (lead), NO_COUNT rules (no video count in prose). One api-service deploy. If the owner wants dashboard
  only, none of this ships and the collection stays reachable by token and by the widget.
- **R5 Widget.** No code for day one: the owner creates the widget with `POST /api/widgets {name, channelId:
  <collection id>}` (the lead can do it with the owner's session on their word), then sets the daily cap on the widget's
  billing page and embeds the snippet on the OpenRig site. Durable, small: the widget-create dropdown also lists
  `/api/collections` under a "Collections" group (one view change, one test). The widget's answers are the widget fee
  path ($0.02 per answer, daily cap), unchanged.
- **R6 Shorts target.** The pilot's mining chain takes `--target <name>` (default `talks`, byte-identical outputs for
  the default so evals E01-E18/S01-S02 are untouched). A target is a directory `mine/targets/<name>/` holding
  `corpus/`, `candidates.json`, `batches/`, `judged/`, `catalog.json`, `top20.md`, and a `target.json` {collection_id,
  token_path, label, comment_link}. `fetch.py` reads the id and token path from it (`~/llmx-pilot/openrig.json`, never
  printed, never in the repo). The judge prompt (`evals/prompts/moment-judge.md`, frozen) is reused verbatim with the
  target label passed as the one variable it already takes for the talk title; no re-labelling, J01 unchanged. The
  "488 talks" literal in `rank.py:25` becomes the target's corpus count (internal file; NO_COUNT governs outward text
  only). First-comment link for openrig shorts: `comment_link` from `target.json` (D2). A new eval E19: `--target
  openrig` writes under `mine/targets/openrig/` and leaves `mine/corpus`, `catalog.json`, `top20.md` unchanged.
- **R7 Social posts that track the project.** Out of this packet beyond R6: the shorts pipeline (hook review, voice
  lint, posting rules) applies as is. A release-note short per OpenRig release is a later packet once two openrig
  shorts have posted and the owner has seen the numbers.
- **R8 Order.** (1) lead: §2 record of the day-one ingest (job outcome, 8/8 or not, minutes, cost). (2) builder P1:
  seeds v2 + the `policy: all` path, folded into TALKS_INGEST_AGENT P2/P3 scope before they start (one row, not two).
  (3) builder P2: pilot `--target` + E19, then the first `mine/targets/openrig/top20.md` for the owner's pick. (4) R4
  only on D1. (5) R5's dropdown change rides any api-service deploy.

### 1.3 Owner decisions

- **D1** Public page `/openrig` (R4; one deploy, the page and an MCP tool outward) or dashboard-only for now.
  Recommendation: dashboard-only until the channel passes about 20 videos; the collection is already queryable by
  token and by the widget.
- **D2** First-comment link for openrig shorts: the OpenRig site, the YouTube channel, or (after D1) llmexpert.io/openrig.
- **D3** Weekly cap and apply gate for openrig as in R3 (10 videos / 120 min / week, owner "go" for four weeks then
  auto), or auto from week one.

### 1.4 Scope and bar (for the rows, created on the owner's answers)

- P1 (rag-widget scripts + platform seeds): `docs/talks/seeds.yml` v2; `scripts/talks/discover.ts` reads collections,
  channels (yt-dlp `https://www.youtube.com/channel/<id>/videos --flat-playlist`), `policy`; `select.ts` skips the judge
  for `policy: all`; `ingest.ts --ids`. Tests per path. Full bar on the lead's slot.
- P2 (pilot): `mine/{fetch,windows,rank}.py --target`, `mine/targets/openrig/target.json`, E19; `python3 evals/run.py`
  all green; `check/voice.py` untouched.
- R4 (rag-widget, on D1): the files in R4; full bar; both ingress files; NO_COUNT test on the new page header.

### 1.5 Not verified

- Whether `/collections` on the dashboard offers chat for a `kind: collection` row (the owner's "dedicated chat").
  If not, dashboard chat for OpenRig is the widget's Test Chat, or a small `/collections/:id/chat` route, ruled later.
- The day-one ingest outcome (job `e173bb77`): the lead records it in §2.
- yt-dlp's uploads listing for the channel (`--flat-playlist` over `/videos`) was not run; it is the same call the
  LangChain listing used for playlists, on a channel URL.
- The judge prompt's fit for product walkthroughs rather than talks: the first openrig top-20 is the test; if scores
  bunch, R6 gets a target-specific rubric line as a ruling, not a prompt fork.

## §2 Day-one ingest (lead)

- Owner "go openrig" 17:20Z 2026-12-20. Collection created 17:20:56Z via `/v1/collections` through the MCP shim: id
  `b0290acf-cfec-4ff6-af2f-a1dfac0e61f3`, title "OpenRig", `kind: collection`, private, own Qdrant collection. The
  `ct_` token is stored outside the repos (`~/llmx-pilot/.openrig-collection-token`, mode 600), never printed.
- Job `e173bb77` from quote `qt_Msm1…` (channel URL expansion, shorts included): 8 requested / 8 accepted / 8
  completed / 0 failed, 125 billed minutes, $1.25 charged, nothing credited back. Started 17:21:04Z, completed
  17:23:25Z (2 min 21 s for 125 minutes of video: captions, no Whisper fallback needed).
- Verified live: one query (`$0.02`) answered with five citations across four of the eight videos with deep links.
- Account: the shim's key belongs to the owner's gannsystems account, so the collection sits there; Conference Talks
  sits under the owner's other account. The dashboard widget must be created while signed in to the gannsystems
  account. (1.5's "flat-playlist over /videos" was run by the lead at 17:19Z: 8 videos, 122 min, same ids as the quote.)

## §3 R5 widget dropdown (lead)

- Owner hit it live 17:34Z ("OpenRig is not in the list"). Builder row 17:35Z, reviewed clear 17:41Z at e215e13
  (tsc 0, eslint 0/1099, jest 2949/0), merged to rag-widget `main` = `e215e13`. The dropdown now lists the user's API
  collections under a "Collections" group. Ships with the pending TALKS_INGEST_AGENT P1 api-service deploy.
- §3 deployed 18:20Z 2026-12-20 with TALKS_INGEST_AGENT P1 (api-service `4807029`); owner to confirm OpenRig appears in the dropdown.
- **Widget created** by the owner 01:25Z 2026-12-21 in the gannsystems account (Google sign-in), after the dropdown
  showed only the gmail account's three auto-named test collections at 01:17Z. R5 confirmed end to end.

### 1.3a Owner decisions recorded (01:32Z 2026-12-21)

- **D1** dashboard-only for now (no `/openrig` public page; R4 stays deferred until the channel passes ~20 videos).
- **D2** first-comment link for OpenRig shorts: the OpenRig YouTube channel.
- **D3** auto from week one: the weekly loop applies within the cap (10 videos / 120 min / week) with no per-week "go".
  The owner's words: "All recommended, run it on its own from week one."
- **R6 reviewed clear** at pilot `mine/targets` d94758f (01:39Z 2026-12-21): `--target openrig`, E19, `mine/targets/openrig/top20.md`
  with 6 moments from 8 videos (two at score 7, none 8; the music video has a 3-word transcript). Pilot `main` took
  `mine/langchain-interrupt` (f62a02c) first; `mine/targets` conflicts in windows.py / rank.py / evals/RESULTS.md, so
  the builder rebased it (f79dd09, reviewed clear 01:41Z) and pilot `main` is at f79dd09 with both lists. The list is with the owner for a "do openrig N" pick.
