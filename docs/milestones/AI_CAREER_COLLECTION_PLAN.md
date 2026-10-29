# AI Career collection (AC): AI engineering training, interview prep and the AI job market

**Owner's word (2026-10-23):** "I want a set of vectors specifically for AI engineering training, job training like interview questions related to AI roles, AI job market topics. I want to be able to ask anything of a vector channel, like give me a few interview questions I can start studying for an AI engineer role, or give me a specific topic an AI influencer on YouTube talked about this AI engineering topic, provide the video and timestamp." Then: "this should go along with TC3."

## Intent

A second house collection, built like Conference Talks (TALKS_COLLECTION_PLAN.md), answering questions such as:
- "Give me a few interview questions to start studying for an AI engineer role."
- "What did <creator> say about <AI engineering topic>? Give me the video and timestamp."

Answers are cited, each with the video URL and start time, as collection queries already return.

## Lead defaults (the owner can override; not yet confirmed)

- **Audience:** private first, on its own house account or the Talks account (planner proposes); public later, through the same mechanism as TC1/TC3.
- **Size to start:** about 20 channels × their ~30 most recent long-form videos (Shorts excluded), ≈12,000 min, ≈$120 internal list price, ≈3.6 GB proxy at the TC0/TC2 rate. Grow from gaps.
- **Topics:**
  - AI and ML engineering skills (LLM apps, RAG, agents, evals, fine-tuning, MLOps);
  - interview prep for AI, ML and LLM roles (question walkthroughs, mock interviews, system design for LLM apps);
  - the AI job market (hiring trends, salaries, roles, career advice);
  - AI influencers and educators explaining engineering topics.

## Planner asks (research only, no code yet)

1. **Source list:**
   - Channels and playlists per topic, each verified through the in-cluster Data API (as in TC2 curate): channel, videos, recent-video count, median length, caption likelihood.
   - The selection rule (recency, views, a minimum length).
   - A table like Talks §3, with minutes, $ and proxy estimates.
   - Nothing unverified.
2. **Metadata:** what to store per video so filters work: creator, topic tags, published date, and optionally content type (interview prep / skills / market). Prefer reusing TC2's `talk_metadata` shape, generalized, over a new table.
3. **Reuse TC3:** design `search_talks` (TC3) so the same endpoint and MCP pattern can serve a second house collection with its own filters, e.g. a generic collection search with per-collection filter fields, instead of duplicating it. Recommend the shape; the owner decides whether AC goes public.
4. **Ingest path:** reuse the TC2 tooling (curate → CSV review → credit → ingest → metadata), with the 64 KiB stdout fix (`process.exitCode`) folded in.

## Gates

- Same as Talks: the owner reviews the CSV; the credit, the ingest run, deploys and any public listing each need the owner's word.
- Hard stops per CLAUDE.md.

## §1 Planner research and plan (2026-10-23 19:4xZ; research only, no code)

### 1.1 Candidate source list: web-checked; **Data API verification is still pending**

**How these were checked:** every handle was checked against the live channel page today. Each recent-upload title and date comes from the
channel's RSS feed, and durations from its videos tab. Subscriber counts are the channel header's.

**Not yet verified, and not to be treated as verified:**
- captions on any video;
- recent long-form counts and median length through the Data API;
- what the listed playlists contain.

§1.5 step 1 turns this into a Data API-verified table (as TC2 curate did) **before** the owner reviews it.

