# Proxy chain: multiple YouTube egress options behind one abstraction

**Status:** planned, not started. Owner discussion 2026-10-17. Not part of T3. Sequence after
`HOTFIX_CAPTIONS_FAILFAST.md` lands, because both touch `youtube-video-transcriptor/ytdlp_opts.py`.

## Why

YouTube judges the **type** of the requesting IP, not the proxy software. Datacenter IPs (our
Vultr VM) fail the bot check on every player client (measured in-pod 2026-07-08). Today the
transcriptor has exactly one egress, the Webshare residential pool (10 sticky IPs,
`YTDLP_PROXY_POOL_SIZE=10`).

Evidence from 2026-10-17 (pod `youtube-video-transcriptor-559b9f967-xwfgk`): the owner submitted 6
videos at once. All caption fetches failed with HTTP 429 or "Sign in to confirm you're not a bot".
Six concurrent jobs × 10 retries walked the same 10 IPs and flagged the pool. The audio downloads
still succeeded on retry and all 6 imported, so the pool is strained, not dead. One pool is a
single point of failure with a low ceiling for batches.

Goal: several egress options, tried in order, with per-option concurrency limits and cooldown
when one gets flagged, and room to add more options later without touching the retry loop.

## Egress options

| Option | IP trust (judgment) | Rotation | Safe concurrency (estimate) | Cost | Decision |
|---|---|---|---|---|---|
| Mobile LTE phone (CGNAT carrier IP) | highest | airplane toggle, or iProxy API | ~3–6 | ~$150–250 once + $25–35/mo | **add** (after the free test, P0) |
| Home broadband IP | high | none | ~1–2 | ~$0 (existing box + Tailscale) | **add** |
| Webshare residential pool | high, but shared and now flagged | sticky usernames `-1..-N` | ~5–10 | per GB (existing) | **keep** as fallback |
| No proxy (Vultr IP) | low | none | n/a | free | last resort only (fails today) |
| Tor | lowest (exit list is public) | `NEWNYM` | n/a | free | **rejected**: blocked or 403 almost every request in reports; Tor Project asks people not to bulk-download through it |
| Commercial VPN | low (datacenter ranges, known) | switch server | n/a | ~$5–12/mo | **rejected**: same problem as Vultr. Exception: a VPN "dedicated residential IP" add-on would be just another `static` entry if one ever proves residential (unverified) |

### Mobile LTE phone (recommended hardware, researched 2026-10-17)
- **Phone:** used Pixel 7a or 8a. Pixel 6a and later have "Limit to 80%". With it on and the phone
  plugged in, Google confirms the battery is bypassed at 80%, which prevents swelling from running
  on a charger 24/7. Samsung's "Pause USB Power Delivery" only works during games, so it doesn't
  help here. Prefer 7a/8a over 6a for thermals (judgment). Keep it cool, out of a case, on a 25W+ PD
  charger.
- **Proxy app:** Every Proxy (free, HTTP/SOCKS5, no root) reached over Tailscale. Upgrade to
  iProxy.online (~$6–10/mo per phone) if we need its rotation API (button/API/scheduler).
  **Unverified:** whether Every Proxy accepts connections arriving through the Tailscale app on
  Android. Its separate "Network Bridge" companion app hints at complications.
- **SIM:** Visible+ $35/mo (unlimited, no deprioritization) or Visible $25 (deprioritized). Mint's
  ~35 GB soft cap is too low: ~100 Whisper-fallback videos/day ≈ 120 GB/mo.
- **Risk:** most carrier terms forbid running a server or proxy. Low volume is unlikely to be
  noticed, but the line can be terminated. Keep Webshare as fallback.
- The phone itself is not the bottleneck: a TCP relay barely uses CPU, and 6 × ~35 MB is ~200 MB
  over LTE. The limits are per-IP tolerance at YouTube, data caps, and running 24/7.

### Home IP
A small always-on box at home (a Pi or old laptop) running tinyproxy or squid, bound to its
Tailscale interface only. One IP, no rotation. If it gets flagged, the household sees YouTube
CAPTCHAs. Upload speed matters for the ~32 MB `tv`-format fallback.

## Design

Keep it thin. To yt-dlp every option is a proxy URL. What differs is how you get the URL, whether
you can rotate it, how many jobs can share it, and how many retries are worth spending on it.

```python
class ProxyProvider:
    name: str
    max_concurrent: int              # per-provider semaphore
    attempts: int                    # tries before moving to the next provider
    def acquire(self, attempt) -> str: ...   # URL pinned for ONE whole attempt (extract + download)
    def rotate(self) -> bool: ...            # optional fresh IP (iProxy API); default no-op
    def report(self, outcome) -> None: ...   # ok | throttled | bot_check | error
```

`ProxyChain` (replaces `proxy_for_attempt` and drives `extract_with_bot_check_retry`):
- **Tries providers in order.** Each gets its `attempts` budget, then the chain moves on.
- **Cooldown.** A 429 or bot check puts that provider on cooldown for N minutes, and the chain skips
  it. This is the behavior that would have saved the 2026-10-17 batch.
