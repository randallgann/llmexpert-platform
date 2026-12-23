# Site usage and abuse watch

Owner's word (Slack, 2026-12-14 17:11Z): check usage a few times a day: who used the talks, who logged in, and whether anyone is
probing or brute-forcing the endpoints, so problems are seen early.

## How it runs
- `scripts/ops/usage-check.sh [HOURS]` (read-only: kubectl logs + one psql over the production DB). Sources: ingress-nginx access log
  (every request to llmexpert.io), APISIX gateway log (/v1 and /mcp, with 401/402/429 detail), api-service log (errors), Postgres
  (collection_query_events, users, user_activity_logs, sessions, x402_payments, api_key_audit_log, collection_tokens, chat_sessions).
- Transcription outcomes (OBSERVABILITY R1, R2; a second read-only psql block and the transcriptor pods' log):
  - `- Transcription:` ingest_jobs by status (created or updated in the window) with their summed videos_failed; videos completed
    and failed by `processing_last_updated` in the window, with the top 5 failure causes (`processing_error`, first 90 characters,
    as the worker summarised the yt-dlp error); uploads and widget content completed and failed, with their top causes; `stuck`,
    the videos, uploads and content still `processing` more than 4 h after their last update (the stale sweep fails them at 3 h,
    so this should be 0).
  - `- Transcriptor:` the ` - ERROR - ` lines of every youtube-video-transcriptor pod (by label, all replicas), four named phrases
    counted ("The page needs to be reloaded" and "Requested format is not available": the yt-dlp challenge, TRANSCRIPTOR_YTDLP;
    "Sign in to confirm": bot check, proxy; "HTTP Error 429": YouTube rate), and the top 3 messages with URLs and YouTube ids
    replaced by `<url>` and `<id>` (every standalone 11-character `[A-Za-z0-9_-]` token, so an 11-letter word reads `<id>` too).
  - `- Canary:` the x402 canary (OBSERVABILITY R4, R4a; owner's D1 2026-12-17 22:08Z: approved, **daily**). One paid
    transcription a day of the CC BY fixture `f_uwKZIAeM0` (139 s, captions, $0.03) through the keyless customer's exact path,
    by `scripts/ops/canary-transcribe.sh` (`scripts/x402/buyer.ts --poll --max-usd 0.05` from the rag-widget checkout, a 12-minute
    ceiling). It runs when the last run is at least 20 h old at the afternoon wake (14-22Z), or at least 30 h old at any wake, so it
    settles on the ~17Z digest wake; the other wakes print `last run <time> (<age>h ago): <result>`. `LLMX_CANARY=run` forces a
    run, `LLMX_CANARY=skip` suppresses it.
    - Result: `<stage> <elapsed> <detail> | wallet $N.NN`, stage `ok` (with transcript_source and price) or the first stage that
      failed: `start` (the buyer did not start), `402` (price discovery), `payment` (verify or settle refused, or the client
      refused to sign), `job` (the job ended failed or partial, with the video's error), `transcript` (the token read failed),
      `timeout`. buyer.ts exits 0 on a failed job under `--poll`, so the stage is read from its output lines, not its exit code.
    - Wallet: a dedicated canary wallet, key only in `~/llmx-pilot/.x402-canary-key` on the lead's Mac (owner funds about $5 of
      USDC on Base a quarter). The key goes into the buyer's environment only and is never printed or logged. Until the file
      exists the line reads `wallet not configured (no key file; nothing spent)` and nothing runs. The balance is a read-only
      `balanceOf` against the public Base RPC (`LLMX_CANARY_RPC`).
    - State, outside the repo: `~/llmx-pilot/canary/last` (time and result) and `last.log` (the buyer's output of the last run,
      collection token redacted, mode 600).
- Cadence: the lead's parked queue row `site-usage-watch` wakes every 8 h (about 01Z, 09Z, 17Z), runs the script over the last 8 h,
  appends the block below, and messages the owner on Slack only when a flag trips or once a day (the 17Z run) as a one-line digest.
- Flags (exit 2). Transcription first, because a customer paid for these and was refunded (OBSERVABILITY R3):
  `transcription failed: M in Hh (top cause …)` on any failed video, upload or content item in the window;
  `transcription failing: M of T` when failures are at least half of T >= 2 terminal outcomes; `transcriptor errors: E (phrases)` on
  any transcriptor ERROR line; `stuck processing: P` on any item stuck over 4 h; `transcription outcomes unreadable` when the outcome
  psql exits non-zero or any of its six rows is missing; `transcriptor log unreadable` when the log read fails (a failed read is
  never reported as 0 errors); `canary failed at <stage>` while the last canary result is not ok (at every wake until a run
  succeeds); `canary wallet low: $N.NN` under $1.
- Offline tests: `bash scripts/ops/usage-check.test.sh` (a fake kubectl and a fake canary, no cluster) covers these lines, flags and
  the canary cadence, including the partial-read and failed-read paths; `bash scripts/ops/canary-transcribe.test.sh` (a fake buyer,
  nothing paid) covers every canary stage, the ceiling, the missing wallet, and that the key and token never reach the output or the
  log. Run them after any edit to either script. An empty window is reported in the line, never flagged.
  Then the usage flags: gateway 5xx > 5; any external IP with >= 100 4xx in the window; >= 20 vulnerability probe paths; auth 4xx > 10;
  any new user, any login, any x402 payment, any new collection token; gateway [error] lines.
- Note: 47.222.199.62 is this Mac (the rig's own probes and the owner's phone on the same network). The script labels it.
- Known noise: x402 directory and MCP directory liveness probes (x402station, mcpbeat, BotsRated, contextdog, rokmcp) hit /mcp,
  /v1/transcribe and /v1/collections/{id}/query with bad bodies and collect 400/402/404s. Not attacks.

## Baseline, first run (last 24 h to 2026-12-14 17:16Z)
- Web: 4,108 requests from 472 IPs; 132 browser-like IPs. Talks page loaded 18 times; 2 anonymous web searches, 3 keyless /v1
  searches, 4 keyed (ours). 8 users total, 0 logins in 24 h, 1 in 7 d (owner, 12-11). No payments, no new keys or tokens.
- Vulnerability scan: 35.227.174.76 (Google Cloud) sent 580 requests sweeping .env, .git, wp-*, backup .zip/.bak paths. All 404,
  and the ingress rps limit answered 224 of them with 503. Nothing it asked for exists on the site. Two smaller sweeps (10 and 9 paths).
- Scanner-like 4xx: 45.93.136.2 = x402station uptime probe, 376 bad-body posts in one burst. Noise.
- Gateway: 2,803 requests, 56 429s (all ours, transcript fetches from this Mac), 0 5xx. Rate limiting and forward-auth working.
- Bug seen (pre-existing): api-service logs "x402 retention sweep: could not delete payer collection" every hour, twice, because
  channels d7a35b6c… and 8535f901… have chat_sessions rows that block the delete (FK violation). 60 error lines/day, no user impact.
- Small gaps seen: /robots.txt 404 (54 requests), /llms.txt and /openapi.json 404 (agents looking for them).

## Log
## Usage check 2026-12-14 17:16Z, last 24h
- Gateway (/v1, /mcp): 2803 requests from 231 external IPs | status 200x1402 400x491 202x318 404x243 402x128 401x104 429x56 405x54 406x4 304x2 0.113x1 | 429x56 | 5xxx0
  - 580 req | 47.222.199.62 (this Mac) | mostly POST /mcp
  - 376 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 186 req | 65.21.92.231 | mostly POST /mcp
  - 84 req | 222.110.10.12 | mostly POST /mcp
  - 81 req | 188.245.28.111 | mostly POST /mcp
  - 78 req | 77.216.247.56 | mostly POST /v1/transcribe
- Talks queries (collection_query_events): anon/v1/free=3 anon/web/free=2 key/v1/free=4 | distinct IPs 3 | web /talks page loads 18
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 9
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 4108 requests from 472 IPs | status 200x1681 404x854 400x606 202x318 503x224 402x128 401x79 405x63 429x56 308x46 304x27 301x10 206x8 406x4 101x3 302x1 | 404x855 | browser-like IPs 132 | auth 4xx 3
  - 708 req | 47.222.199.62 (this Mac) | Mozilla/5.0
  - 580 req | 35.227.174.76 | Mozilla/5.0
  - 376 req | 45.93.136.2 | x402station/0.1
  - 186 req | 65.21.92.231 | mcpbeat/0.1
  - 84 req | 222.110.10.12 | contextdogbot/0.1
  - 81 req | 188.245.28.111 | rokmcp-collector/0.2
- Probe paths: 410 from 35.227.174.76(343) 49.13.49.149(10) 104.28.251.137(9) 
  - 5 /.git/HEAD
  - 5 /.git/config
  - 4 /xmlrpc.php
  - 4 /wp-config.php.bak
  - 4 /.env
- api-service error lines: 60
  - 30 error: x402 retention sweep: could not delete payer collection
  - 15 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 15 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(376 4xx) ;vulnerability scan: 410 probe paths from 35.227.174.76(343) 49.13.49.149(10) 104.28.251.137(9) ;gateway [error] lines: 1

## Usage check 2026-12-15 01:17Z, last 8h
- Gateway (/v1, /mcp): 850 requests from 109 external IPs | status 200x350 400x194 202x132 404x87 402x39 405x24 401x24 | 429x0 | 5xxx0
  - 126 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 66 req | 51.81.203.50 | mostly POST /mcp
  - 62 req | 65.21.92.231 | mostly POST /mcp
  - 41 req | 82.101.219.104 | mostly POST /mcp
  - 32 req | 188.245.28.111 | mostly POST /mcp
  - 30 req | 63.188.91.251 | mostly POST /v1/transcribe
- Talks queries (collection_query_events): key/v1/free=1 | distinct IPs 1 | web /talks page loads 12
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 1
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1404 requests from 185 IPs | status 200x494 404x256 400x245 202x132 308x117 304x54 402x39 405x32 401x18 101x14 301x2 206x1 | 404x256 | browser-like IPs 28 | auth 4xx 4
  - 192 req | 135.119.73.163 | -
  - 126 req | 45.93.136.2 | x402station/0.1
  - 66 req | 51.81.203.50 | SentinelOracle/0.1
  - 62 req | 65.21.92.231 | mcpbeat/0.1
  - 43 req | 82.101.219.104 | python-httpx2/2.12.0
  - 41 req | 47.222.199.62 (this Mac) | Mozilla/5.0
- Probe paths: 197 from 135.119.73.163(192) 157.245.4.125(3) 80.94.92.67(1) 
  - 3 /wp-login.php
  - 2 /zz.php
  - 2 /yue.php
  - 2 /xwpg.php
  - 2 /x33.php
- api-service error lines: 32
  - 16 error: x402 retention sweep: could not delete payer collection
  - 8 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 8 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(126 4xx) ;vulnerability scan: 197 probe paths from 135.119.73.163(192) 157.245.4.125(3) 80.94.92.67(1) 
- Lead read: 135.119.73.163 = PHP webshell sweep (96 paths, each HTTP 308 then HTTPS 404, 17:47Z, one minute). Nothing exists. 45.93.136.2 = known x402station noise. No humans: 0 logins, 1 keyed search (ours). Retention-sweep bug still open.

## Usage check 2026-12-15 09:33Z, last 8h
- Gateway (/v1, /mcp): 901 requests from 118 external IPs | status 200x388 400x172 202x148 404x87 401x43 402x38 405x22 304x2 406x1 | 429x0 | 5xxx0
  - 126 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 81 req | 51.81.203.50 | mostly POST /mcp
  - 61 req | 65.21.92.231 | mostly POST /mcp
  - 32 req | 222.110.10.12 | mostly POST /mcp
  - 30 req | 63.188.91.251 | mostly POST /v1/transcribe
  - 28 req | 40.160.65.14 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=1 | distinct IPs 1 | web /talks page loads 2
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 1
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1794 requests from 236 IPs | status 404x607 200x472 400x230 202x148 503x130 402x38 401x34 304x33 308x31 301x27 405x22 101x21 406x1 | 404x609 | browser-like IPs 29 | auth 4xx 1
  - 580 req | 34.156.118.190 | Mozilla/5.0
  - 126 req | 45.93.136.2 | x402station/0.1
  - 81 req | 51.81.203.50 | SentinelOracle/0.1
  - 61 req | 65.21.92.231 | mcpbeat/0.1
  - 55 req | 47.222.199.62 (this Mac) | Mozilla/5.0
  - 46 req | 136.243.57.185 | RankSharkBot/1.0
- Probe paths: 356 from 34.156.118.190(343) 85.11.167.160(1) 
  - 2 /.git/HEAD
  - 1 /yii/.env
  - 1 /wwwroot.zip
  - 1 /www/.env
  - 1 /www.zip
- api-service error lines: 32
  - 16 error: x402 retention sweep: could not delete payer collection
  - 8 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 8 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(126 4xx) ;vulnerability scan: 356 probe paths from 34.156.118.190(343) 85.11.167.160(1) 
- Lead read: 34.156.118.190 (Google Cloud) = same .env/.git/backup-zip sweep as the 12-14 baseline scanner, 580 requests in 4 seconds at 07:10Z; 439 404, 130 throttled to 503, its only 200s were / and the landing page's JS. Nothing exists. 45.93.136.2 = known noise. No humans: 0 logins, 2 Talks page loads, 1 keyless search. Retention-sweep bug still open.

## Usage check 2026-12-15 19:01Z, last 8h
- Gateway (/v1, /mcp): 757 requests from 83 external IPs | status 200x309 400x167 202x114 404x80 402x44 401x23 405x20 | 429x0 | 5xxx0
  - 127 req | 45.93.136.2 | mostly POST /v1/transcribe
  - 78 req | 51.81.203.50 | mostly POST /mcp
  - 64 req | 65.21.92.231 | mostly POST /mcp
  - 33 req | 188.245.28.111 | mostly POST /mcp
  - 30 req | 63.188.91.251 | mostly POST /v1/transcribe
  - 28 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): none | distinct IPs 0 | web /talks page loads 3
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 0
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 974 requests from 149 IPs | status 200x357 400x187 404x161 202x114 402x44 405x36 304x33 101x14 308x12 401x10 301x5 206x1 | 404x161 | browser-like IPs 35 | auth 4xx 0
  - 126 req | 45.93.136.2 | x402station/0.1
  - 78 req | 51.81.203.50 | SentinelOracle/0.1
  - 64 req | 65.21.92.231 | mcpbeat/0.1
  - 58 req | 47.222.199.62 (this Mac) | Mozilla/5.0
  - 33 req | 188.245.28.111 | rokmcp-collector/0.2
  - 30 req | 63.188.91.251 | alalanet-prober/1.0
- Probe paths: 2 from 45.138.12.217(1) 45.138.12.215(1) 
  - 2 /.env
- api-service error lines: 32
  - 16 error: x402 retention sweep: could not delete payer collection
  - 8 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 8 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(127 4xx) 
- Lead read: only flag is the known x402station noise. Two single .env probes, both 404. No humans: 0 logins, 0 Talks searches, 3 page loads. Retention-sweep bug still open.

## Usage check 2026-12-16 03:02Z, last 8h
- Gateway (/v1, /mcp): 894 requests from 127 external IPs | status 200x379 400x179 202x151 404x86 402x37 401x34 405x28 | 429x0 | 5xxx0
  - 125 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 72 req | 51.81.203.50 | mostly POST /mcp
  - 61 req | 65.21.92.231 | mostly POST /mcp
  - 30 req | 63.188.91.251 | mostly POST /v1/transcribe
  - 28 req | 222.110.10.12 | mostly POST /mcp
  - 27 req | 77.216.247.56 | mostly POST /v1/transcribe
- Talks queries (collection_query_events): key/v1/free=2 | distinct IPs 1 | web /talks page loads 39
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 2
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 2276 requests from 211 IPs | status 404x591 200x539 308x253 301x253 400x217 202x151 503x134 402x37 304x33 405x32 401x24 101x10 206x2 | 404x591 | browser-like IPs 48 | auth 4xx 0
  - 580 req | 34.77.209.91 | Mozilla/5.0
  - 436 req | 103.151.173.212 | Mozilla/5.0
  - 125 req | 45.93.136.2 | x402station/0.1
  - 72 req | 51.81.203.50 | SentinelOracle/0.1
  - 67 req | 46.224.143.241 | Mozilla/5.0
  - 61 req | 65.21.92.231 | mcpbeat/0.1
- Probe paths: 356 from 34.77.209.91(343) 187.17.228.241(1) 
  - 1 /yii/.env
  - 1 /wwwroot.zip
  - 1 /www/.env
  - 1 /www.zip
  - 1 /www.sql
- api-service error lines: 4
  - 2 error: x402 retention sweep: could not delete payer collection
  - 1 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 1 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(125 4xx) ;vulnerability scan: 356 probe paths from 34.77.209.91(343) 187.17.228.241(1) 
- Lead read: 34.77.209.91 (Google Cloud) = the same .env/.git/backup-zip sweep as 12-15, 480 requests in one burst at 19:22Z, 405 404 and 62 throttled 503; its only 200s were the landing page's JS. 103.151.173.212 = a 7-minute crawl at 19:02Z answered almost entirely with 301/308 redirects, 15 200s on landing assets, nothing sensitive exists. /v1/transcribe callers were x402 probes (ExocoreProbe "unpaid check of x402 payment terms" and similar), all 400/402, nothing paid. Known x402station noise. No human use: 0 logins, 2 free Talks queries from 1 IP, 39 /talks loads, 2 chat sessions. Retention-sweep error still open (2 lines).

## Usage check 2026-12-16 11:03Z, last 8h
- Gateway (/v1, /mcp): 877 requests from 125 external IPs | status 200x371 400x169 202x135 404x91 401x40 402x39 405x29 304x2 406x1 | 429x0 | 5xxx0
  - 126 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 84 req | 51.81.203.50 | mostly POST /mcp
  - 63 req | 65.21.92.231 | mostly POST /mcp
  - 32 req | 63.188.91.251 | mostly POST /mcp
  - 32 req | 188.245.28.111 | mostly POST /mcp
  - 28 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=1 | distinct IPs 1 | web /talks page loads 15
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 1
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1603 requests from 203 IPs | status 404x537 200x498 400x206 202x135 308x43 304x41 402x39 401x32 405x29 301x29 101x10 206x3 406x1 | 404x537 | browser-like IPs 28 | auth 4xx 1
  - 370 req | 34.156.118.190 | Mozilla/5.0
  - 126 req | 45.93.136.2 | x402station/0.1
  - 84 req | 51.81.203.50 | SentinelOracle/0.1
  - 63 req | 65.21.92.231 | mcpbeat/0.1
  - 40 req | 47.222.199.62 (this Mac) | Mozilla/5.0
  - 40 req | 35.206.124.100 | Mozilla/5.0
- Probe paths: 133 from 34.156.118.190(111) 204.57.40.12(2) 104.248.128.185(2) 
  - 2 /wp-links-opml.php
  - 2 /.git/HEAD
  - 1 /xmlrpc.php
  - 1 /wwwroot.zip
  - 1 /www.zip
- api-service error lines: 32
  - 16 error: x402 retention sweep: could not delete payer collection
  - 8 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 8 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(126 4xx) ;vulnerability scan: 133 probe paths from 34.156.118.190(111) 204.57.40.12(2) 104.248.128.185(2) 
- Lead read: 34.156.118.190 (Google Cloud) is the 12-15 09:33Z scanner back for a 3-second burst at 10:06Z (370 requests, 359 404, only landing JS 200). 35.206.124.100 (also Google Cloud) spent an hour 08:45-09:42Z loading /talks?q=... with real questions and conference filters (evals for RAG, MCP vs function calling, inference on Kubernetes): an agent or crawler exercising the Talks page, no abuse, 1 free query recorded. AhrefsBot hit /api/auth/refresh once (401): noise. Retention-sweep error still open (32 lines, the hourly pair). No human use: 0 logins, 15 /talks loads, 1 chat session.

## Usage check 2026-12-16 19:04Z, last 8h
- Gateway (/v1, /mcp): 793 requests from 102 external IPs | status 200x327 400x166 202x120 404x83 402x46 401x26 405x24 406x1 | 429x0 | 5xxx0
  - 126 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 78 req | 51.81.203.50 | mostly POST /mcp
  - 61 req | 65.21.92.231 | mostly POST /mcp
  - 32 req | 63.188.91.251 | mostly POST /v1/transcribe
  - 28 req | 222.110.10.12 | mostly POST /mcp
  - 26 req | 77.216.247.56 | mostly POST /v1/transcribe
- Talks queries (collection_query_events): none | distinct IPs 0 | web /talks page loads 10
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 0
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1184 requests from 207 IPs | status 200x456 400x243 404x170 202x120 402x46 304x32 101x28 405x27 401x22 308x18 302x10 301x7 501x2 206x2 406x1 | 404x170 | browser-like IPs 28 | auth 4xx 10
  - 126 req | 45.93.136.2 | x402station/0.1
  - 78 req | 51.81.203.50 | SentinelOracle/0.1
  - 61 req | 65.21.92.231 | mcpbeat/0.1
  - 45 req | 47.222.199.62 (this Mac) | Mozilla/5.0
  - 35 req | 49.13.49.149 | Mozilla/5.0
  - 32 req | 63.188.91.251 | alalanet-prober/1.0
- Probe paths: 23 from 49.13.49.149(10) 172.69.70.130(2) 172.64.217.56(2) 
  - 8 /wp-admin/install.php
  - 2 /.git/config
  - 1 /wp-config.php~
  - 1 /wp-config.php.bak
  - 1 /vpn/js/rdx/core/lang/rdx_en.json.gz
- api-service error lines: 32
  - 16 error: x402 retention sweep: could not delete payer collection
  - 8 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 8 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(126 4xx) ;vulnerability scan: 23 probe paths from 49.13.49.149(10) 172.69.70.130(2) 172.64.217.56(2) 
- Lead read: 49.13.49.149 (Hetzner) = a 1-second WordPress/.git probe burst at 16:41Z, 23 404 + landing assets 200. 63.188.91.251 (alalanet-prober) and 77.216.247.56 = x402 term probes on /v1/transcribe and /mcp, all 400, nothing paid. Ten 401s on /api/auth/refresh from 173.252.x.x = Facebook's link-preview crawler following a shared link, noise. The two '501' in the status column are request sizes on contextdogbot 400s, not 501 responses. Retention-sweep error still open (hourly pair). No human use: 0 logins, 0 Talks queries, 10 /talks loads.
- Daily digest 2026-12-16 (03Z, 11Z, 19Z runs): 0 logins, 3 free Talks queries (one Google Cloud agent browsing real questions), 64 /talks loads, 0 money; three scanner bursts (two GCP, one Hetzner) all 404/503; x402 term probes on transcribe/mcp all 400/402; gateway 0 5xx all day; retention-sweep bug still logging.

## Usage check 2026-12-17 03:06Z, last 8h
- Gateway (/v1, /mcp): 840 requests from 109 external IPs | status 200x345 400x173 202x134 404x92 402x39 401x34 405x22 406x1 | 429x0 | 5xxx0
  - 126 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 78 req | 51.81.203.50 | mostly POST /mcp
  - 64 req | 65.21.92.231 | mostly POST /mcp
  - 32 req | 188.245.28.111 | mostly POST /mcp
  - 30 req | 63.188.91.251 | mostly POST /v1/transcribe
  - 28 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=1 | distinct IPs 1 | web /talks page loads 14
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 1
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1793 requests from 237 IPs | status 404x543 200x458 400x224 308x183 202x134 503x77 301x54 402x39 405x26 401x24 304x20 101x7 206x3 406x1 | 404x543 | browser-like IPs 54 | auth 4xx 0
  - 370 req | 35.190.152.84 | Mozilla/5.0
  - 224 req | 20.75.89.222 | -
  - 126 req | 45.93.136.2 | x402station/0.1
  - 90 req | 5.102.169.102 | Mozilla/5.0
  - 78 req | 51.81.203.50 | SentinelOracle/0.1
  - 64 req | 65.21.92.231 | mcpbeat/0.1
- Probe paths: 361 from 20.75.89.222(224) 35.190.152.84(111) 104.23.251.171(3) 
  - 10 /wp-admin/install.php
  - 3 /config.php
  - 2 /zwso.php
  - 2 /xwpg.php
  - 2 /xmlrpcs.php
- api-service error lines: 32
  - 16 error: x402 retention sweep: could not delete payer collection
  - 8 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 8 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(126 4xx) ;vulnerability scan: 361 probe paths from 20.75.89.222(224) 35.190.152.84(111) 104.23.251.171(3) 
- Lead read: 20.75.89.222 (Azure) = a 7-second WordPress webshell sweep at 19:49Z, 112 308 + 112 404, nothing served. 35.190.152.84 (Google Cloud) = the recurring scanner, 370 requests from 20:35Z, 282 404 + 77 throttled 503, only landing JS 200. 5.102.169.102 = a 10-second crawl that followed the Talks page's own sample-question links (the same four /talks?q= URLs the 11Z 'agent' loaded), so yesterday's 'agent browsing' was most likely a crawler following site links too; 1 free query recorded. Retention-sweep error still open. No human use: 0 logins, 14 /talks loads, 1 chat session. Host disk: hit 100% during a render at 23:46Z, 3.8 GB free after cleanup, owner told.

## Usage check 2026-12-17 11:06Z, last 8h
- Gateway (/v1, /mcp): 896 requests from 123 external IPs | status 200x368 400x190 202x135 404x88 401x47 402x36 405x28 406x2 304x2 | 429x0 | 5xxx0
  - 125 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 75 req | 51.81.203.50 | mostly POST /mcp
  - 63 req | 65.21.92.231 | mostly POST /mcp
  - 32 req | 63.188.91.251 | mostly POST /mcp
  - 28 req | 40.160.65.14 | mostly POST /mcp
  - 28 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=1 | distinct IPs 1 | web /talks page loads 9
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 1
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 2105 requests from 228 IPs | status 404x751 200x456 400x317 503x288 202x135 402x36 401x34 405x31 308x31 413x20 406x2 304x2 302x2 | 404x751 | browser-like IPs 26 | auth 4xx 0
  - 580 req | 136.64.11.151 | Mozilla/5.0
  - 255 req | 185.177.72.42 | Mozilla/5.0
  - 140 req | 217.60.75.12 | Mozilla/5.0
  - 125 req | 45.93.136.2 | x402station/0.1
  - 75 req | 51.81.203.50 | SentinelOracle/0.1
  - 63 req | 65.21.92.231 | mcpbeat/0.1
- Probe paths: 564 from 136.64.11.151(343) 185.177.72.42(107) 217.60.75.12(23) 
  - 12 /wp-admin/install.php
  - 5 /.env.local
  - 3 /wp-config.php~
  - 3 /wp-config.php.save
  - 3 /wp-config.php.bak
- api-service error lines: 32
  - 16 error: x402 retention sweep: could not delete payer collection
  - 8 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 8 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- **FLAGS:** scanner-like IPs: 45.93.136.2(125 4xx) ;vulnerability scan: 564 probe paths from 136.64.11.151(343) 185.177.72.42(107) 217.60.75.12(23) 
- Lead read: three scanner bursts, nothing served: 136.64.11.151 = 580 requests in 1 second at 06:55Z (288 throttled 503, 281 404); 185.177.72.42 = a 38-second .env/wp-config sweep at 04:51Z (221 404, 20 413 on oversized POST bodies); 217.60.75.12 = a 1-minute .env sweep at 03:15Z. The two 200s on .env-named paths (/library/.env HEAD, /?__nextDefaultLocale=.env, /json) are the dashboard's SPA fallback HTML (1980 B, verified live), not files. Retention-sweep error still open. No human use: 0 logins, 9 /talks loads, 1 chat session, 1 free query. Host disk 2.8 GB free.

## 2026-12-17 19:08Z (8h) — scanner noise only; one benign rate-limiter line at the deploy; no human use
- Gateway: 832 req / 118 IPs; 0 5xx, 0 429. Known noise: 45.93.136.2 x402station (124, 4xx); registry health pollers on /mcp (SentinelOracle 75, mcpbeat 61, rokmcp-collector 33, 222.110.10.12 28); 63.188.91.251 "alalanet-prober/1.0" reading x402 terms on /v1/transcribe (15× 400) and /mcp (15× 200); 49 req from this Mac = the deploy checks and dry run.
- Talks: 2 free /v1 queries + 1 web query from 2 IPs; 6 /talks page loads. Users: 0 logins, 0 new, 0 sessions. Money: none.
- Probes: 19 paths, 49.13.49.149 (Hetzner, same as 11:06Z) wp-admin/.git/wp-config, 104.2x.x Cloudflare-fronted /vpn path; all 404.
- api-service: ONE warn 18:30:32 "v1 rate limiter failing OPEN (B5): Redis Stream isn't writeable", the second after the pod start of the TALKS_REFRESH deploy (rollout 18:28–18:30); not repeated; fail-open is the documented policy. The retention-sweep pair appears once (the log is from the 18:30 pod only). FLAG = x402station only.
- Deploys today (recorded in NO_COUNT.md §2 and TALKS_REFRESH.md §1.5): frontend + api-service (no count) 17:5xZ; api-service + mcp-shim (langchain-interrupt) 18:2xZ. Disk: owner-approved cleanup of Caches/Downloads/hyperframes cache, 7.8 GB free.
- TikTok: E01 registries 74 views / 1 comment; I01 deadlocks 33 views / 0 comments (still filtered). Posts 16.
- Daily digest (Dec 17) sent to the owner.

### 2026-12-17T22:08Z B1 live read-only run (lead, 24 h window, ops/watch-outcomes c40494d)

```
## Usage check 2026-12-17 22:08Z, last 24h
- Gateway (/v1, /mcp): 2651 requests from 253 external IPs | status 200x1166 400x529 202x395 404x257 402x116 401x109 405x73 406x3 304x2 499x1 | 429x0 | 5xxx0
  - 375 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 228 req | 51.81.203.50 | mostly POST /mcp
  - 186 req | 65.21.92.231 | mostly POST /mcp
  - 94 req | 63.188.91.251 | mostly POST /mcp
  - 88 req | 222.110.10.12 | mostly POST /mcp
  - 81 req | 188.245.28.111 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=5 anon/web/free=1 | distinct IPs 5 | web /talks page loads 15
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 6
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 4366 requests from 537 IPs | status 200x1412 404x1104 400x748 202x395 503x288 402x116 405x78 401x73 308x71 413x20 304x20 301x15 302x10 101x7 206x4 406x3 499x2 | 404x1104 | browser-like IPs 98 | auth 4xx 2
  - 580 req | 136.64.11.151 | Mozilla/5.0
  - 375 req | 45.93.136.2 | x402station/0.1
  - 255 req | 185.177.72.42 | Mozilla/5.0
  - 228 req | 51.81.203.50 | SentinelOracle/0.1
  - 194 req | 47.222.199.62 (this Mac) | node
  - 186 req | 65.21.92.231 | mcpbeat/0.1
- Probe paths: 594 from 136.64.11.151(343) 185.177.72.42(107) 217.60.75.12(23) 
  - 26 /wp-admin/install.php
  - 5 /.env.local
  - 4 /wp-config.php~
  - 4 /wp-config.php.bak
  - 4 /phpinfo.php
- api-service error lines: 13
  - 6 error: x402 retention sweep: could not delete payer collection
  - 3 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" viol
  - 3 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" viol
- Transcription: jobs failed=1 processing=1 (videos_failed 32) | videos completed 0, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: off (owner decision D1 pending)
- **FLAGS:** scanner-like IPs: 45.93.136.2(375 4xx) ;vulnerability scan: 594 probe paths from 136.64.11.151(343) 185.177.72.42(107) 217.60.75.12(23) 
```
Reading: the 20:03Z failed job shows (jobs failed=1, videos_failed 32) and the running retry (processing=1); videos failed 0 because the 32 failed rows were deleted at 22:07Z under TALKS_REFRESH R8 before this run; transcriptor 0 error lines because the pod was replaced at 22:00Z (the log window restarts with the pod, a known limit); the vulnerability-scan flag (594 probe paths, 136.64.11.151 leading) is new and goes to the 03:08Z tick's read.

## Usage check 2026-12-18 03:09Z, last 8h
- Gateway (/v1, /mcp): 1200 requests from 119 external IPs | status 200x714 400x164 202x147 404x86 402x33 401x31 405x25 | 429x0 | 5xxx0
  - 125 req | 45.93.136.2 | mostly POST /v1/transcribe
  - 72 req | 51.81.203.50 | mostly POST /mcp
  - 64 req | 65.21.92.231 | mostly POST /mcp
  - 40 req | 47.222.199.62 (this Mac) | mostly GET /v1/channels/4282d397-a7f1-4e9f-bd3a-cdb4fc81887f/sources
  - 32 req | 188.245.28.111 | mostly POST /mcp
  - 31 req | 63.188.91.251 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=1 key/v1/free=1 | distinct IPs 2 | web /talks page loads 0
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 2
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1395 requests from 183 IPs | status 200x809 400x197 202x147 404x130 402x33 405x25 401x21 308x18 301x8 304x5 206x1 101x1 | 404x131 | browser-like IPs 34 | auth 4xx 1
  - 403 req | 47.222.199.62 (this Mac) | Python-urllib/3.9
  - 125 req | 45.93.136.2 | x402station/0.1
  - 72 req | 51.81.203.50 | SentinelOracle/0.1
  - 64 req | 65.21.92.231 | mcpbeat/0.1
  - 32 req | 188.245.28.111 | rokmcp-collector/0.2
  - 31 req | 63.188.91.251 | alalanet-prober/1.0
- Probe paths: 12 from 172.70.111.93(2) 172.68.54.76(2) 162.158.63.167(2) 
  - 10 /wp-admin/install.php
  - 1 /wp/xmlrpc.php
  - 1 /admin/config.php
- api-service error lines: 0
- api-service failure events (B2 warn lines): none
- Transcription: jobs completed=2 failed=1 partial=1 (videos_failed 47) | videos completed 32, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 45.93.136.2(125 4xx) 
- Lead read: the scanner flag is the same x402 crawler (`x402station/0.1`, POST /v1/transcribe answered 402/400, nothing paid) seen at 19:08Z; no action, owner decides. Retention sweep after RETENTION_FIX: 01:08Z 'deleted payer collection' x2, zero `chat_session_context_check` errors in 4 h, so the fix is verified in production. jobs failed=1 partial=1 are today's known LangChain runs; videos failed 0 since. B2 failure events: none. Canary dormant (no key file).

## Usage check 2026-12-18 11:10Z, last 8h
- Gateway (/v1, /mcp): 901 requests from 137 external IPs | status 200x387 400x171 202x144 404x91 401x42 402x35 405x28 304x2 406x1 | 429x0 | 5xxx0
  - 125 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 63 req | 51.81.203.50 | mostly POST /mcp
  - 61 req | 65.21.92.231 | mostly POST /mcp
  - 32 req | 63.188.91.251 | mostly POST /mcp
  - 28 req | 222.110.10.12 | mostly POST /mcp
  - 26 req | 77.216.247.56 | mostly POST /v1/transcribe
- Talks queries (collection_query_events): none | distinct IPs 0 | web /talks page loads 0
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 0
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1695 requests from 233 IPs | status 404x596 200x439 400x211 202x144 503x141 308x39 402x35 401x30 405x28 301x22 302x7 304x2 406x1 | 404x597 | browser-like IPs 38 | auth 4xx 0
  - 580 req | 34.77.117.15 | Mozilla/5.0
  - 125 req | 45.93.136.2 | x402station/0.1
  - 63 req | 51.81.203.50 | SentinelOracle/0.1
  - 61 req | 65.21.92.231 | mcpbeat/0.1
  - 32 req | 63.188.91.251 | alalanet-prober/1.0
  - 28 req | 40.160.65.14 | Glama/1.0
- Probe paths: 367 from 34.77.117.15(343) 104.22.193.87(4) 172.70.83.46(2) 
  - 10 /wp-admin/install.php
  - 2 /..%2F..%2F..%2F..%2F..%2F..%2Fetc%2Fpasswd
  - 1 /yii/.env
  - 1 /wwwroot.zip
  - 1 /www/.env
- api-service error lines: 0
- api-service failure events (B2 warn lines): none
- Transcription: jobs none (videos_failed 0) | videos completed 0, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 45.93.136.2(125 4xx) ;vulnerability scan: 367 probe paths from 34.77.117.15(343) 104.22.193.87(4) 172.70.83.46(2) 
- Lead read: new vulnerability scan from 34.77.117.15 (a Google Cloud address, 580 requests, 343 probe paths: wp-config/.env/passwd variants), all answered 404 or 503 by the ingress with no backend touched; the 141 x 503 in the window are all that scanner's paths, every pod Running, no error lines. Same x402 crawler (45.93.136.2) now probing /v1/collections/:id/query, 4xx, nothing paid. No real users, no transcription work in the window. Canary dormant.

## Usage check 2026-12-19 15:49Z, last 24h
- Gateway (/v1, /mcp): 2488 requests from 235 external IPs | status 200x1022 400x505 202x385 404x268 401x122 402x120 405x63 304x2 406x1 | 429x0 | 5xxx0
  - 376 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 203 req | 51.81.203.50 | mostly POST /mcp
  - 188 req | 65.21.92.231 | mostly POST /mcp
  - 94 req | 63.188.91.251 | mostly POST /mcp
  - 89 req | 188.245.28.111 | mostly POST /mcp
  - 84 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=3 | distinct IPs 3 | web /talks page loads 61
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 3
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 3720 requests from 448 IPs | status 200x1292 404x986 400x657 202x385 402x120 401x91 308x71 405x64 301x36 302x10 304x3 206x3 408x1 406x1 | 404x988 | browser-like IPs 68 | auth 4xx 3
  - 400 req | 82.97.10.18 | Tendbble-Connectivity-Check/1.0
  - 376 req | 45.93.136.2 | x402station/0.1
  - 203 req | 51.81.203.50 | SentinelOracle/0.1
  - 188 req | 65.21.92.231 | mcpbeat/0.1
  - 94 req | 63.188.91.251 | alalanet-prober/1.0
  - 89 req | 188.245.28.111 | rokmcp-collector/0.2
- Probe paths: 117 from 193.47.62.120(35) 45.148.10.16(13) 49.13.49.149(10) 
  - 30 /wp-admin/install.php
  - 10 /.env
  - 4 /..%2F..%2F..%2F..%2F..%2F..%2Fetc%2Fpasswd
  - 3 /wp-content/plugins/translatepress-multilingual/readme.txt
  - 3 /wp-content/plugins/my-calendar/readme.txt
- api-service error lines: 0
- api-service failure events (B2 warn lines): none
- Transcription: jobs none (videos_failed 0) | videos completed 0, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 45.93.136.2(376 4xx) ;vulnerability scan: 117 probe paths from 193.47.62.120(35) 45.148.10.16(13) 49.13.49.149(10) 
- Lead read: the 19:10Z 12-18 tick was missed (the lead's seat was idle from ~03:15Z 12-18 to 15:49Z 12-19); this 24 h window covers the gap. Same x402 crawler (376 4xx on the query endpoint, nothing paid); probe scans from three new addresses, all 404 at the ingress; 400 requests from a connectivity-check bot. Real traffic: 61 /talks page loads from 6 browser-like IPs and 3 free anonymous talks queries. No transcription work, no errors, canary dormant.

## Usage check 2026-12-20 16:54Z, last 24h
- Gateway (/v1, /mcp): 2328 requests from 244 external IPs | status 200x937 400x514 202x335 404x261 402x126 401x91 405x56 406x4 415x2 304x2 | 429x0 | 5xxx0
  - 375 req | 45.93.136.2 | mostly POST /v1/transcribe
  - 188 req | 65.21.92.231 | mostly POST /mcp
  - 93 req | 63.188.91.251 | mostly POST /mcp
  - 89 req | 188.245.28.111 | mostly POST /mcp
  - 84 req | 222.110.10.12 | mostly POST /mcp
  - 79 req | 77.216.247.56 | mostly POST /v1/transcribe
- Talks queries (collection_query_events): anon/v1/free=1 | distinct IPs 1 | web /talks page loads 56
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 1
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1827 requests from 274 IPs | status 200x664 404x402 400x325 202x173 402x66 308x56 401x55 301x39 405x32 302x9 406x4 415x2 | 404x402 | browser-like IPs 43 | auth 4xx 7
  - 190 req | 45.93.136.2 | x402station/0.1
  - 97 req | 34.96.40.5 | Mozilla/5.0
  - 96 req | 65.21.92.231 | mcpbeat/0.1
  - 60 req | 98.87.134.168 | MCP-Tower-Scanner/1
  - 60 req | 34.96.40.75 | Mozilla/5.0
  - 49 req | 40.160.65.14 | Glama/1.0
- Probe paths: 79 from 45.148.10.16(22) 49.13.49.149(10) 104.28.219.137(5) 
  - 16 /wp-admin/install.php
  - 6 /.git/config
  - 6 /.env
  - 3 /wp-config.php.bak
  - 2 /wp-content/plugins/translatepress-multilingual/readme.txt
- api-service error lines: 0
- api-service failure events (B2 warn lines): none
- Transcription: jobs none (videos_failed 0) | videos completed 0, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 45.93.136.2(375 4xx) ;vulnerability scan: 79 probe paths from 45.148.10.16(22) 49.13.49.149(10) 104.28.219.137(5) 
- Lead read: unchanged pattern. Same x402 crawler (375 4xx, nothing paid), small probe scans all 404 at the ingress, a new 'MCP-Tower-Scanner' user agent on /mcp (unauthenticated, 4xx). Real traffic: 56 /talks page loads, 1 free question, 43 browser-like IPs. No transcription work, no errors, canary dormant.

## Usage check 2026-12-21 01:13Z, last 8h
- Gateway (/v1, /mcp): 792 requests from 91 external IPs | status 200x308 400x164 404x128 202x110 402x42 401x28 405x11 201x1 | 429x0 | 5xxx0
  - 126 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 61 req | 65.21.92.231 | mostly POST /mcp
  - 42 req | 15.204.10.2 | mostly POST /mcp
  - 31 req | 63.188.91.251 | mostly POST /mcp
  - 28 req | 222.110.10.12 | mostly POST /mcp
  - 26 req | 77.216.247.56 | mostly POST /v1/transcribe
- Talks queries (collection_query_events): anon/v1/free=1 key/v1/free=1 | distinct IPs 2 | web /talks page loads 38
- Users: 8 total | logged in 1 | new 0 | login events 1 | sessions used 1 | chat sessions 5
- Money/keys: x402 none | key audit none | collection tokens 1
- Web (ingress-nginx, all hosts): 1621 requests from 163 IPs | status 404x486 200x461 400x187 308x164 202x109 304x76 402x42 401x42 301x17 405x15 101x11 302x10 206x1 | 404x486 | browser-like IPs 28 | auth 4xx 8
  - 280 req | 20.226.92.40 | -
  - 192 req | 47.222.199.62 (this Mac) | Mozilla/5.0
  - 170 req | 35.219.158.83 | Mozilla/5.0
  - 126 req | 45.93.136.2 | x402station/0.1
  - 61 req | 65.21.92.231 | mcpbeat/0.1
  - 56 req | 35.217.93.240 | Mozilla/5.0
- Probe paths: 319 from 20.226.92.40(280) 93.123.109.165(20) 35.219.158.83(3) 
  - 10 /wp-admin/install.php
  - 4 /zkk.php
  - 4 /xwpg.php
  - 4 /xox.php
  - 4 /xfmiggbi.php
- api-service error lines: 0
- api-service failure events (B2 warn lines): none
- Transcription: jobs completed=1 (videos_failed 0) | videos completed 8, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 45.93.136.2(126 4xx) ;vulnerability scan: 319 probe paths from 20.226.92.40(280) 93.123.109.165(20) 35.219.158.83(3) ;logins: 1;new collection tokens: 1
- Lead read: the 1 login, 1 token, 1 job / 8 videos are the owner's OpenRig collection (17:20-17:34Z). 45.93.136.2 (x402station) is the recurring unpaid-query client seen 12-18/12-19 (402s, nothing served). Probe paths are WordPress scanning, all 404. No action; nothing proposed.

## Cleanup 01:3xZ 2026-12-21: October test collections (owner's word 01:25Z)
Deleted 15 auto-named 'Transcription <ts>' collections (gannsystems 12, gmail 3): each held 1 test video (one held 4; 'Me at the zoo', 'Big Buck Bunny', shorts), 18 videos, 15 ingest_jobs, 15 chat sessions in all, cascaded by FK. Qdrant: 18 vector collections removed (cc-<user>-<id>-default/-memory). Not touched: the x402.invalid account's 11-24 collection, OpenRig, Conference Talks 2026 and the 15 named gannsystems collections. Note: my 01:18Z message called them empty; they were one-video test jobs.

## Usage check 2026-12-21 09:14Z, last 8h
- Gateway (/v1, /mcp): 907 requests from 119 external IPs | status 200x385 400x171 202x144 404x88 401x46 402x43 405x26 406x2 304x2 | 429x0 | 5xxx0
  - 124 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 90 req | 15.204.10.2 | mostly POST /mcp
  - 63 req | 65.21.92.231 | mostly POST /mcp
  - 32 req | 63.188.91.251 | mostly POST /mcp
  - 32 req | 188.245.28.111 | mostly POST /mcp
  - 28 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=1 | distinct IPs 1 | web /talks page loads 8
- Users: 8 total | logged in 2 | new 0 | login events 6 | sessions used 6 | chat sessions 1
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 3109 requests from 213 IPs | status 404x1148 200x772 503x388 400x229 304x174 202x144 401x48 402x43 308x38 405x26 301x26 101x25 302x17 206x17 403x8 499x3 406x2 201x1 | 404x1148 | browser-like IPs 44 | auth 4xx 12
  - 682 req | 35.195.199.35 | Mozilla/5.0
  - 681 req | 35.205.8.35 | Mozilla/5.0
  - 613 req | 47.222.199.62 (this Mac) | Mozilla/5.0
  - 124 req | 45.93.136.2 | x402station/0.1
  - 90 req | 15.204.10.2 | SentinelOracle/0.1
  - 63 req | 65.21.92.231 | mcpbeat/0.1
- Probe paths: 764 from 35.195.199.35(360) 35.205.8.35(359) 45.138.12.40(3) 
  - 10 /wp-admin/install.php
  - 6 /.git/HEAD
  - 4 /.git/config
  - 2 /yii/.env
  - 2 /xmlrpc.php
- api-service error lines: 31
  - 6 error: Get user widgets error: User not found
  - 6 error: Get user channels error: User not found
  - 6 error: Get dashboard stats error: User not found
- api-service failure events (B2 warn lines): none
- Transcription: jobs none (videos_failed 0) | videos completed 0, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 45.93.136.2(124 4xx) ;vulnerability scan: 764 probe paths from 35.195.199.35(360) 35.205.8.35(359) 45.138.12.40(3) ;auth 4xx: 12;logins: 6
- Lead read: the 31 'error' lines are 01:22Z, between the owner's gmail (01:20:55) and gannsystems (01:23:46) Google sign-ins: two token exchanges for an auth0| password identity with no local user (the owner's password sign-up for the gmail address is a separate Auth0 identity), each cascading into 3x3 'User not found' dashboard reads; plus 3 logout 'Invalid URL' warns from an empty referer, handled by the default redirect. Scanner 45.93.136.2 unchanged (402s). Probe sweep 764 paths from two 35.x GCP hosts, all 404. No action; one line to the owner about the orphan password identity.

## Usage check 2026-12-21 17:15Z, last 8h
- Gateway (/v1, /mcp): 813 requests from 108 external IPs | status 200x351 400x162 202x133 404x79 402x44 405x22 401x21 406x1 | 429x0 | 5xxx0
  - 126 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 63 req | 15.204.10.2 | mostly POST /mcp
  - 61 req | 65.21.92.231 | mostly POST /mcp
  - 33 req | 188.245.28.111 | mostly POST /mcp
  - 32 req | 63.188.91.251 | mostly POST /mcp
  - 28 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): none | distinct IPs 0 | web /talks page loads 12
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 0
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 1166 requests from 186 IPs | status 200x459 400x210 404x204 202x133 402x44 304x33 308x25 405x22 401x10 301x10 101x9 499x3 206x2 406x1 302x1 | 404x204 | browser-like IPs 29 | auth 4xx 2
  - 127 req | 45.93.136.2 | x402station/0.1
  - 96 req | 47.222.199.62 (this Mac) | claude-code/2.1.353
  - 63 req | 15.204.10.2 | SentinelOracle/0.1
  - 61 req | 65.21.92.231 | mcpbeat/0.1
  - 35 req | 49.13.49.149 | Mozilla/5.0
  - 33 req | 188.245.28.111 | rokmcp-collector/0.2
