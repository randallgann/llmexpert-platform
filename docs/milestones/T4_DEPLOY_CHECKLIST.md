# T4 deploy checklist — MCP tools, paid MCP, edge routes, discovery

Prepared by intake-lead 2026-10-18 while P4 is in build. Runs after P4 closes and the owner says
"deploy". Record: `T4_BASELINE.md` §15 (deploy) and the plan's status table.

## What ships

| item | source | image / change |
|---|---|---|
| mcp-shim (13 tools, paid MCP, version 0.2.0, registry manifest) | `feat/t4-discovery` head (contains P1–P4) | `llmexpert.local/mcp-shim:latest` from `mcp-shim/Dockerfile` |
| APISIX routes (`mcp-shim` keyless catch-all + `mcp-shim-keyed`, real-ip, 60/1200 per client) | same branch | ConfigMap `apisix-config` via the overlay + `apisix-configure` Job; **no gateway restart** (static config unchanged) |
| api-service §27 follow-up (buyer cap, reconcile CLI in the image) | rag-widget `main` @ `f46bc5c` (already merged, not yet built) | `llmexpert.local/api-service:latest` — optional in this deploy; ride-along so the reconcile CLI exists in the pod |

No migration. No `/v1` code change in T4. No secrets (the registry publisher key, if the owner lists
the server, stays with the owner).

## Steps (lead, on the owner's instruction)

```bash
export KUBECONFIG=~/.kube/llmexpert-k3s
cd /Users/rgann/source/llmexpert-platform/rag-widget && git log --oneline -1 feat/t4-discovery   # the closed P4 head
# rollback tags on the node
ssh root@64.177.115.211 'k3s ctr -n k8s.io images tag --force llmexpert.local/mcp-shim:latest llmexpert.local/mcp-shim:pre-t4 && k3s ctr -n k8s.io images tag --force llmexpert.local/api-service:latest llmexpert.local/api-service:pre-t4'
# shim image (build from a throwaway worktree at the P4 head; never switch the shared tree)
docker build --platform linux/amd64 -t llmexpert.local/mcp-shim:latest -f mcp-shim/Dockerfile mcp-shim
scripts/production/k3s-push-image.sh llmexpert.local/mcp-shim:latest mcp-shim
# routes
kubectl diff -k kubernetes/overlays/k3s        # expect: apisix-config ConfigMap (two shim route files), Job
kubectl -n rag-widget delete job apisix-configure --ignore-not-found && kubectl apply -k kubernetes/overlays/k3s
kubectl -n rag-widget logs job/apisix-configure | tail -3   # six routes applied
# optional ride-along
docker build --platform linux/amd64 -t llmexpert.local/api-service:latest . && scripts/production/k3s-push-image.sh llmexpert.local/api-service:latest api-service
```

## Live checks

1. **Inspector `tools/list`** against `https://llmexpert.io/mcp` (keyless): 13 tools, `serverInfo.version 0.2.0`.
2. **Keyed `quote`** via `tools/call` with `Authorization: Bearer <fresh llm_live key>`: 200 result with
   `quote_id`, price; the key is seeded then deactivated (T3 recipe).
3. **Keyless `transcribe`** `tools/call` → PaymentRequired result (`isError`, `structuredContent.accepts[0].network eip155:8453`), no `_meta`.
4. **Paid keyless `query_collection`** with `scripts/x402/mcp-buyer.ts` from the throwaway buyer
   (mainnet, $0.05, collection `8535f901` is Sepolia-era: use a mainnet-paid collection → first a
   paid `transcribe --poll` of `jNQXAC9IVRw` at $0.10, then the query). Expect `_meta['x402/payment-response']`
   with the tx, receipt on basescan, +0.15 USDC at the receive address. Replay the query payload → 409 result with
   `payment_status`, no `accepts`, no second charge.
5. **`ct_` reads through the shim**: `get_status` / `get_transcript` with the collection token as bearer → 200 via the live `v1-x402-read` route.
6. **Rate limits**: 61 keyless `tools/list` in a minute → 61st 429 (body is the wrapped JSON-RPC, known); a keyed `tools/list` in the same minute 200.
7. **Keyed MCP unchanged**: `list_channels`, `get_usage` with the key → 200.
8. **Logs**: shim and api-service: no payload/signature/token strings; `X-Forwarded-For` seen by the shim equals the client address (one access-log line).
9. **Reconcile CLI present** (ride-along only): `kubectl -n rag-widget exec deploy/api-service -- node dist/scripts/x402-reconcile-credit.js` prints usage.

## Rollback

`scripts/production/k3s-push-image.sh llmexpert.local/mcp-shim:pre-t4 mcp-shim` (retag `pre-t4` → `latest` on the node first);
routes: re-apply the previous `apisix-config` ConfigMap from `main` and re-run the configure Job (the old single `mcp-shim` route id is updated in place, the `mcp-shim-keyed` route must be deleted via the Admin API or left: it only matches bearers and forwards to the same shim).

## After

Record results in `T4_BASELINE.md` §15 and the plan; merge `feat/t4-discovery` → `main` and push on the owner's "push"; the owner decides on the registry listing (README "Listing" section) and the name/DNS.

## Result (2026-10-18 22:50Z)

Deployed; all nine live checks pass (paid MCP on Base mainnet: $0.10 + $0.05 settled, replay 409).
The owner added the dashboard reskin (`feat/dashboard-reskin` @ `5b9d6c8`, lead ingress fix for
`/fonts` and `/llmexpert-brain.svg`) to the api-service ride-along. Full record: `T4_BASELINE.md` §15.
