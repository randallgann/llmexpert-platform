# Transcription API: what a minute costs us vs what we charge (lead, 2026-10-19)

Owner ask: "analyze the actual amount we are paying for these requests and come up with a reasonable translation to our pricing."
Numbers below come from the live config, today's ledger, Replicate's model pages (fetched 2026-10-19) and third-party OpenAI price
tables (OpenAI's own page returned 403; verify there before changing anything). Rate card lives in
`rag-widget/src/services/pricing/pricingService.ts:48-50` (constants, no env override) and `openapi/openapi-v1.yaml:69-80`.

## 1. What we charge today

| item | price | rule |
|---|---|---|
| standard transcription | $0.10 / billed minute | `max(1, ceil(seconds/60))` per video (`pricingService.ts:93`) |
| whisper quality | $0.25 / billed minute | same |
| collection query | $0.05 flat | no token multiplier |
| wallet | $0.316 per 1k tokens | `costGovernance.ts:36`; $0.10 = 317 tokens |

## 2. What a minute actually costs us (standard quality, as deployed)

**Every live transcript is Whisper on Replicate.** `transcript_cache` holds 35 completed transcripts, 126 minutes, all `source = whisper`.
Captions-first (`captions.py`) exists but never succeeds from the datacenter IP (issue #3, parked), so "standard" pays for GPU time
today. The worker splits audio into 300-second chunks (`transcribe-whisper-replicate.py:30`) and runs
`vaibhavs10/incredibly-fast-whisper` (L40S) per chunk, `openai/whisper` (T4) as fallback.

| cost component | source | per standard minute |
|---|---|---|
| Replicate incredibly-fast-whisper | ~$0.0043 per run, "typically within 5 s" (model page); one run per 5-min chunk | ~$0.0009 (long video); ~$0.0043 per short video (one run regardless of length) |
| Replicate openai/whisper fallback | ~$0.0017 per run, T4, ~8 s | ~$0.0004 |
| YouTube download (yt-dlp) | no proxy today | $0 (a residential proxy pool later: ~$1–5 per GB, roughly $0.001–0.005/min of audio) |
| GCS audio chunk staging | deleted after the job | ≈ $0 |
| embeddings (ada-002 per appsettings default, ~210 tokens per spoken minute at $0.10/M) | | ≈ $0.00002 |
| infra (one $40/mo VM, Postgres, Qdrant) | memory `k3s-single-node-deploy` | ≈ $0 per minute at any real volume |
| **total** | | **≈ $0.001–0.005 per minute** |

**Markup today: 20× to 100× on transcription.** The 1-minute minimum compounds it on short clips: the agent's 28-minute job was 18
videos totalling ~18 real minutes (9–121 s each), billed 28 minutes ($2.80) for roughly $0.08 of Replicate time (18 runs × $0.0043).

**Query.** Ledger: the last 30 days' charged queries average ~3,300 tokens per call (max 5,889), nearly all prompt (retrieved
context). At gpt-4o list ($2.50/M in, $10/M out; appsettings default `gpt-4o`, live override not verified): ~$0.008 prompt + ~$0.002
answer ≈ **$0.01 per query**, charged **$0.05** (5×). Retrieval embedding of the question is negligible.

**Market reference (speech-to-text only):** OpenAI whisper-1 $0.006/min, gpt-4o-mini-transcribe $0.003/min; the hosted STT vendors
sit at $0.0025–0.0065/min. We bundle more than STT (collection, retrieval, cited Q&A), but $0.10/min is 15–40× the STT market.

## 3. A reasonable translation (proposal, owner decides)

Target: cover cost with margin for failed/retried runs, the proxy pool when it lands, and the LLM, while being within sight of market.

| item | today | proposed | margin over cost |
|---|---|---|---|
| standard transcription | $0.10 / min | **$0.02 / min** | ~4–20× (still ≥ 3× the STT market, justified by retrieval + Q&A) |
| whisper quality | $0.25 / min | **$0.04 / min** | same model today; keep a 2× premium only if it maps to a slower/better model, else drop the tier |
| per-video minimum | 1 minute | **keep 1 minute** (owner decision 2026-10-19) — or bill in 15-second units with a 15-second minimum if short-clip channels become the norm; the pineywoods channel is almost all sub-2-minute videos |
| cache hit (already transcribed) | full price | full price (owner decision 2026-10-19) |
| collection query | $0.05 | **$0.02** (≈ 2× cost; note the retrieved-context prompt dominates and grows with chunk count) |
| wallet rate | $0.316 / 1k tokens | unchanged (it is a display unit) |

Effect on the agent's real runs today: the 18-video job goes from $2.80 to $0.56 (or $0.36 with 15-second billing); a 400-minute
channel from $40 to $8; a query from $0.05 to $0.02.

## 4. What must change to apply it

1. `pricingService.ts:48-50` constants (and the three example prices in `openapi/openapi-v1.yaml:69-71`, `/quote` examples).
2. Tests that pin the rate card (`pricingService` unit tests, `v1Api` quote fixtures, mcp-shim `quote` snapshots).
3. The MCP Registry listing text and the agent prompt handed to pineywoodsweb (price lines).
4. Nothing in billing mechanics: micros, minimum rule, idempotency and 402 pre-gate are price-independent.

## 5. Not verified

- Replicate's actual invoiced spend (owner's dashboard is authoritative; per-run figures are the model pages' "approximately").
- The live chat-copilot completion/embedding model (appsettings default assumed; the k8s override, if any, is in a Secret the lead
  does not read).
- OpenAI list prices (third-party tables; OpenAI's page refused the fetch).