- Probe paths: 36 from 49.13.49.149(10) 167.71.202.93(10) 104.22.195.10(6) 
  - 12 /wp-admin/install.php
  - 1 /xmlrpc.php
  - 1 /wp-config.php~
  - 1 /wp-config.php.bak
  - 1 /uploads.php
- api-service error lines: 1
  - 1 error: TypeError: Invalid URL
- api-service failure events (B2 warn lines): none
- Transcription: jobs none (videos_failed 0) | videos completed 0, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 45.93.136.2(126 4xx) ;vulnerability scan: 36 probe paths from 49.13.49.149(10) 167.71.202.93(10) 104.22.195.10(6) 
- Lead read: quiet; no logins, no jobs, nothing spent. 45.93.136.2 unchanged (402s). One api-service error line (see above). No action.

## Usage check 2026-12-23 17:27Z, last 48h
- Gateway (/v1, /mcp): 4229 requests from 341 external IPs | status 200x1722 400x844 202x643 404x443 401x244 402x219 405x102 406x8 304x4 | 429x0 | 5xxx0
  - 660 req | 45.93.136.2 | mostly POST /v1/collections/:id/query
  - 327 req | 65.21.92.231 | mostly POST /mcp
  - 192 req | 15.204.10.2 | mostly POST /mcp
  - 162 req | 63.188.91.251 | mostly POST /mcp
  - 153 req | 188.245.28.111 | mostly POST /mcp
  - 144 req | 222.110.10.12 | mostly POST /mcp
