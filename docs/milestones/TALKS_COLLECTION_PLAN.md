# Conference Talks — a curated, public, pay-per-query collection

Source: owner decision 2026-10-20, relayed from the owner's job-search session as queue item
`qitem-20261020235141-9b1732859f8bc793` and pasted into the lead's pane by the owner. Plan first, get the plan to the
owner, then build milestone by milestone through review as usual.

## §0 Lead brief

**What this is.** Captioned YouTube transcription is a commodity on the MCP registry (~141 servers, transcripts for
< $0.01; listing alone gets no traffic). No registry server covers conference or tech talks, which hold design rationale,
roadmaps and best practices that docs leave out. Our $0.05 query has to beat ~$0.005 web-search calls on curation and
timestamped citations. Captions-first ingest runs through the residential proxy (live since 2026-10-19), so ingest is
nearly free; the limit is the **5 GB proxy cap** the owner set.

**What to build (owner direction; the planner turns it into milestones):**
1. **Public collections.** A keyless collection is queryable today only by the wallet that paid for it. Add a
   public/curated collection that we own and maintain, which anyone can query per call (API key or x402), with a small
   free allowance (e.g. N free queries/day per key or payer).
2. **The collection.** ~300–500 talks from 2026 AI/dev conferences (AWS re:Invent, Google Cloud Next, KubeCon, AI Engineer
   World's Fair/Summit, PyCon, React Conf, Anthropic and OpenAI dev days). Captions-first; budget proxy bandwidth against the
   5 GB cap. Per-talk metadata: conference, year, speaker(s), title, video URL, publish date.
3. **A dedicated MCP tool**, e.g. `search_talks(question, conference?, year?, speaker?)` returning a cited answer and/or
   passages with video URL + `start_seconds`. 1:1 with a /v1 endpoint, per the shim's design.
4. **Listing + distribution.** Registry manifest update; prepared listings for Smithery, Glama, PulseMCP (check whether
   PulseMCP submissions are paused).
5. **Refresh path.** Weekly adds (cron or manual script). Plan it; may be a later milestone.
6. **Measurement.** Per-collection call counts, unique callers (keys/payers), repeat callers, free→paid conversion, enough
   to judge a 30-day test.

**Constraints.**
- Copyright / YouTube ToS: behave like search (short excerpts, links and timestamps back to the video), not
  full-transcript redistribution. Anything that would expose full transcripts of curated talks to non-owners (e.g. via
  `get_transcript`) is an **owner question**; do not decide it.
- Out of scope: repricing BYO ingest (separate owner decision, #16; `PRICING_COST_ANALYSIS.md`'s cost section predates
  captions-first and is stale), podcasts, hearings, earnings calls.
- Hard stops unchanged: no deploy, no spend (proxy plan changes, ingest beyond the test budget), no registry or directory
  submission (Smithery, Glama, PulseMCP, MCP Registry) without the owner's word in chat. State expected bandwidth and $
  before any ingest runs. Collection names come only from the resolver; no renames or re-ingests of existing collections.
- Base: rag-widget `main` @ 905b658 (includes the undeployed 2026-10-20 stack). Branch each milestone off `main` in its repo.

**Done for the planning step:** this doc gains, from the planner:
- **§1 Investigation** (read-only): how collections, ownership and x402 payer scoping work today; where "public" would plug in; what
  `get_transcript`, `get_source` and `list_sources` would expose; how metadata can be stored and filtered (Postgres vs Qdrant payload);
  how measurement could be recorded.
- **§2 Milestones** (TC1…TCn), each with scope, repos/files, tests, deploy needs (migrations, images) and live checks.
- **§3 Source list**: conferences with channel/playlist URLs, estimated talk count, total minutes, caption coverage, and proxy
  bandwidth per talk and total, measured against the 5 GB cap with the method stated.
- **§4 Pricing proposal**: free allowance and per-query price, with reasoning.
- **§5 Owner questions**: numbered, each with a recommended answer.

The lead reviews it and takes it to the owner before any build starts.
