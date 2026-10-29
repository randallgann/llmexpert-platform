# Conference Talks: listing texts (TC4 prep; docs only, nothing submitted)

Planner, 2026-10-25 19:4xZ. Every text below is checked against the live surface at that time: `POST /mcp` `initialize` and `tools/list`
(keyless, 200, 14 tools, `serverInfo` llmexpert-mcp-shim **0.3.0**, protocol 2025-06-18), `GET /.well-known/x402` (3 resources on
`eip155:8453`, including `POST /v1/search/talks`), and `mcp-shim/registry/server.json` at rag-widget `e1a479f` (= live). **Every submission
below is the owner's word, in chat, at that time** (CLAUDE.md hard stop). The rig submits nothing.

## 0. Facts that changed since §2 TC4 was written

- **The registry already carries three active versions:** `io.llmexpert/transcription` **0.2.0** (2026-10-18), **0.2.1** (10-20) and
  **0.2.3** (10-22), all `active`. §2 TC4's "0.2.1 is also unpublished" is stale. 0.2.2, 0.2.4 and 0.3.0 are not published.
  Published versions are immutable and cannot be deleted; the live server reports 0.3.0, so the registry is one version behind.
- **The apex TXT for registry DNS auth exists:** `llmexpert.io. TXT "v=MCPv1; k=ed25519; p=…"`. So the owner already holds the
  matching private key (used for 0.2.x). No new record is needed for 0.3.0.
- **`_glama-claim.llmexpert.io` has no TXT yet.**
- **The schema (2025-12-11) has no pricing, cost or fee field, and caps `description` at 100 characters** (`title` 100, `name` 200). The
  live description is 96 characters, so price and free allowance don't fit by appending: it must be rewritten.
- **rag-widget README nit (not TC4):** `mcp-shim/README.md` ~:206 lists the Bazaar resources as `/v1/transcribe` and
  `/v1/collections/{id}/query` only; `/.well-known/x402` now lists `/v1/search/talks` too. A one-line docs fix for the next
  rag-widget change.

## 1. Official MCP Registry: republish as 0.3.0

**What 0.3.0 changes in `server.json`** (vs. the published 0.2.3):
- `version`: `"0.3.0"`;
- `description`: rewritten to carry the price and the free allowance (proposal below), within 100 characters;
- the `Authorization` header `description` already names `search_talks` among the x402-payable tools (at `e1a479f`).

**Description proposal (99 characters; the owner picks or edits):**

> Cited Q&A over 2026 conference talks and YouTube videos. $0.02/query, free daily tier, key or x402.

Alternatives, all ≤100:
- `Search 490 2026 conference talks, cited to the second. $0.02/query or free daily tier. Key or x402.` (99; the count will date)
- `Cited answers from 490 2026 AI/dev conference talks + your YouTube videos. $0.02/query, free tier.` (98)

The `title` (`LLMExpert: cited Q&A over YouTube videos`, 40 chars) could become `LLMExpert: cited Q&A over conference talks and
YouTube videos` (61). Optional.

**Steps the lead runs** (the owner's word first; the private key stays in the owner's shell or a k8s Secret, never in the repo, a doc or a
log):
1. In rag-widget at the live head (`e1a479f` or the pushed `main`), edit `mcp-shim/registry/server.json`: the description (and title, if
   chosen). The version is already `0.3.0`. Commit it as a docs/config change; the shim image needs no rebuild for this file.
2. `mcp-publisher login dns --domain llmexpert.io --private-key "$PRIVATE_KEY"` where `$PRIVATE_KEY` is the **hex seed** of the existing
   Ed25519 key (`openssl pkey -in key.pem -noout -text | grep -A3 "priv:" | tail -n +2 | tr -d ' :\n'`), the same key whose public half
   is in the apex TXT. If that key is lost: generate a new one, replace the apex TXT value, wait for propagation, then log in.
3. From `rag-widget/mcp-shim/registry/`: `mcp-publisher publish` (optionally `mcp-publisher validate` first).
4. Verify read-only: `curl "https://registry.modelcontextprotocol.io/v0/servers?search=io.llmexpert/transcription"` shows **0.3.0
   active** with the new description. 0.2.x stays listed (immutable).
5. Record the publish in `TALKS_COLLECTION_PLAN.md`.

**Notes:** the remote URL `https://llmexpert.io/mcp` is public (verified). One remote URL belongs to one server name. The registry is
"preview": data resets are possible.

## 2. Smithery: submit by URL

**2026-10-29: closed to new servers.** The owner's submit (namespace forced to `gannhometech`, id `transcription`, one optional
`apiKey` → `Authorization` parameter) failed at Connect with `403 {"error":"Updating servers has been removed. Contact support@smithery.ai."}`.
Others report the same 403 for new servers since about 10-17. `smithery.ai/future`: connection services (run.tools URLs, API, accounts,
CLI) shut down **2026-10-31**; the site stays as a public, non-proxied directory (Arcade.dev). No submission path is documented. Nothing to do;
re-check at the monthly review. Record: `TALKS_COLLECTION_PLAN.md` §12.2.