| # | Channel | Handle | Topics | Fit | Recent long-form (2026, seen) |
|---|---|---|---|---|---|
| 1 | AI Engineer | @aiDotEngineer | skills, educators | practitioner talks: agents, evals, production | 2026-10-23 "Don't Trust Your AI Agents…" |
| 2 | Latent Space | @LatentSpacePod | skills, market, educators | the AI-engineer podcast, deep builder interviews | 2026-10-22, 1:25:33 |
| 3 | Sam Witteveen | @samwitteveenai | skills, educators | hands-on model and agent tooling explainers | 2026-10-02 |
| 4 | Prompt Engineering | @engineerprompt | skills, educators | model, RL and serving breakdowns | 2026-10-21, 16:17 |
| 5 | Dave Ebbelaar | @daveebbelaar | skills, market | Python AI-engineering builds and career Q&A | 2026-09-25, 34:24; 2026-10-20, 13:51 |
| 6 | Cole Medin | @ColeMedin | skills, educators | agentic coding and harness engineering | 2026-10-20, 16:19 |
| 7 | James Briggs | @jamesbriggs | skills | RAG and agents educator (output just resumed) | 2026-10-06 |
| 8 | IBM Technology | @IBMTechnology | skills, educators | whiteboard explainers (many 7–13 min, near the floor) | 2026-10-19, 10:48 |
| 9 | LangChain | @LangChain | skills | evals, agents, context engineering | 2026-10-23, 20:58 |
| 10 | Stanford Online: **only** the CME295 *Transformers & LLMs* lectures | @stanfordonline | skills | university LLM course | 2026-10-19, 1:43:27 |
| 11 | freeCodeCamp: **selected courses only** | @freecodecamp | skills | full courses (hybrid search, MCP, small models) | 2026-10-21, 1:00:19 |
| 12 | Krish Naik: the RAG, Agentic AI, MLOps and Finetuning playlists | @krishnaik06 | skills, market | GenAI and MLOps courses, AI job advice | 2026-10-23, 23:37; 2026-10-16, 1:05:12 |
| 13 | codebasics: the Agentic AI and Career Transition playlists | @codebasics | skills, interview, market | AI system design and career guidance | 2026-10-22 |
| 14 | Aishwarya Srinivasan | @AishwaryaSrinivasan | skills, market, educators | agentic RAG and AI-career interviews | 2026-10-14, 28:22 |
| 15 | Think in Models | @ThinkinModels | interview, skills | AI-engineer mock interviews and AI system design | 2026-10-10, 28:35; 2026-10-16, 38:31 |
| 16 | Hello Interview: the ML System Design and Mock Interviews playlists | @hello_interview | interview | system-design interview prep (ML playlist contents to be checked) | 2026-10-18, 24:34 |
| 17 | Jay Feng (Interview Query) | @iqjayfeng | interview, market | ML/AI interview walkthroughs and the AI jobs market | 2026-05-20, 23:58 (mostly Shorts) |
| 18 | Manifold AI Learning | @ManifoldAILearning | interview, skills | agentic-AI interview Q&A (a small channel that sells courses) | 2026-09-25, 12:36 |
| 19 | Marina Wyss | @MarinaWyssAI | market, skills | moving from SWE to AI engineering, salaries, roles | 2026-10-15, 13:17 |
| 20 | Tina Huang | @TinaHuang1 | market, educators | AI learning roadmaps and careers (drifting to lifestyle) | 2026-10-19, 25:32 |

**Runners-up:**
- Aced (formerly Exponent) @aced_io: its ML interview playlist looks stale;
- interviewing.io @interviewingio: general coding interviews, not ML;
- ByteByteGo @ByteByteGo: long-form is rare;
- Umar Jamil @umarjamilai: one 2026 upload;
- Andrej Karpathy @AndrejKarpathy: **no 2026 uploads**. Include only if the owner drops "active in 2026".

**Checked and dropped:** Emma Ding (inactive since 2023), DeepLearning.AI (promos), Trelis Research (pivoted), AI Explained (news), Luke
Barousse (analytics), DataInterview, Tech With Tim, Shaw Talebi.

**The weak topic is interview prep:** only 4 channels, all small. If the owner wants depth there, consider adding specific playlists
from runners-up such as Aced's *Machine Learning Interview Prep*, accepting older videos.

**Candidate playlist ids (format checked only):**
- Krish Naik:
  - RAG: `PLZoTAELRMXVM62BnrED5aQdPpVGuSKdT4`
  - Agentic: `PLZoTAELRMXVPC8r1xF68Gksi241DAtMsK`
  - MLOps: `PLZoTAELRMXVPf7ga5ywnGcsh_jXisjocx`
  - Finetuning: `PLZoTAELRMXVOQPRG7VAuHL--y97opD5GQ`
- codebasics:
  - Agentic AI: `PLeo1K3hjS3usQGem1bgRLPMpiQcfFn_CG`
  - Career Transition: `PLeo1K3hjS3utQi68NPvRgdl-6y9fJmUfh`
- Hello Interview:
  - ML System Design: `PL5q3E8eRUieUQCl6CAF4AlOZnmICKmAec`
  - Mock Interviews: `PL5q3E8eRUieUJPksWdes_M4eX2bDFyjOZ`
- Aced:
  - ML Interview Prep: `PLrtCHHeadkHqFEO69UiOj9BHA7pah-0fj`
- Think in Models:
  - Python for AI Interviews: `PLHN-Ikftz0BjIXtAR2Al-8iwOZv7GoJKm`

### 1.2 The selection rule (proposed)

Per source:
- long-form only: **≥ 10 min**, no Shorts and no live-stream marathons (> 180 min);
- **published in the last 12 months**;
- **the most recent N** (default 30);
- **a per-source cap of 900 minutes**, so podcast and course channels don't crowd out the rest (Latent Space, Stanford, freeCodeCamp
  run 60–100 min per video).

Playlist-scoped sources take their playlist's items. Recency, not views, because the topics (the job market, new tooling) date fast.

### 1.3 Size, $ and proxy (estimates; the Data API step replaces them)

- **About 20 sources × up to 900 min, so about 11,000–13,000 min.** That is about **$110–130** list price (at $0.01/min, an internal
  debit to the house wallet).