- Talks queries (collection_query_events): anon/v1/free=4 anon/web/free=1 | distinct IPs 5 | web /talks page loads 240
- Users: 8 total | logged in 0 | new 0 | login events 0 | sessions used 0 | chat sessions 5
- Money/keys: x402 none | key audit none | collection tokens 0
- Web (ingress-nginx, all hosts): 10342 requests from 864 IPs | status 404x3519 200x2993 400x1215 308x872 202x740 401x289 402x248 301x198 405x121 304x75 302x35 101x20 406x9 206x6 502x1 499x1 | 404x3521 | browser-like IPs 206 | auth 4xx 43
  - 1167 req | 82.97.10.18 | Tendbble-Connectivity-Check/1.0
  - 751 req | 45.93.136.2 | x402station/0.1
  - 450 req | 20.9.83.200 | -
  - 372 req | 65.21.92.231 | mcpbeat/0.1
  - 277 req | 34.176.99.145 | Mozilla/5.0
  - 259 req | 15.204.10.2 | SentinelOracle/0.1
- Probe paths: 1621 from 20.9.83.200(450) 34.176.99.145(253) 20.22.186.66(198) 
  - 60 /wp-admin/install.php
  - 13 /.env
  - 12 /wp-content/plugins/hellopress/wp_filemanager.php
  - 12 /this_is_a_new_hello_world.php
  - 12 /946448.php
- api-service error lines: 1
  - 1 [AUTH ERROR] Error in Auth0 callback AppError: Code verifier not found
- api-service failure events (B2 warn lines): none
- Transcription: jobs none (videos_failed 0) | videos completed 0, failed 0 | top causes none | uploads/content completed 0, failed 0 (top: none) | stuck 0
- Transcriptor: 0 error lines | no named phrases | top: none
- Canary: wallet not configured (no key file; nothing spent)
- **FLAGS:** scanner-like IPs: 77.216.247.56(124 4xx) 45.93.136.2(660 4xx) ;vulnerability scan: 1621 probe paths from 20.9.83.200(450) 34.176.99.145(253) 20.22.186.66(198) ;auth 4xx: 43
- Lead read (48h window: the lead was paused on a usage-limit prompt 12-21 23:16Z to 12-23 17:26Z and missed five 8h ticks). Quiet: no logins, no jobs, nothing spent, no 5xx. 45.93.136.2 (x402station) and 77.216.247.56 (unauthenticated /v1/transcribe posts) both only 401/402s. Probe sweeps from three cloud hosts, all 404. No action.
