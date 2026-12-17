#!/usr/bin/env bash
# Offline tests for usage-check.sh: a fake kubectl on PATH answers every read from canned data, so nothing reaches a cluster.
# Covers the transcription outcome and transcriptor blocks (OBSERVABILITY B1), including the failure paths: a partial or failed
# outcome read and a failed log read must flag, never read as healthy.
# Usage: bash scripts/ops/usage-check.test.sh
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
mkdir -p "$D/bin"
cat > "$D/bin/kubectl" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  *"logs -l app=youtube-video-transcriptor"*)
    [ "${FAKE_TX_RC:-0}" -ne 0 ] && { echo "error: You must be logged in to the server" >&2; exit "$FAKE_TX_RC"; }
    cat "$FAKE_DIR/tx.log" ;;
  *"exec -i deploy/postgres"*"ON_ERROR_STOP"*) cat > /dev/null; cat "$FAKE_DIR/outcomes.out"; exit "${FAKE_DB2_RC:-0}" ;;
  *"exec -i deploy/postgres"*) cat > /dev/null; printf 'users|1|0|0\nlogins|0\ntokens|0\nx402|none\n' ;;
  *"get pods"*) echo pod/ingress-nginx-controller-x ;;
esac
EOF
chmod +x "$D/bin/kubectl"
# The script runs from a copy beside a fake canary, so no test ever pays; the canary's own tests are canary-transcribe.test.sh.
mkdir -p "$D/ops"; cp "$HERE/usage-check.sh" "$D/ops/"
cat > "$D/ops/canary-transcribe.sh" <<'EOF'
#!/usr/bin/env bash
echo run >> "$FAKE_DIR/canary.runs"; echo "noise line"; echo "$FAKE_CANARY_LINE"
EOF
chmod +x "$D/ops/canary-transcribe.sh"
# curl is stubbed so the run never leaves the machine (the script looks up its own IP).
printf '#!/bin/sh\necho none\n' > "$D/bin/curl"; chmod +x "$D/bin/curl"

HEALTHY='jobs|completed=2|0
vid|3|0
vcause|none
uc|1|0
uccause|none
stuck|0'
FAILING='jobs|failed=1 partial=1|4
vid|1|4
vcause|ERROR: [youtube] <x>: The page needs to be reloaded. ×4
uc|0|1
uccause|upload: upload_duration_unreadable ×1
stuck|1'
TXLOG='2026-12-17 10:00:02,000 - __main__ - ERROR - Error downloading video: ERROR: [youtube] dQw4w9WgXcQ: The page needs to be reloaded.
2026-12-17 10:01:02,000 - __main__ - ERROR - Error downloading video: ERROR: [youtube] abcdefghijk: The page needs to be reloaded.
2026-12-17 10:02:02,000 - __main__ - ERROR - Sign in to confirm you are not a bot https://www.youtube.com/watch?v=Ab3-_xyzQ12
2026-12-17 10:03:02,000 - __main__ - INFO - Processing video dQw4w9WgXcQ'

FAILURES=0
run() { # name outcomes txlog [env...]
  local name="$1" outcomes="$2" tx="$3"; shift 3
  printf '%s\n' "$outcomes" > "$D/outcomes.out"; printf '%s' "$tx" > "$D/tx.log"
  OUT=$(env PATH="$D/bin:$PATH" FAKE_DIR="$D" LLMX_CANARY_KEY_FILE="$D/no-key" LLMX_CANARY_DIR="$D/canary" "$@" \
    bash "$D/ops/usage-check.sh" 8); RC=$?
  CASE="$name"
}
has()    { if grep -qF -- "$1" <<<"$OUT"; then echo "PASS  $CASE: has '$1'"; else echo "FAIL  $CASE: missing '$1'"; FAILURES=$((FAILURES+1)); fi; }
hasnot() { if grep -qF -- "$1" <<<"$OUT"; then echo "FAIL  $CASE: should not have '$1'"; FAILURES=$((FAILURES+1)); else echo "PASS  $CASE: no '$1'"; fi; }
rc()     { if [ "$RC" -eq "$1" ]; then echo "PASS  $CASE: exit $1"; else echo "FAIL  $CASE: exit $RC, expected $1"; FAILURES=$((FAILURES+1)); fi; }

run "healthy, quiet" "$HEALTHY" ""
rc 0; has "- Flags: none"; has "videos completed 3, failed 0"; has "- Transcriptor: 0 error lines | no named phrases"
has "- Canary: wallet not configured (no key file; nothing spent)"

run "failures" "$FAILING" "$TXLOG"
rc 2
has "transcription failed: 5 in 8h (top cause: ERROR: [youtube] <x>: The page needs to be reloaded. ×4)"
has "transcription failing: 5 of 6"
has 'transcriptor errors: 3 ("The page needs to be reloaded"=2, "Sign in to confirm"=1)'
has "stuck processing: 1"
has "[youtube] <id>: The page needs to be reloaded. ×2"   # both ids, the all-lowercase one too (R2)
has "Sign in to confirm you are not a bot <url> ×1"
hasnot "dQw4w9WgXcQ"; hasnot "abcdefghijk"

run "one failure of one" "$(sed 's/^vid|1|4/vid|0|1/; s/^uc|0|1/uc|0|0/' <<<"$FAILING")" ""
has "transcription failed: 1 in 8h"; hasnot "transcription failing"