**Verified:** the keyless scan works. `tools/list` with user-agent `SmitheryBot/1.0`, no key, returns 200 with 14 tools; `initialize`
returns 200. `/.well-known/mcp/server-card.json` is 404, which is fine: the card is only a fallback when scanning fails.

**Steps (owner, in chat first; then the owner or lead at smithery.ai):**
1. `https://smithery.ai/new` → enter the public HTTPS URL `https://llmexpert.io/mcp` → complete the publishing flow. CLI equivalent:
   `smithery mcp publish "https://llmexpert.io/mcp" -n @llmexpert/transcription`.
2. No `smithery.yaml` is needed for a URL server. No config schema: the server works keyless.

**Text (for whatever name/description fields the flow shows; unconfirmed which exist):**
- Name: `LLMExpert Transcription`
- Description: `Cited Q&A over 2026 conference talks (search_talks) and your YouTube videos; transcripts. $0.02/query or a free daily
  tier; API key or x402 USDC.`
- Tags: `youtube`, `transcription`, `rag`, `conference-talks`, `x402`

**Known gap to accept:** Smithery's auth detection is OAuth-only (a 401 per RFC 9728). Our server is keyless for `initialize`/`tools/list`
and the free tier, and paid tools answer x402 **402**, not 401. Smithery will list the server as public/no-auth; in its playground a
paid call shows the 402 result. That is accurate, not broken. Smithery's banner: its MCP Proxy and managed identity shut down on October
31; we don't use either (bring-your-own hosting).

## 3. Glama: connector plus a DNS claim

**2026-10-29: Glama already lists the server** (ingested from the registry) at
`https://glama.ai/mcp/connectors/io.llmexpert/transcription`, unclaimed. Skip step 1; only the claim (step 2) remains. Record:
`TALKS_COLLECTION_PLAN.md` §12.2.

**Steps (owner's word first):**
1. Glama → "Add MCP Server → Connector": name `LLMExpert Transcription`; short description as in §2; server URL
   `https://llmexpert.io/mcp` (streamable-http). Skip the private test credentials: the server answers keyless. Glama indexes only
   "healthy" connectors, which our keyless `initialize` satisfies.
2. **Claim the domain** (once, per domain): Glama shows a token. Add at Namecheap, **Advanced DNS → TXT record**:
   - **Host:** `_glama-claim` (Namecheap appends `.llmexpert.io`)
   - **Value:** exactly the token Glama displays (its format is Glama-generated; it isn't published, so copy it from the claim page)
   - TTL: automatic.
   Glama re-checks daily; a seven-day grace applies if the record disappears. This is the route chosen in §2 TC4: the HTTP alternative
   (`/.well-known/glama.json`) would need a new path through both ingress files.
3. **Registry ingestion:** Glama ingests the official registry and, for `io.llmexpert/*`, verifies `llmexpert.io`. **By default, registry
   updates overwrite the connector's name, description and URL**, so keep the registry description (§1) as the canonical text, or
   enable "Use Glama listing details as the source of truth" in Glama if a longer description is wanted there. Do the registry 0.3.0
   publish before the Glama connector, so Glama's first ingest is current.

## 4. PulseMCP: paused; nothing to submit

- `https://www.pulsemcp.com/submit` (page "Last updated: September 3, 2026"): "Apologies, submissions and changes are temporarily paused …
  We are not accepting new MCP server or client submissions right now, and we are not making changes to existing listings."
- Its advice: publish to the official registry first; "we will pick it up automatically once we are back". So §1 covers PulseMCP for
  later; **no action now**. Re-check the page before each monthly review. (My own fetch of the page was blocked by its bot protection
  with a 403; the text above is from the research agent's read today.)

## 5. Others (one line each, optional, owner's call)

- mcp.so: no documented submission; an undocumented `POST https://mcp.so/api/submit-project {url}` exists (unconfirmed). Skip.
- Cursor: no directory; distribution is an "Add to Cursor" deeplink on our own docs page. A docs-site item, not a listing.

## 6. Order and gates

1. Registry 0.3.0 (§1): the one lever that feeds Glama now and PulseMCP later.
2. Glama connector + DNS claim (§3).
3. Smithery (§2).
4. PulseMCP: automatic, later (§4).

Each step: the owner's word in chat → the lead runs it → the result recorded in `TALKS_COLLECTION_PLAN.md` with the read-only verification
URL. **Registry 0.3.0 published 2026-10-29** (§12.1 of the plan); Glama is listed and claimed (2026-10-29); Smithery is closed to new servers (§2).