- **Proxy:** about 3.3–3.9 GB at TC2's measured 0.30 MB/min.
- **Cap check, for the owner (the important point):**
  - the Webshare plan is 10 GB, and usage was **2.2 GB before TC2**;
  - TC2 was projected at about 4.3 GB, and **its "after" reading is still outstanding** (§10.13);
  - if TC2 used what was projected, about 6.5 GB is used and **about 3.5 GB remains**, roughly the size of this whole collection.
  - **So:** read Webshare first. If the room is tight, either start with the 10 strongest sources (about half), or the owner adds
    bandwidth (spending, the owner's call).
- **Captions:** unchecked. Expect a higher Whisper share for podcasts and courses than TC2's 10%.

### 1.4 Metadata shape (recommendation)

- **A generic table for house collections, not another per-collection table:** migration **022 `house_item_metadata`**:
  `(video_id UUID PK → videos ON DELETE CASCADE, collection_id UUID NOT NULL → channels, source_label TEXT NOT NULL, source_slug TEXT NOT NULL,
  published_at TIMESTAMPTZ, people TEXT[] NOT NULL DEFAULT '{}', topics TEXT[] NOT NULL DEFAULT '{}', content_type TEXT, extra JSONB NOT NULL DEFAULT '{}')`.
  - Indexes on `(collection_id, source_slug)`, `(collection_id, content_type)`, and GIN on `topics` and `people`.
- **AI Career fills it as follows:**
  - `source_label`/`source_slug` = the creator (channel);
  - `people` = hosts and guests where parsable;
  - `topics` = a fixed vocabulary (`rag`, `agents`, `evals`, `fine-tuning`, `mlops`, `llm-apps`, `system-design`, `interview`, `salaries`,
    `hiring`, `career-switch`, `roadmap`);
  - `content_type` ∈ {`skills`, `interview_prep`, `market`}.
- **Talks stays on `talk_metadata` for now.** It is live with 488 rows and TC3 is being built on it; TC3's adapter isolates the table.
  Folding talks into `house_item_metadata` later is a small, optional migration plus an adapter change. **Not renaming a live table now**
  avoids coupling AI Career to TC3's build.
- **How topics are assigned:** keyword rules on title and description, plus playlist membership (e.g. Hello Interview *Mock Interviews* →
  `interview_prep`). They land in the CSV, and **the owner review fixes them**. No LLM classification, for cost and determinism; it can
  be revisited.

### 1.5 Reuse of TC3 and the ingest path

- **Search:** TC3's `POST /v1/search/{slug}` registry (TALKS §11.2) gets an `ai-career` entry and a career adapter over
  `house_item_metadata`:
  - filters: `creator` (slug), `topic` (from the vocabulary), `content_type`, `published_after` (a date);
  - facets: `{creator, topics, content_type, published_at, people}`.
  - **The MCP tool is `search_ai_career`.** No new route or billing.
  - **Audience:** private at first, so only the owning account's key can query (TC3 rule 4). Going public is the owner's call, and so
    is listing.
- **Account:** recommend **the existing "LLMExpert Talks" house account** (a new collection), so no new account, key or credential
  handling is needed. Wallet spend per collection still shows in the ledger descriptions. The alternative is a separate house account,
  which the owner creates.
- **Ingest tooling:** generalize TC2's scripts rather than copy them:
  - `sources.ts` becomes per collection (`--collection talks|ai-career`);
  - curate gains a `recency` selection mode, the per-source minute cap and the topics/content_type columns;
  - the metadata loader writes `house_item_metadata` for AI Career;
  - ingest is unchanged (it reads `youtube_id` from the CSV and skips what exists);
  - the 64 KiB stdout fix is already a TC3 rider (§11.2.9a).
- **The milestone after TC3 lands, AC1 (rag-widget):** migration 022 (all three validation orders, including a fresh `init.sql` +
  full replay, per #45), the generalized curate and metadata scripts, the career adapter and registry entry, the `search_ai_career`
  MCP tool (a version bump), and tests.

### 1.6 Run order and owner gates

1. **AC1 is built and deployed** (the owner's word): image + 022 + mcp-shim.
2. **Verification, owner-gated:** curate in `--resolve-only` mode in-cluster resolves every source and prints, per source: videos,
   recent long-form count, median minutes, the playlists' contents. Then the selection dry run.
3. **The owner reviews the verified table and the CSV:** sources, topics, the interview-prep depth, whether Karpathy is included.
4. **The Webshare check (§1.3), then the credit (about $120–130), then the ingest, then the metadata.**
5. Public and listing decisions are made separately (owner).

### 1.7 Owner questions (recommendations)

1. **Sources:** approve the 20, or swap in runners-up?
   - **Recommend:** the 20.
   - Add Aced's ML Interview Prep playlist, despite its age, to deepen interview prep.
   - Leave Karpathy out unless the owner wants classics.
2. **Account:** **Recommend** the Talks house account, as a new collection.
3. **Size and order:** **Recommend** reading Webshare first. If under 4 GB remains, ingest the 10 strongest sources first.
4. **Metadata:** **Recommend** the generic `house_item_metadata` (022), with talks moved into it later, optionally.
5. **Audience:** **Recommend** private until it has been used for a while, then the same public mechanism as Talks.