- **Concurrency cap per provider**, so a batch can't pile onto the home IP.
- **IP pinning (existing invariant):** extraction and media download must use the same exit IP, or
  the IP-bound media URL returns 403. Never rotate mid-attempt.
- **Captions vs audio:** the captions path keeps its own small budget (from the hotfix). The chain
  takes the budget as a parameter instead of reading one global env.
- **State:** in memory, per pod. One transcriptor replica today. Revisit (Redis) only if it scales out.

Two provider types cover every option above:
- `static`: one URL, optional `rotate_url`. Covers mobile, home, any future single endpoint.
- `webshare`: sticky-pool usernames (current `-rotate` → `-<n>` logic).
Don't add a class per vendor until a third behavior actually shows up.

Config: one k8s Secret key, `YTDLP_PROXY_CHAIN` (JSON). It holds credentials, so it is created by
the human and never committed. Example shape (placeholders):

```json
[
  {"type": "static",   "name": "mobile",   "url": "http://100.x.x.x:8080", "attempts": 1, "max_concurrent": 4, "rotate_url": "https://<iproxy-rotate-link>"},
  {"type": "static",   "name": "home",     "url": "http://100.y.y.y:8888", "attempts": 1, "max_concurrent": 2},
  {"type": "webshare", "name": "webshare", "url": "http://<user>-rotate:<pass>@p.webshare.io:80", "pool_size": 10, "attempts": 4, "max_concurrent": 6}
]
```

Back-compat: if `YTDLP_PROXY_CHAIN` is unset, build a one-entry chain from `YTDLP_PROXY` and
`YTDLP_PROXY_POOL_SIZE`, so today's deploy works with no config change.

## Phases

| # | Phase | Repo | Done when |
|---|---|---|---|
| P0 | **Free feasibility test (owner).** Existing phone on cellular + Every Proxy + Tailscale. Laptop runs yt-dlp through it with several parallel extractions and downloads. | none | Go/no-go recorded here. No bot checks → buy hardware. Bot checks → drop mobile, reconsider. |
| P1 | **ProxyChain abstraction** (`static` + `webshare`, cooldown, per-provider semaphore, back-compat from `YTDLP_PROXY`). | youtube-video-transcriptor | Unit tests: ordering, cooldown skip, concurrency cap, pinning per attempt, back-compat. No new failures. Reviewer cleared. |
| P2 | **Cluster reachability.** Tailscale on the k3s VM (or a sidecar). Pod → `100.x` route verified. | rag-widget (k3s overlay) + host | From inside the transcriptor pod, `curl -x <tailnet proxy> https://www.youtube.com` returns 200. |
| P3 | **Hardware + chain config.** Phone and/or home box live. Human creates the `YTDLP_PROXY_CHAIN` secret. | none (ops) | Live: 6-video batch completes with no provider pinned in cooldown for more than one window. Captions succeed on the mobile/home IP. |
| P4 | **Rotation hook** (iProxy API) if P3 shows the single mobile IP getting flagged. | youtube-video-transcriptor | `rotate()` called on bot check. Live retry succeeds on a fresh IP. |

## Hard stops (as in CLAUDE.local.md)
- No proxy credentials, Tailscale auth keys or iProxy links in git, packets or logs. They go into a
  k8s Secret, created by the human.
- Installing Tailscale on the Vultr host and every deploy are owner-run (deploy checklist).
- Transcriptor work needs the owner's scope approval when it starts. It is outside T3.

## Open decisions (owner)
1. Do P0 now, or wait until T3 ships?
2. Mobile, home or both? (Recommendation: both, with the mobile phone first in the chain.)
3. Does T3 pricing assume `standard` is mostly captions? Until a better egress exists, every
   standard request costs Whisper.

## Sources (2026-10-17 research)
- Pixel 80% limit + bypass: https://www.androidauthority.com/google-confirms-pixel-bypass-charging-3508077/ ,
  https://www.androidcentral.com/phones/google-pixel/how-optimize-charging-google-pixel
- Samsung Pause USB PD (games only): https://www.samsung.com/uk/support/mobile-devices/what-is-the-pause-usb-power-delivery-feature
- Every Proxy: https://everyproxy.co.uk , https://everyproxy.co.uk/how-to-use-every-proxy/
- iProxy pricing: https://g2.com/products/iproxy-online/pricing , https://gologin.com/best-proxy-server-services/iproxy/
- Plans: https://www.reviews.org/mobile/mint-mobile-vs-visible-wireless-cell-phone-plans-review/ ,
  https://www.usmobile.com/blog/best-unlimited-data-plan/ , https://cablecanyon.com/best/prepaid-wireless
- YouTube proxy detection / Tor / VPN anecdotes: https://app.cyberyozh.com/blog/youtube-vpn-proxy-detected/ ,
  https://pypi.org/project/bgutil-ytdlp-pot-provider
