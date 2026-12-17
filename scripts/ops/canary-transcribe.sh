#!/usr/bin/env bash
# The x402 canary (OBSERVABILITY R4, R4a): one paid transcription of a fixed CC BY fixture through the exact path a keyless
# customer takes (APISIX x402 route, facilitator verify and settle, the worker, captions, the token reads). About $0.03 a run.
# usage-check.sh calls it once a day; run it by hand for a one-off check.
#
# Prints one line the watch consumes, last:  canary: <stage> <elapsed> <detail> | wallet $N.NN
#   stage: ok | start | 402 | payment | job | transcript | timeout     (exit 0 only on ok)
# With no wallet key file it prints "canary: wallet not configured", spends nothing, and exits 3.
#
# The wallet key is read from LLMX_CANARY_KEY_FILE (default ~/llmx-pilot/.x402-canary-key) into the buyer's environment only.
# It is never printed, logged or put on a command line. buyer.ts prints the collection token once; this script keeps it in
# memory for one read (the source's transcript_source and error) and writes the buyer's output with every ct_ token redacted
# to $LLMX_CANARY_DIR/last.log (mode 600).
set -u
KEY_FILE="${LLMX_CANARY_KEY_FILE:-$HOME/llmx-pilot/.x402-canary-key}"
DIR="${LLMX_CANARY_DIR:-$HOME/llmx-pilot/canary}"
RW="${LLMX_RAG_WIDGET:-$HOME/source/llmexpert-platform/rag-widget}"   # a checkout with scripts/x402/buyer.ts and node_modules
FIXTURE="${LLMX_CANARY_URL:-https://www.youtube.com/watch?v=f_uwKZIAeM0}"   # CC BY, 139 s, captions: bills 3 min
ORIGIN="${LLMX_CANARY_ORIGIN:-https://llmexpert.io}"
RPC="${LLMX_CANARY_RPC:-https://mainnet.base.org}"   # read-only balanceOf on Base for the wallet line
CEILING="${LLMX_CANARY_CEILING_SECONDS:-720}"         # 12 minutes
BUYER="${LLMX_CANARY_BUYER:-node_modules/.bin/ts-node scripts/x402/buyer.ts}"   # one process, so timeout ends it; overridable for the test only

if [ ! -s "$KEY_FILE" ]; then echo "canary: wallet not configured"; exit 3; fi
mkdir -p "$DIR" && chmod 700 "$DIR"
start=$(date +%s)
# shellcheck disable=SC2086  # BUYER is a command and its arguments
raw=$(cd "$RW" && X402_BUYER_KEY="$(tr -d ' \r\n' < "$KEY_FILE")" timeout "$CEILING" $BUYER \
  --origin "$ORIGIN" --url "$FIXTURE" --poll --max-usd 0.05 2>&1); rc=$?
elapsed=$(( $(date +%s) - start ))
umask 077
printf '%s\n' "$raw" | sed -E 's/ct_[A-Za-z0-9_.-]+/ct_[redacted]/g' > "$DIR/last.log"

line=$(printf '%s\n' "$raw" | RC="$rc" ELAPSED="$elapsed" ORIGIN="$ORIGIN" RPC="$RPC" python3 -I -c '
import json, os, re, sys, urllib.request
lines = sys.stdin.read().splitlines()
rc, elapsed = int(os.environ["RC"]), int(os.environ["ELAPSED"])
def val(label):
    out = [l.split(": ", 1)[1] for l in lines if l.lstrip().startswith(label + ": ")]
    return out
def js(s):
    try: return json.loads(s)
    except Exception: return None
def clean(s): return re.sub(r"ct_[A-Za-z0-9_.-]+", "ct_[redacted]", re.sub(r"[\s|]+", " ", str(s)))[:120]
dur = "%dm%02ds" % (elapsed // 60, elapsed % 60)
failed = [l for l in lines if l.startswith("FAILED ")]
token = next((l.split(": ", 1)[1].strip() for l in lines if "collection_token (store this" in l), None)
buyer = (val("buyer") or [None])[0]
req = js((val("402 requirements") or ["null"])[0]) or {}
price = "$%.2f" % (int(req["amount_atomic"]) / 1e6) if str(req.get("amount_atomic", "")).isdigit() else "$?"

def wallet():
    # USDC balanceOf(buyer) on the paying asset, read-only. Any failure is reported, never guessed.
    if not (buyer and re.fullmatch(r"0x[0-9a-fA-F]{40}", buyer) and req.get("asset") and req.get("network") == "eip155:8453"):
        return "wallet ?"
    data = "0x70a08231" + "0" * 24 + buyer[2:].lower()
    body = json.dumps({"jsonrpc": "2.0", "id": 1, "method": "eth_call", "params": [{"to": req["asset"], "data": data}, "latest"]}).encode()
    try:
        r = urllib.request.urlopen(urllib.request.Request(os.environ["RPC"], body, {"Content-Type": "application/json"}), timeout=15)
        return "wallet $%.2f" % (int(json.load(r)["result"], 16) / 1e6)
    except Exception:
        return "wallet ?"

def source():
    # The first source of the collection, by the bearer token (R13): transcript_source, or the error of a failed video.
    paid = js((val("body") or ["null"])[-1]) or {}
    cid = paid.get("collection_id")
    if not (token and cid): return {}
    try:
        r = urllib.request.urlopen(urllib.request.Request("%s/v1/channels/%s/sources" % (os.environ["ORIGIN"], cid),
            headers={"Authorization": "Bearer " + token, "Accept": "application/json"}), timeout=20)
        return (json.load(r).get("data") or [{}])[0]
    except Exception:
        return {}

def out(stage, detail):
    print("canary: %s %s %s | %s" % (stage, dur, clean(detail), wallet()))
    sys.exit(0)

if rc == 124: out("timeout", "no terminal result within the ceiling")
unpaid = (val("1. unpaid") or [None])[0]
if unpaid is None: out("start", failed[0][7:] if failed else "buyer did not start (rc %d)" % rc)
if not unpaid.startswith("402 "): out("402", "price discovery answered " + unpaid.split(" ")[0])
paid = (val("3. paid") or [None])[0]
if paid is None or not re.fullmatch(r"2\d\d", paid.strip()):
    out("payment", ("paid " + paid.strip()) if paid else (failed[0][7:] if failed else "no payment result"))
jobs = [js(v) or {} for v in val("4. job")]
status = (jobs[-1].get("status") if jobs else None) or (js((val("body") or ["null"])[-1]) or {}).get("status")
if status in ("failed", "partial"):
    s = source(); out("job", "job %s: %s" % (status, s.get("error") or "no error recorded"))
if status != "completed": out("timeout", "job still %s" % status)
tr = (val("5. transcript") or [None])[0]
if not tr or not tr.startswith("200 ") or len(tr.strip()) <= 4: out("transcript", "transcript read " + (tr.split(" ")[0] if tr else "missing"))
s = source()
out("ok", "%s %s" % (s.get("transcript_source") or "source ?", price))
')
echo "${line:-canary: start 0m00s could not parse the buyer output | wallet ?}"
case "$line" in "canary: ok "*) exit 0 ;; *) exit 1 ;; esac
