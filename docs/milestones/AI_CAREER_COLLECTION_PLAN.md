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
