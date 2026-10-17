# T3 — Coinbase and wallet setup for the x402 live checks (owner's steps)

Prepared by intake-lead 2026-10-17. Everything here is yours to do; the rig never holds a key.
Sources: the T3 section of `TRANSCRIPTION_API_PLAN.md`, and what already works in
`pineywoodsweb.com` (`cortex/stack/x402-agent-rail.md`: live on Base mainnet since 2026-10-05, Base
Sepolia rehearsed 2026-09-25). Where a step was already done for pineywoodsweb you can reuse it;
each step says so.

## What T3 needs from you, in one table

| Item | Public? | Where it goes | Reuse from pineywoodsweb? |
|---|---|---|---|
| A. Receiving address (`X402_PAY_TO`) on Base | yes | k3s overlay ConfigMap, plain env | **yes** — the same Coinbase-custodied Base address (`AGENT_USDC_ADDRESS` in that repo's root `.env`) receives USDC on Base and Base Sepolia alike |
| B. Coinbase CDP Secret API key (facilitator auth) | **no** | k8s Secret in namespace `rag-widget` | make a **second** key for llmexpert (same portal, same recipe); do not share the pineywoodsweb key across two deployments |
| C. Test buyer wallet on Base Sepolia + test USDC | key **no** | your shell / a gitignored env file for the client script | **yes** — `X402_TEST_KEY` (wallet `0x94d3…f718`) in pineywoodsweb's root `.env`, never funded with real money; top it up at the faucet |
| D. Mainnet buyer wallet with ~$2 USDC on Base | key **no** | your shell only, for the single $1 proof | whatever you used for pineywoodsweb's $1 test on 2026-10-02 |
| E. Facilitator URLs | yes | overlay ConfigMap | `https://x402.org/facilitator` (Base Sepolia, no key) and `https://api.cdp.coinbase.com/platform/v2/x402` (Base mainnet, CDP key) |

Nothing else: the facilitator pays the gas on EIP-3009 settlements, so neither wallet needs ETH.

## A. Receiving address (pay-to)

1. Coinbase app or coinbase.com → **Receive** → asset **USDC** → network **Base**. Copy the `0x…`
   address. If you already did this for pineywoodsweb, that address is the one; no need for a
   second.
2. It is a public value. Give it to me in chat as `X402_PAY_TO=0x…`; it goes into
   `kubernetes/overlays/k3s/` as a plain env var. Test USDC on Base Sepolia sent to the same address
   is harmless (it shows nowhere in Coinbase; the Sepolia balance is only visible on
   sepolia.basescan.org).
3. Sanity check (from pineywoodsweb's guardrails): the facilitator refuses a payment whose payer
   equals pay-to ("self_send_not_allowed"), so the test buyer wallet (C) must be a different address.

## B. Coinbase Developer Platform key (facilitator auth for mainnet)

1. Go to **portal.cdp.coinbase.com**, sign in with your Coinbase account. Create or pick a project
   (a separate "llmexpert" project keeps billing/usage separate from pineywoodsweb).
2. **API keys → Secret API Key → Create.** Choose **Ed25519**. Leave the IP allowlist **empty**
   (the k3s node has one IP today, but an allowlist breaks the moment it changes; pineywoodsweb
   learned this with Cloud Run). Name it `llmexpert-x402`.
3. The portal shows the **Key ID** and the **Secret** once. Do not paste either into chat, a
   file in a repo, or a queue packet. Put them straight into Kubernetes from your shell, typing
   the values at the prompt so they never land in shell history:

   ```bash
   export KUBECONFIG=~/.kube/llmexpert-k3s
   read -r CDP_ID && read -rs CDP_SECRET
   kubectl -n rag-widget create secret generic x402-cdp \
     --from-literal=CDP_API_KEY_ID="$CDP_ID" --from-literal=CDP_API_KEY_SECRET="$CDP_SECRET"
   unset CDP_ID CDP_SECRET
   kubectl -n rag-widget get secret x402-cdp -o jsonpath='{.data}' | python3 -c 'import sys,json;print(sorted(json.load(sys.stdin).keys()))'
   ```

   The secret format is the base64 one-line private key the portal gives for Ed25519 keys (the same
   shape pineywoodsweb stores in Secret Manager as `cdp-api-key-secret`). The app signs a fresh JWT
   per facilitator call with `@coinbase/cdp-sdk/auth` `generateJwt` — that is how pineywoodsweb does
   it and T3 will copy it.
4. Tell me only "x402-cdp secret created". The builder wires `secretKeyRef`s to it in the overlay.

The CDP facilitator is free to use; CDP may ask for a card on file for the project. No funds are
held there.

## C. Test buyer wallet on Base Sepolia (for every rehearsal)

1. Reuse pineywoodsweb's test key: `X402_TEST_KEY` in `~/source/pineywoodsweb.com/.env` (address
   `0x94d33b436dE555C452BB67Fa6C68aaDbBB34f718`). It was created as a throwaway and must never hold
   real funds. If you prefer a fresh one, the T3 client script (same design as
   `piney/scripts/x402-test-client.mjs`) prints a generated key when run without `--key`.
2. Fund it with **Base Sepolia USDC** at **faucet.circle.com**: pick network *Base Sepolia*, paste
   the wallet address, request (20 test USDC per request; T3's quotes are $0.10–$0.25, a transcript
   query $0.05, so 20 covers dozens of runs). No ETH needed.
3. Check the balance on `sepolia.basescan.org` (token USDC `0x036CbD53842c5426634e7929541eC2318f3dCF7e`
   on Base Sepolia). Keep the key in a gitignored env file for the client script, e.g.
   `~/source/llmexpert-platform/rag-widget/.env.x402-test` with `X402_TEST_KEY=0x…` (that path is
   covered by the repo's `.env*` ignore rule; I will not open it).

## D. Mainnet buyer wallet (the single $1 proof, last)

1. A self-custody key you control (not the Coinbase account itself — Coinbase does not sign
   EIP-3009 authorizations for you). Create one in Coinbase Wallet (or generate with the client
   script) and **send about $2 of USDC on the Base network** to it from Coinbase: *Send → USDC →
   network Base → that address*. Nothing else; the facilitator pays gas.
2. Keep that key out of every repo and packet. Run the mainnet proof yourself from your shell with
   `X402_NETWORK=base`; the money lands at the pay-to address from A, visible in Coinbase.
3. Never use a wallet with meaningful funds for a test client: it signs whatever a 402 asks for.

## E. Facilitators and what to verify before T3's first live check

- Base Sepolia: `https://x402.org/facilitator`, no key. Base mainnet: the CDP URL with the key from
  B. (pineywoodsweb review 2026-10-02: x402.org has **no** Base mainnet; a mainnet verify there
  answers "No facilitator registered".)
- Facts T3 copies from pineywoodsweb so you do not rediscover them: CDP answers an invalid payment
  with **HTTP 400** and an explicit `isValid:false` body (x402.org uses 200); the USDC EIP-712
  domain name is **"USD Coin"** on Base mainnet and **"USDC"** on Base Sepolia, version "2"; a wrong
  domain reverts in simulation with an unhelpful message; a 401 means the CDP key is wrong.
- Optional pre-check you can run today from pineywoodsweb's checkout with the new key in the shell
  only: `apps/web/scripts/x402-facilitator-probe.ts` (`--domain-only` needs no key). Exit 0 means
  the facilitator lists `exact` on the network and verify answers well-formed.

## Hand-off to the rig (what to send me, and how)

- In chat: `X402_PAY_TO=0x…`, the network for the first live check (`base-sepolia`), and
  "x402-cdp secret created" once B is done.
- Never in chat: the CDP secret, the test key, the mainnet key. If one is ever pasted anywhere,
  revoke it in the CDP portal / move the funds and rotate.

## What T3 reuses from pineywoodsweb (lead's finding for the planner)

`apps/web/lib/x402.ts` (564 lines, hand-rolled x402 **v1** over viem, no `@x402/*` packages):
network table with USDC addresses and EIP-712 domains, `buildRequirements`, `verifyPayment`,
`settlePayment`, CDP JWT auth per call, a failure taxonomy with secret redaction that never logs a
payload or JWT; `piney/scripts/x402-test-client.mjs` (87 lines: 402 → sign EIP-3009 → resend with
`X-PAYMENT`); `apps/web/scripts/x402-facilitator-probe.ts` (readiness probe) and
`x402-settle-check.ts` (chain reconciliation of settlements to the pay-to address). All proven on
Base Sepolia and, for the $1 route, on Base mainnet. The T3 plan assumed `@x402/core` + `@x402/evm`
v2 with per-request pricing; pineywoodsweb shows v1 with a body-dependent price works end to end
against CDP. Whether T3 copies that library or adopts the official packages is a P0 finding for the
planner and a lead ruling (see `T3_BASELINE.md`).
