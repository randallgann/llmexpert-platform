# LEARN-00: the architecture tour (week 1 of the learning-platform plan)

**Owner's word (2026-12-11 20:25Z):** "both, later, free, yes, written+shorts, keep, keep" to `docs/LEARNING_PLATFORM_DIRECTION.md`. §5 is
the plan; this is the first learning packet.

## Why

A reader who lands on any of the four public repos has code and 76 design notes, many describing earlier versions. Nothing tells them which
services exist today, what crosses each boundary, and where to read first. The tour is that page: the thing every later walkthrough links back
to.

## Outcome

`docs/learn/00-tour.md` in **this repo** (llmexpert-platform), written for a professional developer who has never seen the system:

1. **The system in one screen.** The five running services, the three stores (Postgres, Qdrant, Redis), the two Google Cloud pieces (Pub/Sub,
   GCS), the gateway and the ingress, as one diagram (Mermaid, rendered by `diagram-viewer/`) and one paragraph each. Only what runs in
   production today (the k3s overlay at rag-widget `origin/main`), nothing from the GKE/VKE era.
2. **Four request paths, one page each section**, with the exact code anchors at a named commit (`file:line`, linked):
   - a visitor's question in the widget becomes a timestamped answer;
   - a YouTube channel URL becomes chunks in Qdrant (ingest → Pub/Sub → worker → Whisper → chunks → embeddings);
   - an agent's MCP tool call becomes a metered `/v1` query (shim → APISIX → API key, scope, balance; x402 as the no-account path);
   - a deploy: image build → `k3s-push-image.sh` → rollout → rollback tag, as recorded in any T-series checklist.
3. **Where to read next.** A short map: which existing docs are current, which are historical, and the planned walkthroughs (direction §5).
4. **What it costs to run**, one table: the VM, GCP, Auth0, Replicate, with the monthly figures the lead supplies (not estimated by the
   planner).

## Facts first (read-only, cite the commit you read)

- rag-widget `origin/main` head and the k3s overlay (`kubernetes/overlays/k3s`): the deployments that actually exist.
- `openapi/openapi-v1.yaml` for the `/v1` surface; `rag-widget/mcp-shim/` for the tool list.
- `SK_QDRANT_DATA_FLOW.md` and `WIDGETS_VS_CHANNELS.md` for the retrieval model; check them against the code before repeating them.
- `docs/milestones/TRANSCRIPTION_API_PLAN.md` §T1–T4 for metering and x402; `TALKS_COLLECTION_PLAN.md` for public collections.
- The transcription worker's entry point and its Pub/Sub subscription name, from the worker repo and the k3s overlay.

## Scope and bars

- **Repo and paths:** llmexpert-platform, `docs/learn/00-tour.md` and a Mermaid source under `docs/learn/diagrams/`. Nothing in the service
  repos changes. No code edits.
- **Bar:** every code anchor resolves at the named commit (the reviewer opens each one); the diagram renders in `diagram-viewer/`; the
  reviewer, reading cold, can name the five services and trace the four paths without asking; no reference to GKE, VKE, Minikube or the
  Vultr registry as current; no secrets, emails or the server IP; under 2,500 words excluding the diagram.
- **Hand-offs:** planner writes it (this is a reading-and-writing task; the builder is not needed unless a diagram helper is wanted);
  reviewer reads cold and checks anchors; lead merges to main, adds the cost table, and records it in `LEARNING_PLATFORM_DIRECTION.md`.
- **Then:** LEARN-01, "A YouTube URL becomes a timestamped answer" (direction §5 week 2), its own packet.
