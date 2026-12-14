#!/usr/bin/env bash
# Read-only usage and abuse check for llmexpert.io. Prints a markdown block; exit 2 when a threshold trips.
# Sources: APISIX gateway access log (/v1 + /mcp), api-service log (web + /api), frontend nginx log, production Postgres.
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
if [ ${#FLAGS[@]} -gt 0 ]; then echo "- **FLAGS:** $(IFS='; '; echo "${FLAGS[*]}")"; exit 2; else echo "- Flags: none"; fi
