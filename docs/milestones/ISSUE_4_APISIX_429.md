# Issue #4 — APISIX 429 bodies and Retry-After (rag-widget gateway config only)

Packet lead → planner, 2026-10-19 22:30Z. GitHub randallgann/llmexpert-platform#4. Repo: rag-widget `main` @ `b5dc2e9`.
Scope: **rag-widget `kubernetes/base/apisix/`** (and the production overlay if it carries APISIX config) plus the kubernetes unit tests
that cover it. No Node code, no `/v1` controllers, no contract change unless the planner finds the 429 shape in `openapi/openapi-v1.yaml`
disagrees with what will ship (then the lead edits the contract). Hard stops per CLAUDE.local.md; host resource rule in force.

## 0. Intent (lead)
Today the gateway's `limit-count` plugin answers 429 with `{"error_msg": "<the whole body as a string>"}` and no `Retry-After`, on every
route (observed in T3-P4 and T4-P3). Done when: a 429 on `/v1/*` is `application/problem+json` (the same shape `problemDetails.ts`
emits for `rate-limited`, with `retry_after`), a 429 on `/mcp` is a JSON-RPC error object, both carry `Retry-After: <seconds>`
(the plugin's window remainder or the configured window), covered by the kubernetes unit tests and one live check after apply.
Prefer one mechanism (a response-rewrite on status 429 per route group) over per-route copies. Deploy = `kubectl apply` of the rendered
APISIX config by the lead on the owner's word, with `kubectl diff` first and a live 429 reproduced with a throttle key.
