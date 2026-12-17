#!/usr/bin/env bash
# Read-only usage and abuse check for llmexpert.io. Prints a markdown block; exit 2 when a threshold trips.
# Sources: APISIX gateway access log (/v1 + /mcp), api-service log (web + /api), frontend nginx log, the transcriptor pods' log,
# production Postgres (usage, and transcription outcomes: OBSERVABILITY R1-R3).
# Usage: scripts/ops/usage-check.sh [HOURS]   (default 8)
set -u
H=${1:-8}; SINCE="${H}h"
KC="${KUBECONFIG_LLMX:-$HOME/.kube/llmexpert-k3s}"
k(){ kubectl --kubeconfig "$KC" -n rag-widget "$@"; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
k logs deploy/apisix-gateway --since="$SINCE" 2>/dev/null > "$T/gw.log"
k logs deploy/api-service --since="$SINCE" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -v '/api/health' > "$T/api.log"
ING=$(kubectl --kubeconfig "$KC" -n ingress-nginx get pods -o name 2>/dev/null | grep -m1 ingress-nginx-controller)
kubectl --kubeconfig "$KC" -n ingress-nginx logs "$ING" --since="$SINCE" 2>/dev/null | grep -E '^[0-9a-f.:]+ - ' > "$T/web.log"
# All transcriptor replicas (the HPA scales it), by label: `logs deploy/...` would read one pod. --tail=-1 because a selector
# otherwise defaults to the last 10 lines per pod.
k logs -l app=youtube-video-transcriptor --since="$SINCE" --tail=-1 --max-log-requests=10 2>"$T/tx.stderr" > "$T/tx.log"; tx_rc=$?
MYIP=$(curl -s --max-time 5 ifconfig.me || echo none)
FLAGS=()
flag(){ FLAGS+=("$1"); }

gw_req=$(grep -c '" [0-9][0-9][0-9] ' "$T/gw.log")
gw_ips=$(awk '{print $1}' "$T/gw.log" | grep -E '^[0-9]+\.' | grep -v '^10\.' | sort -u | wc -l | tr -d ' ')
gw_status=$(awk '/" [0-9][0-9][0-9] /{print $(NF-5)}' "$T/gw.log" | sort | uniq -c | sort -rn | awk '{printf "%sx%s ", $2, $1}')
gw_429=$(grep -c ' 429 ' "$T/gw.log")
gw_5xx=$(awk '/" 5[0-9][0-9] /' "$T/gw.log" | wc -l | tr -d ' ')
gw_err=$(grep -c '\[error\]' "$T/gw.log")
# scanners: external IPs with >= 100 4xx in the window
scan=$(awk '$1 !~ /^10\./ && $(NF-5) ~ /^4/ {c[$1]++} END{for(i in c) if(c[i]>=100) printf "%s(%d 4xx) ", i, c[i]}' "$T/gw.log")
# top external IPs with dominant path
top=$(awk -v me="$MYIP" '$1 ~ /^[0-9]+\./ && $1 !~ /^10\./ {n[$1]++; split($0,q,"\""); split(q[2],p," "); sub(/\?.*/,"",p[2]); k=$1 SUBSEP p[1]" "p[2]; pc[k]++} END{for(i in n){best="";bc=0; for(k in pc){split(k,a,SUBSEP); if(a[1]==i && pc[k]>bc){bc=pc[k];best=a[2]}} tag=(i==me)?" (this Mac)":""; printf "%d\t%s%s\t%s\n", n[i], i, tag, best}}' "$T/gw.log" | sort -rn | head -6 | awk -F'\t' '{printf "  - %s req | %s | mostly %s\n", $1, $2, $3}')
probe_list=$(awk -F'"' '{print $2}' "$T/web.log" | awk '{print $2}' | sed 's/?.*//' | grep -Ei '\.php|wp-|\.env|/admin|\.git|cgi-bin|/\.\.|passwd|phpmyadmin|\.aws|actuator|\.zip$|\.sql$|\.bak$|backup|\.tar|\.gz$' | sort | uniq -c | sort -rn | head -5 | awk '{$1=$1; print "  - "$0}')
probe_total=$(awk -F'"' '{print $2}' "$T/web.log" | awk '{print $2}' | sed 's/?.*//' | grep -Eic '\.php|wp-|\.env|/admin|\.git|cgi-bin|/\.\.|passwd|phpmyadmin|\.aws|actuator|\.zip$|\.sql$|\.bak$|backup|\.tar|\.gz$')
probe_ips=$(awk -F'"' '{u=$2; split(u,a," "); sub(/\?.*/,"",a[2]); if (a[2] ~ /\.php|wp-|\.env|\/admin|\.git|cgi-bin|passwd|\.zip$|\.sql$|\.bak$|backup/) print $1}' "$T/web.log" | awk '{print $1}' | sort | uniq -c | sort -rn | head -3 | awk '{printf "%s(%d) ", $2, $1}')
probes=${probe_total:-0}
api_err=$(grep -Eic ' error[: ]' "$T/api.log")
api_warn_fail=$(grep -Eo 'video_failed|upload_failed|content_failed' "$T/api.log" | sort | uniq -c | awk '{$1=$1; print $2" x"$1}' | paste -sd ',' - | sed 's/,/, /g')
api_err_top=$(grep -Ei ' error[: ]' "$T/api.log" | sed -E 's/^[0-9-]+ [0-9:]+ //' | cut -c1-110 | sort | uniq -c | sort -rn | head -3 | awk '{$1=$1; print "  - "$0}')
api_login_fail=$(awk -F'"' '{split($2,a," "); split($3,b," "); if (a[2] ~ /^\/api\/auth\// && b[1] ~ /^4/) c++} END{print c+0}' "$T/web.log")
web_talks=$(awk -F'"' '{split($2,a," "); if (a[1]=="GET" && a[2] ~ /^\/talks([ ?]|$)/) c++} END{print c+0}' "$T/web.log")
web_req=$(grep -c '" [0-9][0-9][0-9] ' "$T/web.log")
web_ips=$(awk '{print $1}' "$T/web.log" | sort -u | wc -l | tr -d ' ')
web_status=$(awk -F'"' '{split($3,b," "); print b[1]}' "$T/web.log" | grep -E '^[0-9]{3}$' | sort | uniq -c | sort -rn | awk '{printf "%sx%s ", $2, $1}')
web_404=$(grep -c '" 404 ' "$T/web.log")
web_top=$(awk -F'"' -v me="$MYIP" '{ip=$1; sub(/ .*/,"",ip); ua=$6; sub(/ .*/,"",ua); n[ip]++; u[ip]=ua} END{for(i in n){tag=(i==me)?" (this Mac)":""; printf "%d\t%s%s\t%s\n", n[i], i, tag, u[i]}}' "$T/web.log" | sort -rn | head -6 | awk -F'\t' '{printf "  - %s req | %s | %s\n", $1, $2, $3}')
web_humans=$(awk -F'"' '$6 ~ /Mozilla/ && $6 ~ /(Chrome|Safari|Firefox)\// && $6 !~ /bot|probe|census|crawl|spider/ {ip=$1; sub(/ .*/,"",ip); print ip}' "$T/web.log" | sort -u | wc -l | tr -d ' ')

db=$(k exec -i deploy/postgres -- psql -U postgres -d youtube_rag -At -F'|' -f - <<SQL 2>/dev/null
select 'tq', coalesce(string_agg(caller_kind||'/'||source||'/'||outcome||'='||c, ' '),'none') from (select caller_kind,source,outcome,count(*) c from collection_query_events where created_at > now()-interval '${H} hours' group by 1,2,3) s;
select 'tq_ips', count(distinct ip_hash) from collection_query_events where created_at > now()-interval '${H} hours';
select 'users', count(*), count(*) filter (where last_login > now()-interval '${H} hours'), count(*) filter (where created_at > now()-interval '${H} hours') from users;
select 'logins', count(*) from user_activity_logs where action='login' and created_at > now()-interval '${H} hours';
select 'sessions', count(*) from sessions where last_used > now()-interval '${H} hours';
select 'x402', coalesce(string_agg(status||'='||c,' '),'none') from (select status, count(*) c from x402_payments where created_at > now()-interval '${H} hours' group by 1) s;
select 'keys', coalesce(string_agg(action||'='||c,' '),'none') from (select action, count(*) c from api_key_audit_log where created_at > now()-interval '${H} hours' group by 1) s;
select 'chat', count(*) from chat_sessions where created_at > now()-interval '${H} hours';
select 'tokens', count(*) from collection_tokens where created_at > now()-interval '${H} hours';
SQL
)
g(){ echo "$db" | awk -F'|' -v k="$1" '$1==k' | head -1 | cut -d'|' -f2-; }
u_total=$(g users | cut -d'|' -f1); u_login=$(g users | cut -d'|' -f2); u_new=$(g users | cut -d'|' -f3)

# Transcription outcomes (R1): what happened to the work, read from the rows api-service already writes. Causes are
# processing_error as the worker summarised it (the last yt-dlp ERROR line), cut to 90 characters.
cause(){ echo "regexp_replace(left(coalesce($1,'(no error recorded)'),90),'[[:cntrl:]|]+',' ','g')"; }
W="> now()-interval '${H} hours'"
# ON_ERROR_STOP: a failed statement ends the read with a non-zero exit instead of leaving a row out silently.
db2=$(k exec -i deploy/postgres -- psql -U postgres -d youtube_rag -At -F'|' -v ON_ERROR_STOP=1 -f - <<SQL 2>/dev/null
select 'jobs', coalesce(string_agg(status||'='||c,' ' order by status),'none'), coalesce(sum(vf),0) from (select status, count(*) c, sum(videos_failed) vf from ingest_jobs where greatest(created_at,updated_at) $W group by 1) s;
select 'vid', count(*) filter (where processing_status='completed'), count(*) filter (where processing_status='failed') from videos where processing_last_updated $W;
select 'vcause', coalesce(string_agg(e||' ×'||c,'; ' order by c desc, e),'none') from (select $(cause processing_error) e, count(*) c from videos where processing_status='failed' and processing_last_updated $W group by 1 order by 2 desc, 1 limit 5) s;
select 'uc', (select count(*) from uploads where processing_status='completed' and processing_last_updated $W) + (select count(*) from content_sources where processing_status='completed' and processing_last_updated $W), (select count(*) from uploads where processing_status='failed' and processing_last_updated $W) + (select count(*) from content_sources where processing_status='failed' and processing_last_updated $W);
select 'uccause', coalesce(string_agg(e||' ×'||c,'; ' order by c desc, e),'none') from (select e, count(*) c from (select 'upload: '||$(cause processing_error) e from uploads where processing_status='failed' and processing_last_updated $W union all select 'content: '||$(cause processing_error) from content_sources where processing_status='failed' and processing_last_updated $W) f group by 1 order by 2 desc, 1 limit 5) s;
select 'stuck', (select count(*) from videos where processing_status='processing' and coalesce(processing_last_updated,updated_at) < now()-interval '4 hours') + (select count(*) from uploads where processing_status='processing' and coalesce(processing_last_updated,updated_at) < now()-interval '4 hours') + (select count(*) from content_sources where processing_status='processing' and coalesce(processing_last_updated,updated_at) < now()-interval '4 hours');
SQL
)
db2_rc=$?
db="$db
$db2"
jobs_by=$(g jobs | cut -d'|' -f1); jobs_vf=$(g jobs | cut -d'|' -f2)
v_ok=$(g vid | cut -d'|' -f1); v_fail=$(g vid | cut -d'|' -f2)
uc_ok=$(g uc | cut -d'|' -f1); uc_fail=$(g uc | cut -d'|' -f2)
stuck=$(g stuck)
# The outcome read is healthy only if psql exited 0 AND every row came back: a missing row must never read as zero failures.
db2_missing=""
for key in jobs vid vcause uc uccause stuck; do
  [ -n "$(echo "$db2" | awk -F'|' -v k="$key" '$1==k' | head -1)" ] || db2_missing="${db2_missing}${db2_missing:+ }$key"
done
t_fail=$(( ${v_fail:-0} + ${uc_fail:-0} )); t_all=$(( t_fail + ${v_ok:-0} + ${uc_ok:-0} ))
top_cause=$(g vcause | awk -F'; ' '{print $1}'); [ "$top_cause" = none ] && top_cause=$(g uccause | awk -F'; ' '{print $1}')

# Transcriptor log (R2): ERROR lines from the worker's logger ("<time> - <name> - ERROR - <message>"). Top messages with URLs
# and YouTube ids normalised out: every standalone 11-character [A-Za-z0-9_-] token is an id (R2), so an 11-letter word
# ("Downloading") also reads <id>.
grep -F ' - ERROR - ' "$T/tx.log" > "$T/tx.err"
tx_err=$(wc -l < "$T/tx.err" | tr -d ' ')
tx_top=$(sed -E 's/^.* - ERROR - //' "$T/tx.err" | perl -pe 's{https?://\S+}{<url>}g; s{(?<![A-Za-z0-9_-])[A-Za-z0-9_-]{11}(?![A-Za-z0-9_-])}{<id>}g' \
  | cut -c1-110 | sort | uniq -c | sort -rn | head -3 | awk '{n=$1; $1=""; sub(/^ /,""); printf "%s%s ×%d", (NR>1?"; ":""), $0, n}')
tx_phr=""
for ph in "The page needs to be reloaded" "Requested format is not available" "Sign in to confirm" "HTTP Error 429" "Version disabled" "whisper_version_disabled" "captions_fetch_failed"; do
  c=$(grep -cF "$ph" "$T/tx.err"); [ "$c" -gt 0 ] && tx_phr="${tx_phr}${tx_phr:+, }\"$ph\"=$c"
done

# Canary (R4, R4a: daily). One run a day through canary-transcribe.sh (about $0.03, x402); every other tick reports the last
# result and its age from the state file, and a failed last result is flagged at every tick until a run succeeds.
# Due when the last run is >= 20 h old and it is the afternoon wake (14-22Z), or >= 30 h old at any tick, so it settles on the
# ~17Z digest wake without skipping a day when the ticks drift. LLMX_CANARY=run forces a run, LLMX_CANARY=skip never runs.
CANARY="$(dirname "$0")/canary-transcribe.sh"
CDIR="${LLMX_CANARY_DIR:-$HOME/llmx-pilot/canary}"; CLAST="$CDIR/last"
CKEY="${LLMX_CANARY_KEY_FILE:-$HOME/llmx-pilot/.x402-canary-key}"
now=$(date +%s); hour=$((10#${LLMX_CANARY_UTC_HOUR:-$(date -u +%H)}))   # the override is for the offline test
last_at=$(cut -f1 "$CLAST" 2>/dev/null); last_line=$(cut -f2- "$CLAST" 2>/dev/null)
case "$last_at" in ''|*[!0-9]*) last_at=0 ;; esac
age_h=$(( (now - last_at) / 3600 ))
canary_line=""
if [ ! -s "$CKEY" ]; then
  canary_line="canary: wallet not configured"
elif [ "${LLMX_CANARY:-}" = run ] || { [ "${LLMX_CANARY:-}" != skip ] && [ -x "$CANARY" ] \
     && { { [ "$age_h" -ge 20 ] && [ "$hour" -ge 14 ] && [ "$hour" -lt 22 ]; } || [ "$age_h" -ge 30 ]; }; }; then
  canary_line=$("$CANARY" 2>/dev/null | tail -1)
  [ -n "$canary_line" ] || canary_line="canary: start 0m00s the canary printed nothing | wallet ?"
  mkdir -p "$CDIR" && printf '%s\t%s\n' "$now" "$canary_line" > "$CLAST"
  canary_shown="ran now: ${canary_line#canary: }"
elif [ -n "$last_line" ]; then
  canary_line="$last_line"
  canary_shown="last run $(date -u -r "$last_at" +'%Y-%m-%d %H:%MZ' 2>/dev/null || date -u -d "@$last_at" +'%Y-%m-%d %H:%MZ') (${age_h}h ago): ${last_line#canary: }"
else
  canary_shown="not run yet (first run at the next afternoon wake)"
fi
[ "$canary_line" = "canary: wallet not configured" ] && canary_shown="wallet not configured (no key file; nothing spent)"
canary_stage=$(echo "$canary_line" | awk '$1=="canary:"{print $2}')
if [ -n "$canary_stage" ] && [ "$canary_line" != "canary: wallet not configured" ]; then
  [ "$canary_stage" != ok ] && flag "canary failed at $canary_stage"
  canary_usd=$(echo "$canary_line" | sed -nE 's/.*\| wallet \$([0-9]+\.[0-9]+)$/\1/p')
  [ -n "$canary_usd" ] && awk -v b="$canary_usd" 'BEGIN{exit !(b < 1)}' && flag "canary wallet low: \$$canary_usd"
fi

# Transcription flags (R3) first: they are the ones a paying customer felt.
if [ "$db2_rc" -ne 0 ] || [ -n "$db2_missing" ]; then
  flag "transcription outcomes unreadable (psql exit $db2_rc${db2_missing:+, missing: $db2_missing})"
fi
[ "$tx_rc" -ne 0 ] && flag "transcriptor log unreadable (kubectl exit $tx_rc: $(head -c 120 "$T/tx.stderr" | tr '\n' ' '))"
[ "$t_fail" -gt 0 ] && flag "transcription failed: $t_fail in ${H}h (top cause: $top_cause)"
[ "$t_all" -ge 2 ] && [ $(( t_fail * 2 )) -ge "$t_all" ] && flag "transcription failing: $t_fail of $t_all"
[ "${tx_err:-0}" -gt 0 ] && flag "transcriptor errors: $tx_err${tx_phr:+ ($tx_phr)}"
[ "${stuck:-0}" -gt 0 ] && flag "stuck processing: $stuck"
[ -n "$api_warn_fail" ] && flag "api-service failure events: $api_warn_fail"

[ "${gw_5xx:-0}" -gt 5 ] && flag "gateway 5xx: $gw_5xx"
[ -n "$scan" ] && flag "scanner-like IPs: $scan"
[ "${probes:-0}" -ge 20 ] && flag "vulnerability scan: $probes probe paths from $probe_ips"
[ "${api_login_fail:-0}" -gt 10 ] && flag "auth 4xx: $api_login_fail"
[ "${u_new:-0}" -gt 0 ] && flag "new users: $u_new"
[ "$(g logins)" != "0" ] && flag "logins: $(g logins)"
x402=$(g x402); [ "$x402" != "none" ] && flag "x402 payments: $x402"
[ "$(g tokens)" != "0" ] && flag "new collection tokens: $(g tokens)"
[ "${gw_err:-0}" -gt 0 ] && flag "gateway [error] lines: $gw_err"

echo "## Usage check $(date -u +'%Y-%m-%d %H:%MZ'), last ${H}h"
echo "- Gateway (/v1, /mcp): $gw_req requests from $gw_ips external IPs | status ${gw_status}| 429x$gw_429 | 5xxx$gw_5xx"
echo "$top"
echo "- Talks queries (collection_query_events): $(g tq) | distinct IPs $(g tq_ips) | web /talks page loads $web_talks"
echo "- Users: $u_total total | logged in $u_login | new $u_new | login events $(g logins) | sessions used $(g sessions) | chat sessions $(g chat)"
echo "- Money/keys: x402 $(g x402) | key audit $(g keys) | collection tokens $(g tokens)"
echo "- Web (ingress-nginx, all hosts): $web_req requests from $web_ips IPs | status ${web_status}| 404x$web_404 | browser-like IPs $web_humans | auth 4xx $api_login_fail"
echo "$web_top"
echo "- Probe paths: $probes from $probe_ips"; [ -n "$probe_list" ] && echo "$probe_list"
echo "- api-service error lines: $api_err"; [ -n "$api_err_top" ] && echo "$api_err_top"
echo "- api-service failure events (B2 warn lines): ${api_warn_fail:-none}"
echo "- Transcription: jobs ${jobs_by:-none} (videos_failed $jobs_vf) | videos completed ${v_ok:-?}, failed ${v_fail:-?} | top causes $(g vcause) | uploads/content completed ${uc_ok:-?}, failed ${uc_fail:-?} (top: $(g uccause)) | stuck ${stuck:-?}"
if [ "$tx_rc" -ne 0 ]; then echo "- Transcriptor: log unreadable (kubectl exit $tx_rc)"
else echo "- Transcriptor: $tx_err error lines | ${tx_phr:-no named phrases} | top: ${tx_top:-none}"; fi
echo "- Canary: $canary_shown"
if [ ${#FLAGS[@]} -gt 0 ]; then echo "- **FLAGS:** $(IFS='; '; echo "${FLAGS[*]}")"; exit 2; else echo "- Flags: none"; fi
