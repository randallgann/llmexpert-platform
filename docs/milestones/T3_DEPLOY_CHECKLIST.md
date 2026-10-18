# T3 deploy checklist — rag-widget `release/t3` (x402 rail)

Prepared by intake-lead 2026-10-17. P1–P4 are code-complete, reviewed and closed
(`T3_BASELINE.md` §16, §18, §20, §23). Nothing pushed, applied or deployed. Deploy order: **Base
Sepolia first** (no CDP key needed), the mainnet $1 proof **last**, after the `x402-cdp` Secret exists.

## What ships

One image: `api-service` from rag-widget `release/t3` = **`1236748`** (fast-forward from `main`
`2496ba8`, 15 commits; P4 code head `b230b21`). Lead's independent run: 1807 passed / 0 failed, lint
0 / 1168, `tsc` clean. Plus manifests in the same branch:

| Piece | Change |
|---|---|
| Migration `018_x402.sql` | `x402_payments`, `collection_tokens`, `users.user_kind`, `channels.last_accessed_at`, FKs, `x402_credit` transaction type. Additive; `.down.sql`; validated 56 PASS both orders. The previous image keeps working. |
| APISIX | three new routes via the `apisix-config` ConfigMap: `v1-x402-pay` (POST transcribe + collection query, no `X-API-Key`, 10/min per client IP), `v1-x402-read` (six `ct_` token GETs, 60/min), `well-known-x402`. `v1-api` and `mcp-shim` byte-identical. `apply-config.sh` now substitutes `__INGRESS_CIDR__` and **refuses the placeholder**. |
| ConfigMap `gcp-config` | `X402_ENABLED true`, `X402_NETWORK eip155:84532`, `X402_PAY_TO 0xE83376A42D248166Df738112D922fb4f9a656B30`, `X402_FACILITATOR_URL ""` (default by network), `X402_PUBLIC_ORIGIN https://llmexpert.io`, `X402_MAX_TIMEOUT_SECONDS 120`, `X402_RPC_URL ""`, `X402_RETENTION_DAYS 30`, `X402_RETENTION_SWEEP_MINUTES 60`, `X402_RETENTION_BATCH 50`, **`APISIX_TRUSTED_INGRESS_CIDR` = `10.42.0.0/24`** (the lead fills it; placeholder in the branch). |
| api-service env | the `X402_*` keys from `gcp-config`; `CDP_API_KEY_ID` / `CDP_API_KEY_SECRET` from Secret `x402-cdp`, **optional**, so Sepolia starts without it. |
| Ingress | `/.well-known/x402` (Exact) → `apisix-gateway-svc:9080`, both ingress files. |
| Scripts | `scripts/x402/facilitator-probe.ts` (already run by the lead on Sepolia: PASS), `scripts/x402/buyer.ts` (`@x402/fetch` 2.28.0; key from `X402_BUYER_KEY` in the shell only), `scripts/x402-reconcile-credit.ts` (dry-run by default). |

Behaviour once live: a `POST /v1/transcribe` or `POST /v1/collections/{id}/query` **without** an API
key answers 402 with x402 v2 payment requirements (price = the normal quote, in USDC atomic units);
with a valid `PAYMENT-SIGNATURE` it verifies, settles via the facilitator, credits a per-address shadow
wallet, debits it through the normal accounting, and answers 202/200 with `PAYMENT-RESPONSE`, a
`payment` block and (on transcribe) a one-time `collection_token`. Keyed callers are unchanged.
Collection tokens (`Authorization: Bearer ct_…`) read job status, collection, sources and transcripts.
Shadow collections untouched for 30 days are deleted by the retention sweep.

## Steps