run "partial outcome read (vid row missing)" "$(grep -v '^vid|' <<<"$HEALTHY")" ""
rc 2; has "transcription outcomes unreadable (psql exit 0, missing: vid)"; hasnot "- Flags: none"

run "outcome read fails (psql error)" "$(head -2 <<<"$HEALTHY")" "" FAKE_DB2_RC=3
rc 2; has "transcription outcomes unreadable (psql exit 3, missing: vcause uc uccause stuck)"

run "outcome read returns nothing" "" ""
rc 2; has "transcription outcomes unreadable (psql exit 0, missing: jobs vid vcause uc uccause stuck)"

run "transcriptor log read fails" "$HEALTHY" "" FAKE_TX_RC=1
rc 2; has "transcriptor log unreadable (kubectl exit 1: error: You must be logged in to the server"
has "- Transcriptor: log unreadable (kubectl exit 1)"; hasnot "0 error lines"

# Canary cadence (R4a): daily, the last result reported and flagged at the other ticks.
echo 0xkey > "$D/key"; mkdir -p "$D/canary"
runs() { if [ -f "$D/canary.runs" ]; then wc -l < "$D/canary.runs" | tr -d ' '; else echo 0; fi; }
state() { printf '%s\t%s\n' "$(( $(date +%s) - $1 * 3600 ))" "$2" > "$D/canary/last"; }
CK=(LLMX_CANARY_KEY_FILE="$D/key")
OKL='canary: ok 4m12s captions $0.03 | wallet $4.86'

rm -f "$D/canary/last" "$D/canary.runs"
run "canary: first run at any hour" "$HEALTHY" "" "${CK[@]}" LLMX_CANARY_UTC_HOUR=3 FAKE_CANARY_LINE="$OKL"
rc 0; has "- Canary: ran now: ok 4m12s captions \$0.03 | wallet \$4.86"; has "- Flags: none"
[ "$(runs)" = 1 ] && echo "PASS  $CASE: ran once" || { echo "FAIL  $CASE: runs=$(runs)"; FAILURES=$((FAILURES+1)); }
grep -qF "$OKL" "$D/canary/last" && echo "PASS  $CASE: state written" || { echo "FAIL  $CASE: state"; FAILURES=$((FAILURES+1)); }

state 1 'canary: job 3m01s job failed: page reload | wallet $4.83'; rm -f "$D/canary.runs"
run "canary: a fresh failed result at the next tick" "$HEALTHY" "" "${CK[@]}" LLMX_CANARY_UTC_HOUR=17 FAKE_CANARY_LINE="$OKL"
rc 2; has "(1h ago): job 3m01s job failed: page reload | wallet \$4.83"; has "canary failed at job"
[ "$(runs)" = 0 ] && echo "PASS  $CASE: not run again" || { echo "FAIL  $CASE: ran"; FAILURES=$((FAILURES+1)); }

state 21 "$OKL"; rm -f "$D/canary.runs"
run "canary: 21 h old at 03Z" "$HEALTHY" "" "${CK[@]}" LLMX_CANARY_UTC_HOUR=3 FAKE_CANARY_LINE="$OKL"
has "(21h ago): ok 4m12s"; [ "$(runs)" = 0 ] && echo "PASS  $CASE: not run" || { echo "FAIL  $CASE: ran"; FAILURES=$((FAILURES+1)); }
run "canary: 21 h old at 17Z" "$HEALTHY" "" "${CK[@]}" LLMX_CANARY_UTC_HOUR=17 FAKE_CANARY_LINE="$OKL"
has "- Canary: ran now: ok"; [ "$(runs)" = 1 ] && echo "PASS  $CASE: ran" || { echo "FAIL  $CASE: runs=$(runs)"; FAILURES=$((FAILURES+1)); }

state 31 "$OKL"; rm -f "$D/canary.runs"
run "canary: 31 h old at 03Z (drifted ticks)" "$HEALTHY" "" "${CK[@]}" LLMX_CANARY_UTC_HOUR=3 FAKE_CANARY_LINE="$OKL"
has "- Canary: ran now: ok"
state 31 "$OKL"; rm -f "$D/canary.runs"
run "canary: skip" "$HEALTHY" "" "${CK[@]}" LLMX_CANARY=skip FAKE_CANARY_LINE="$OKL"
[ "$(runs)" = 0 ] && echo "PASS  $CASE: not run" || { echo "FAIL  $CASE: ran"; FAILURES=$((FAILURES+1)); }
state 1 "$OKL"; rm -f "$D/canary.runs"
run "canary: forced run" "$HEALTHY" "" "${CK[@]}" LLMX_CANARY=run FAKE_CANARY_LINE='canary: ok 4m00s captions $0.03 | wallet $0.40'
rc 2; has "canary wallet low: \$0.40"; hasnot "canary failed"
state 1 'canary: ok 4m00s captions $0.03 | wallet ?'
run "canary: wallet unreadable" "$HEALTHY" "" "${CK[@]}" FAKE_CANARY_LINE="$OKL"
rc 0; hasnot "wallet low"

echo
[ "$FAILURES" -eq 0 ] && { echo "=== ALL PASSED ==="; exit 0; }
echo "=== $FAILURES FAILED ==="; exit 1
