# LLMExpert platform

The plans, contracts and build record behind [llmexpert.io](https://llmexpert.io): a production RAG platform (YouTube and document
ingest, vector search, timestamped answers, a versioned API and an MCP server) running on one Kubernetes node.

**Since December 2026 this project exists to teach, not to sell.** The code is open, the live site is the reference deployment, and this
repo holds the part that is usually missing from open source: how each change was planned, built, verified and shipped. Start with
[`docs/LEARNING_PLATFORM_DIRECTION.md`](./docs/LEARNING_PLATFORM_DIRECTION.md).

## What is where

| Repo | What it is | Visibility |
|---|---|---|
| **this repo** | plans, milestone packets, the `/v1` OpenAPI contract, architecture notes, the agent-team operating file | public |
| [rag-widget](https://github.com/randallgann/rag-widget) | Express API, React dashboard, embeddable widget, MCP shim, migrations, Kubernetes manifests | public |
| [video-processing-service](https://github.com/randallgann/video-processing-service) | Python transcription worker (yt-dlp, Whisper) | public |
| [llmexpert-landing-page](https://github.com/randallgann/llmexpert-landing-page) | Next.js static landing site | public |
| llmexpert-chat-service | .NET Semantic Kernel chat service with Qdrant (derived from Microsoft's Chat Copilot) | public |

`./clone-repos.sh` clones the service repos into this folder; the private one is skipped without access.

## How it fits together

```
browser / widget / agent
        |
   nginx ingress  (k3s on one VM, cert-manager)
        |
   +----+-----------------+----------------+
   |                      |                |
landing page        APISIX gateway      dashboard + API  (rag-widget)
(static site)       (/v1, /mcp)              |
                          |             PostgreSQL
                      mcp-shim               |
                              Pub/Sub  <-----+----->  chat service + Qdrant
                                 |                    (retrieval and answers)
                        transcription worker
```

## Reading guide

- **Direction and plan:** `docs/LEARNING_PLATFORM_DIRECTION.md` (the current plan), `docs/PRODUCT_STRATEGY.md` (the earlier
  monetization analysis, kept as history).
- **How the system works:** `ARCHITECTURE_DIAGRAMS.md`, `SK_QDRANT_DATA_FLOW.md`, `WIDGETS_VS_CHANNELS.md`, `BOUNDARIES_AND_CONTRACTS.md`.
  `diagram-viewer/` renders the Mermaid diagrams locally (`./diagram-viewer/serve.sh`).
- **The API contract:** `openapi/openapi-v1.yaml`, browsable with `openapi/index.html`.
- **How changes were shipped:** `docs/milestones/`. Every feature since October 2026 has a packet: the owner's decision, the planner's
  facts and plan, the builder's head commit and bars, the reviewer's clearance, the lead's deploy record and rollback tag. Start with
  `TRANSCRIPTION_API_PLAN.md` and `TALKS_COLLECTION_PLAN.md`, then any `ISSUE_<n>_*.md`.
- **How the agent team works:** `docs/HOW_THE_AGENT_TEAM_WORKS.md`, the operating file the lead, planner, builder and reviewer seats run
  under (OpenRig).
- **Older notes** (`PROJECT_OVERVIEW.md`, `SHARING_STRATEGY.md`, `KNOWLEDGE_CONTEXT_ROADMAP.md`, the GKE and Minikube guides in
  `rag-widget/docs`) describe earlier versions of the system and are kept as they were written.

## Running the code

Each service repo has its own README with install, test and run steps. Production runs on a single k3s node from
`rag-widget/kubernetes/overlays/k3s`; the deploy procedure is in `rag-widget/scripts/production/` and recorded per change in the packets.
A local stack that needs no Google Cloud account is planned (`LEARNING_PLATFORM_DIRECTION.md` §5, weeks 3–4).

## License

MIT. See `LICENSE`.