```bash
export KUBECONFIG=~/.kube/llmexpert-k3s
cd /Users/rgann/source/llmexpert-platform/rag-widget
git checkout release/t3 && git log --oneline -1            # expect 1236748

# 0. Fill the one placeholder (lead), commit on release/t3
sed -i '' 's#REPLACE_WITH_NODE_POD_CIDR#10.42.0.0/24#' kubernetes/overlays/production/gcp-config.yaml
git commit -am "k3s: APISIX_TRUSTED_INGRESS_CIDR for the single-node cluster"

# 1. Rollback tag of the running (T2) image
ssh root@64.177.115.211 'k3s ctr -n k8s.io images tag llmexpert.local/api-service:latest llmexpert.local/api-service:pre-t3'

# 2. Build + push + restart (migration 018 runs in the init container)
docker build --platform linux/amd64 -t llmexpert.local/api-service:latest .
scripts/production/k3s-push-image.sh llmexpert.local/api-service:latest api-service
POD=$(kubectl -n rag-widget get pod -l app=api-service --sort-by=.metadata.creationTimestamp -o jsonpath='{.items[-1].metadata.name}')
kubectl -n rag-widget logs "$POD" -c run-migrations | grep -E "018|complete"
kubectl -n rag-widget exec deploy/postgres -- psql -U postgres -d youtube_rag -c "\d x402_payments" | head -25

# 3. Apply the manifests (ConfigMap, ingress, APISIX route ConfigMap, env patch) and re-run the APISIX configure Job
kubectl -n rag-widget delete job apisix-configure --ignore-not-found
kubectl apply -k kubernetes/overlays/k3s
kubectl -n rag-widget wait --for=condition=complete job/apisix-configure --timeout=120s
kubectl -n rag-widget logs job/apisix-configure | tail -8             # five routes applied, no "placeholder" error
kubectl -n rag-widget rollout restart deploy/api-service && kubectl -n rag-widget rollout status deploy/api-service --timeout=300s   # picks up the new env
kubectl -n rag-widget logs deploy/api-service --tail=40 -c api-service | grep -iE "x402|retention|error"

# 4. Readiness, no money
curl -s https://llmexpert.io/.well-known/x402 | python3 -m json.tool          # 2 resources, Sepolia, payTo
curl -s -i -X POST https://llmexpert.io/v1/transcribe -H 'Content-Type: application/json' -d '{"url":"https://youtu.be/jNQXAC9IVRw"}' | grep -iE "^HTTP|payment-required|x402Version"   # 402 + header
X402_NETWORK=eip155:84532 X402_PAY_TO=0xE83376A42D248166Df738112D922fb4f9a656B30 X402_PUBLIC_ORIGIN=https://llmexpert.io npx ts-node --transpile-only scripts/x402/facilitator-probe.ts   # PASS
```

## Live checks — Base Sepolia (the plan's T3 verification)

Buyer wallet: `X402_BUYER_KEY` in your shell (the Sepolia test key from `T3_WALLET_SETUP.md` §C, funded
with test USDC at faucet.circle.com). The buyer script never prints the key; it prints the collection
token once, labelled.

1. **Unpaid 402 shape.** Step 4's 402: `accepts[0]` = `exact`, `eip155:84532`, USDC asset
   `0x036C…dCF7e`, `payTo` = ours, `amount` = the quote in micros, `extra.name` = `USDC`,
   `extra.quote_id` present; `extensions.bazaar` present. Repeating the identical body within the quote
   TTL returns the same `quote_id` (body-hash cache, no second YouTube expansion).
2. **Paid transcribe.** `npx ts-node --transpile-only scripts/x402/buyer.ts --origin https://llmexpert.io --url https://youtu.be/jNQXAC9IVRw`
   → 202 with `payment { tx_hash, payer, amount_atomic }`, `collection_token` once, `PAYMENT-RESPONSE`
   header. DB: `x402_payments` row `settled` with the tx hash; `users` row `user_kind='x402_payer'`,
   `auth0_id = x402|eip155:84532:<addr>`; `token_transactions`: `x402_credit` then `ingest` of the same
   amount, `api_key_id NULL`; `ingest_jobs.x402_payment_id` set. USDC moved on
   sepolia.basescan.org to the pay-to.
3. **Token reads.** With `Authorization: Bearer <ct_>`: `GET /v1/jobs/{id}` polls to `completed`;
   `GET /v1/collections/{id}`; `GET /v1/videos/jNQXAC9IVRw/transcript` (no `collection_id`) → 200.
   Without a key or token → 401; the token on `POST /v1/collections/{id}/sources` → 403.
4. **Paid query.** `buyer.ts --collection <id> --query "What is said about elephants?"` → 200 with
   `usage.fee_usd 0.05`, `payment` block; a second `x402_payments` row; the answer is transcript-grounded.
