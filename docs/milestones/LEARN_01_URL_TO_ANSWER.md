# LEARN-01: "A YouTube URL becomes a timestamped answer" (week 2 of the learning-platform plan)

**Owner's word:** `docs/LEARNING_PLATFORM_DIRECTION.md` §6 (2026-12-11). Follows LEARN-00 (`docs/learn/00-tour.md`), which names this path in
one section; this walkthrough is that section at full depth.

## Why

This is the one pipeline that makes the product what it is, and the one most readers come for: ingest, transcription, chunking, embedding,
retrieval, and an answer that opens the video at the second it was said. It touches four services and both stores, so it is also the best
single tour of the service boundaries.

## Outcome

`docs/learn/01-url-to-answer.md` in this repo, for a developer who has read the tour:

1. **The request.** What the dashboard sends when a channel or video URL is added (route, controller, validation, the row it creates), at a
   named rag-widget commit.
2. **The hop to the worker.** The Pub/Sub message: topic, payload shape, who publishes, who subscribes, what happens on failure and on a
   duplicate (the stale-job sweep, ISSUE_8, and the fail-fast captions hotfix are the real stories here).
3. **Transcription.** In the worker repo: yt-dlp, captions-first with the Whisper fallback (Replicate), the audio bitrate decision
   (ISSUE_18), the proxy chain and why it exists (the datacenter-IP problem), the output written to GCS.
4. **Chunks and vectors.** Who reads the transcript back, how it is chunked, the embedding call, the Qdrant collection it lands in and the
   resolver that names it (`cc-{userId}-{contextId}-{type}`; why renaming is forbidden), the Postgres rows that mirror it
   (`WIDGETS_VS_CHANNELS.md`, checked against code).
5. **The question.** The widget call, the chat service's retrieval (Semantic Kernel + Kernel Memory over Qdrant), how the citation carries a
   timestamp, and how the widget turns it into a link that opens the video at that second (ISSUE_2, ISSUE_13).
6. **Try it.** The exact sequence a reader can run against the live site today (a public collection or the Talks page) to see each stage's
   evidence: the job status, the citation, the deep link. No account needed.
7. **What we would do differently.** Three honest notes from the packets (not invented).

## Facts first (read-only; cite commits)

rag-widget `origin/main`; `video-processing-service` `origin/main`; chat-copilot `main` (private; the lead confirms the commit); the packets
named above; `SK_QDRANT_DATA_FLOW.md`. Where a doc and the code disagree, the code wins and the doc is marked historical in the reading map.

## Scope and bars

- **Repo and paths:** llmexpert-platform, `docs/learn/01-url-to-answer.md` plus one Mermaid sequence diagram under `docs/learn/diagrams/`.
  No code edits in any repo.
- **Bar:** every anchor resolves at its named commit (reviewer opens each); the "Try it" sequence works for the reviewer on the live site
  without an account; under 3,000 words excluding the diagram; no secrets, emails, the server IP, or collection names from real users
  (use the public Talks collection as the example); nothing from the GKE/VKE era presented as current.
- **Hand-offs:** planner writes; reviewer reads cold, opens anchors, runs "Try it"; lead merges, adds the entry to the viewer's DOCS list and
  the reading map in the tour, records it in the direction doc.
- **Branch:** `learn/01-url-to-answer` off this repo's `main` at the time of starting.
- **Start:** after LEARN-00 is merged, so the tour's section numbers and anchors are fixed.
