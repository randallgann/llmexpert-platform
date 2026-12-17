#!/usr/bin/env bash
# Offline tests for canary-transcribe.sh: a fake buyer prints canned buyer.ts output, and file:// URLs stand in for the Base RPC
# and the collection's source list. Nothing is paid and nothing leaves the machine.
# Usage: bash scripts/ops/canary-transcribe.test.sh
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
KEY=0x$(printf 'ab%.0s' $(seq 32))
TOKEN=ct_SECRETtoken1234567890
CID=11111111-2222-3333-4444-555555555555
ADDR=0x1234567890abcdef1234567890abcdef12345678
ASSET=0x833589fCD6eDb6E08f4c7C32D4f71b54bdA02913
printf '%s\n' "$KEY" > "$D/key"
mkdir -p "$D/origin/v1/channels/$CID"
cat > "$D/buyer.sh" <<'EOF'
#!/usr/bin/env bash
[ "${X402_BUYER_KEY:-}" = "$(cat "$FAKE_D/key")" ] && echo yes > "$FAKE_D/got-key"
printf '%s\n' "$*" > "$FAKE_D/argv"
[ -n "${FAKE_SLEEP:-}" ] && sleep "$FAKE_SLEEP"
cat "$FAKE_D/buyer.out"; exit "${FAKE_RC:-0}"
EOF