5. **Wrong owner.** Query the same collection with a **different** Sepolia key → 403 before any
   settlement (no new `x402_payments` row, no USDC moved).
6. **Replay.** Re-send a captured `PAYMENT-SIGNATURE` → 409 `x402-replay`, nothing created. Pay the
   same `quote_id` again with a fresh nonce after it settled → 409 `x402-quote-replay`.
7. **Wrong amount.** A payment signed for less than `amount` (edit the buyer, or use a stale cheaper
   quote) → 402 with a fresh `PAYMENT-REQUIRED`, nothing settled.
8. **Refusal restores the quote.** An unfunded key → the facilitator refuses (402, nothing moved); the
   same `quote_id` then settles with a funded key and a new nonce (no 409).
9. **Rate limit.** 11 unpaid `POST /v1/transcribe` in a minute from one IP → the 11th is 429 (APISIX
   `{error_msg}` text/plain — known, no `Retry-After`); keyed calls from the same IP are unaffected.
10. **Reconcile dry-run.** `npx ts-node --transpile-only scripts/x402-reconcile-credit.ts` (dry-run)
    lists nothing to do; with a planted `unknown` row it reports the chain lookup it would make.
11. **Keyed surface unchanged.** T1/T2 checks: keyed transcribe 202, replay, 402 spend cap, channels
    list, collection query by key with citations behaviour as before.
12. **Logs.** No payload, signature, header, JWT or key in api-service logs (grep for `PAYMENT`,
    `0x` + 64 hex, `ct_`): only the one-line `x402-*` events with nonce/payer/tx.

## Mainnet proof (last; needs the `x402-cdp` Secret and a wallet with ~$2 USDC on Base)

```bash
kubectl -n rag-widget get secret x402-cdp -o jsonpath='{.data}' | python3 -c 'import sys,json;print(sorted(json.load(sys.stdin)))'   # both keys
# flip the network in gcp-config.yaml (X402_NETWORK eip155:8453), commit, apply, restart api-service
CDP_API_KEY_ID=… CDP_API_KEY_SECRET=… X402_NETWORK=eip155:8453 X402_PAY_TO=0xE833…6B30 X402_PUBLIC_ORIGIN=https://llmexpert.io npx ts-node --transpile-only scripts/x402/facilitator-probe.ts   # values from the shell only; PASS
```
Then one paid transcribe of a 1-minute video with the mainnet buyer key ($0.10): 202, tx on
basescan.org, USDC in Coinbase. Record the digest and the tx hash. Decide whether mainnet stays on or the
ConfigMap goes back to Sepolia.

## Rollback

`scripts/production/k3s-push-image.sh llmexpert.local/api-service:pre-t3 api-service` after retagging
`pre-t3` → `latest` on the node; set `X402_ENABLED "false"` (or re-apply the previous `gcp-config`) and
re-run the APISIX configure Job from the previous `apisix-config` (the new routes only match keyless
requests, so leaving them is harmless once `X402_ENABLED` is false: the app answers 503). Schema can
stay; `018_x402.down.sql` by hand if it must go.

## After

Tell intake-lead the result per check, the digest and the Sepolia/mainnet tx hashes. The lead records
them and updates the plan. Then merge `release/t3` into `main` and push (human). Open items carried:
`mcp-shim` per-IP limit on the ingress IP (T4); APISIX 429 without `Retry-After`; captions-first
blocked by the proxy pool (T2); chat-copilot citations.

## Result (2026-10-18)

Deployed by intake-lead on the owner's instruction: `release/t3` @ `3385433` (after the R18 header-size
rework), migration 018 applied, 5 APISIX routes, rollback image `api-service:pre-t3` on the node.
Sepolia live checks 1–9, 11, 12 **pass**; 10 (reconcile dry-run) **not verified** (no reconcilable row;
script not shipped in the image). Full table: `T3_BASELINE.md` §25c. **Mainnet proof passed 2026-10-18 17:00Z**: tx `0x02f162f67b0df3b4e18b374dbb8d9a53745bc60e0d8add68e169216ef650fca2` on Base, 0.10 USDC to the receive address; mainnet stays on (§25e).
