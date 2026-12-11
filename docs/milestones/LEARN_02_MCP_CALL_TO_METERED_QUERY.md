# LEARN-02: "An MCP tool call becomes a metered query" (week 3 of the learning-platform plan)

**Owner's word:** `docs/LEARNING_PLATFORM_DIRECTION.md` §6 (2026-12-11), "free" for the paid gates: the metering and payment code is kept as
teaching material. Follows LEARN-00 (tour §2 path 3) and LEARN-01.

## Why

The other half of what this system is: a versioned REST API that AI agents call through an MCP server, with API keys, scopes, rate limits, a
prepaid dollar balance and a no-account path paid in USDC over x402. Few open codebases show a complete, running version of this. It is also
the place where the plan's "free, not monetized" decision has to be stated honestly: what is enforced today, what is kept as a working demo.

## Outcome

`docs/learn/02-mcp-call-to-metered-query.md` in this repo, for a developer who has read the tour:

1. **The tool call.** An MCP client lists tools and calls `search_talks`: the shim (`rag-widget/mcp-shim/`), its tool definitions, how it maps a
   tool call to one `/v1` request and forwards the bearer key unchanged. Why the shim is stateless and thin (M4).
2. **The gateway.** APISIX in front of `/v1` and `/mcp`: the route, the key-auth and rate-limit plugins, the 429 pregate and why it was moved
   there (ISSUE_4, M3). Where the limits live and how a change reaches production (etcd, the manifests).
3. **The key.** `/v1` API keys: creation, hashing, scopes, the per-key spend cap, the prepaid balance in dollars (ISSUE_34, ISSUE_15 token split,
   ISSUE_16 repricing). The `collection_query_events` row every call writes: caller kind, outcome, fee, source.
4. **The free path and the paid path.** Anonymous allowance (10 a day per visitor) vs. the x402 path: the 402 response, the payment header, the
   facilitator, settlement on Base, idempotency on 409/502 (T3, T4). State plainly which gates are enforced today and which are kept as a
   demonstration under the "free" decision (the lead confirms the live state before the planner writes it).
5. **The query itself.** From the gateway to the same retrieval LEARN-01 ends on; what differs for an API caller (envelope: `matched`,
   `session_id`, `usage`; no allowance field).
6. **Try it.** A reader with any MCP client (Claude Desktop, Cursor, `npx` inspector) adds the public MCP endpoint and calls `search_talks`
   without a key; then the same call with `curl` to `/v1/search/talks`; then what a 402 looks like, read-only (no payment required to see it).
7. **What we would do differently.** Three honest notes from the packets.

## Facts first (read-only; cite commits)

rag-widget `origin/main` (`mcp-shim/`, `src/api/`, `src/services/billing`, `src/services/x402`, `kubernetes/overlays/k3s` for APISIX);
`openapi/openapi-v1.yaml`; packets M3, M4, T1–T4, ISSUE_4, ISSUE_15, ISSUE_16, ISSUE_24, ISSUE_34, TALKS_LISTINGS. The lead supplies the live
enforcement state and the public MCP endpoint URL before writing starts (ask by `rig send`, don't infer from docs).

## Scope and bars

- **Repo and paths:** llmexpert-platform, `docs/learn/02-mcp-call-to-metered-query.md` + one Mermaid sequence diagram in `docs/learn/diagrams/`.
  No code edits anywhere. No payments made; the 402 is observed, not paid.
- **Bar:** every anchor resolves at its named commit (reviewer opens each); the Try-it MCP and curl steps work for the reviewer without a key;
  the enforcement statement matches what the lead confirmed live; under 3,000 words excluding the diagram; no secrets, wallet private material
  (the receive-only `X402_PAY_TO` and the USDC contract are fine), emails or the server IP; nothing from the GKE/VKE era as current.
- **Hand-offs:** planner writes in a worktree on branch `learn/02-mcp-metered` off main; reviewer reads cold, opens anchors, runs Try-it; lead
  merges, wires the viewer and the tour's reading map, records in the direction doc.
