# T4 baseline and rulings — MCP tools, paid MCP, discovery

Lead's running record for T4 (plan: `TRANSCRIPTION_API_PLAN.md` §"T4"). Started 2026-10-18 on the
owner's "lets go ahead with T4". Sections are appended in order; rulings are numbered R1… and are
decisions the rig implements, not proposals.

## 1. Kickoff (2026-10-18 17:05Z)

- Starting point: rag-widget `main` @ `f46bc5c` (T3 complete, x402 live on Base mainnet, §27 follow-up
  merged but not yet in the running api-service image). mcp-shim image in the cluster predates T1–T3
  (M4 build; its six tools map the pre-T1 `/v1` surface).
- Scope (plan T4a/T4b): `mcp-shim/` tools `transcribe`, `create_collection`, `add_sources`, `quote`,
  `get_status`, `get_transcript`, `query_collection` on top of the existing six; tool descriptions carry
  prices and async polling guidance. Paid MCP: keyless calls carry the x402 payment in the tool call's
  `_meta` per the current x402 MCP convention, forwarded as `PAYMENT-SIGNATURE`; a 402 becomes a tool
  result with the requirements. Shim forwards the real client IP; tighter keyless per-IP limits in
  `kubernetes/base/apisix/routes/mcp-shim.json` (carries the T3 finding: `mcp-shim.json` limits on the
  ingress IP today). Registry/Bazaar listing: owner approval in chat before anything outward-facing.
- Verify: MCP Inspector against `https://llmexpert.io/mcp`; an x402 MCP client test on Sepolia (the
  production config is mainnet; the planner rules how the Sepolia test runs without flipping prod).
- Out of scope: chat-copilot, transcriptor, `/v1` app code unless a ruling says so.
- Baseline bar: rag-widget suite unchanged (T1 bar); `mcp-shim/` has its own jest/lint — the planner
  records the mcp-shim baseline numbers at `f46bc5c` in §2 before any change.
- Packet to plan-planner: see §2 when it lands.