head_ok="buyer: $ADDR
spend cap per payment: \$0.05
1. unpaid: 402 POST https://llmexpert.io/v1/transcribe
   402 requirements: {\"network\":\"eip155:8453\",\"amount_atomic\":\"30000\",\"asset\":\"$ASSET\",\"pay_to\":\"0xpay\",\"max_timeout_seconds\":120,\"quote_id\":\"q\",\"quote_expires_at\":null}
2. signed authorization: {\"from\":\"$ADDR\",\"nonce_prefix\":\"0xabc…\"}
3. paid: 202
   collection_token (store this, shown once): $TOKEN
   body: {\"job_id\":\"j1\",\"collection_id\":\"$CID\",\"status\":\"queued\",\"collection_token\":\"[redacted]\"}"

FAILURES=0
run() { # name buyer-output source-json balance-hex [env...]
  local name="$1"; printf '%s\n' "$2" > "$D/buyer.out"; printf '%s' "$3" > "$D/origin/v1/channels/$CID/sources"
  printf '{"jsonrpc":"2.0","id":1,"result":"%s"}' "$4" > "$D/rpc.json"; shift 4
  rm -f "$D/got-key" "$D/canary/last.log"
  OUT=$(env FAKE_D="$D" LLMX_CANARY_KEY_FILE="$D/key" LLMX_CANARY_DIR="$D/canary" LLMX_RAG_WIDGET="$D" \
    LLMX_CANARY_BUYER="bash $D/buyer.sh" LLMX_CANARY_ORIGIN="file://$D/origin" LLMX_CANARY_RPC="file://$D/rpc.json" "$@" \
    bash "$HERE/canary-transcribe.sh"); RC=$?; CASE="$name"; LAST=$(echo "$OUT" | tail -1)
}
ok()  { if eval "$2"; then echo "PASS  $CASE: $1"; else echo "FAIL  $CASE: $1 (line: $LAST, rc $RC)"; FAILURES=$((FAILURES+1)); fi; }
nosecret() {
  ok "key never in the output or the log" "! grep -qF -- '${KEY#0x}' <<<\"\$OUT\" && ! grep -qF -- '${KEY#0x}' '$D/canary/last.log'"
  ok "token never in the output or the log" "! grep -qF SECRETtoken <<<\"\$OUT\" && ! grep -qF SECRETtoken '$D/canary/last.log'"
}

SRC_OK="{\"data\":[{\"transcript_source\":\"captions\",\"status\":\"ready\"}]}"
run "ok" "$head_ok
4. job: {\"status\":\"processing\"}
4. job: {\"status\":\"completed\",\"videos\":{\"total\":1}}
5. transcript: 200 Hello and welcome" "$SRC_OK" 0x4a1e70   # 4,857,456 micros = \$4.86
ok "stage ok with source, price and wallet" '[[ "$LAST" =~ ^canary:\ ok\ [0-9]+m[0-9]{2}s\ captions\ \$0\.03\ \|\ wallet\ \$4\.86$ ]]'
ok "exit 0" '[ "$RC" -eq 0 ]'
ok "the buyer got the key in its environment" '[ -s "$D/got-key" ]'
ok "the key is not on the buyer command line" "! grep -qF -- '${KEY#0x}' '$D/argv'"
ok "buyer args: fixture, poll, cap" 'grep -q -- "--url https://www.youtube.com/watch?v=f_uwKZIAeM0 --poll --max-usd 0.05" "$D/argv"'
ok "last.log is mode 600" '[ "$(stat -f %Lp "$D/canary/last.log" 2>/dev/null || stat -c %a "$D/canary/last.log")" = 600 ]'
ok "last.log keeps the run, token redacted" 'grep -q "ct_\[redacted\]" "$D/canary/last.log"'
nosecret

run "job failed" "$head_ok
4. job: {\"status\":\"failed\",\"videos\":{\"total\":1,\"failed\":1}}" \
  "{\"data\":[{\"status\":\"error\",\"error\":\"ERROR: [youtube] f_uwKZIAeM0: The page needs to be reloaded. | more\"}]}" 0x0f4240
ok "stage job with the source's error" '[[ "$LAST" == "canary: job "*"job failed: ERROR: [youtube] f_uwKZIAeM0: The page needs to be reloaded. more | wallet \$1.00" ]]'
ok "exit 1" '[ "$RC" -eq 1 ]'
nosecret

run "partial" "$head_ok
4. job: {\"status\":\"partial\"}" "{\"data\":[]}" 0x0
ok "stage job, no error recorded, wallet \$0.00" '[[ "$LAST" == "canary: job "*"job partial: no error recorded | wallet \$0.00" ]]'

run "402 refused" "buyer: $ADDR
spend cap per payment: \$0.05
1. unpaid: 503 POST https://llmexpert.io/v1/transcribe
   body: {\"title\":\"x402 not configured\"}" "" 0x0 FAKE_RC=1
ok "stage 402, no wallet read without requirements" '[[ "$LAST" == "canary: 402 "*"price discovery answered 503 | wallet ?" ]]'

run "payment refused" "$(printf '%s\n' "$head_ok" | sed 's/^3. paid: 202/3. paid: 402/')" "" 0x0 FAKE_RC=1
ok "stage payment (paid 402)" '[[ "$LAST" == "canary: payment "*"paid 402 | wallet \$0.00" ]]'

run "payment threw (spend cap)" "buyer: $ADDR
1. unpaid: 402 POST https://llmexpert.io/v1/transcribe
   402 requirements: {\"network\":\"eip155:8453\",\"amount_atomic\":\"60000\",\"asset\":\"$ASSET\"}
FAILED Payment amount exceeds maximum allowed (rejected by spendControls.maxAmountPerPayment)" "" 0x0 FAKE_RC=1
ok "stage payment with the failure" '[[ "$LAST" == "canary: payment "*"rejected by spendControls"* ]]'

run "transcript read fails" "$head_ok
4. job: {\"status\":\"completed\"}
5. transcript: 404 {\"title\":\"not found\"}" "$SRC_OK" 0x0
ok "stage transcript" '[[ "$LAST" == "canary: transcript "*"transcript read 404 | wallet \$0.00" ]]'

run "bad key file" "FAILED a buyer key is required: --key or X402_BUYER_KEY (0x + 64 hex)" "" 0x0 FAKE_RC=1
ok "stage start" '[[ "$LAST" == "canary: start "*"a buyer key is required"* ]]'

run "ceiling" "$head_ok" "" 0x0 FAKE_SLEEP=5 LLMX_CANARY_CEILING_SECONDS=1
ok "stage timeout at the ceiling" '[[ "$LAST" == "canary: timeout "*"no terminal result within the ceiling"* ]]'
ok "exit 1" '[ "$RC" -eq 1 ]'

run "RPC unreachable" "$head_ok
4. job: {\"status\":\"completed\"}
5. transcript: 200 text" "$SRC_OK" 0x0 LLMX_CANARY_RPC="file://$D/no-such-file"
ok "wallet ? when the balance cannot be read, still ok" '[[ "$LAST" == "canary: ok "*"| wallet ?" ]] && [ "$RC" -eq 0 ]'

rm "$D/key"
run "no key file" "$head_ok" "" 0x0
ok "wallet not configured, exit 3" '[ "$LAST" = "canary: wallet not configured" ] && [ "$RC" -eq 3 ]'
ok "the buyer did not run" '[ ! -e "$D/got-key" ] && [ ! -e "$D/canary/last.log" ]'

echo
[ "$FAILURES" -eq 0 ] && { echo "=== ALL PASSED ==="; exit 0; }
echo "=== $FAILURES FAILED ==="; exit 1
