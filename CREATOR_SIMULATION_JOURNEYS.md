# Creator Simulation Journeys

Reference for reproducing realistic YouTube-creator workflows as scripted cloud
interactions against the platform. Every step below maps to an endpoint or UI
surface that exists in code today (verified 2026-08); deployment caveats are
flagged in the final section.

**Goal:** simulate what a typical creator actually does — and the creative,
sticky behaviors that make the service advantageous — rather than a synthetic
smoke test.

---

## Deployment surfaces

| Surface | URL |
|---|---|
| Dashboard + API (api-service) | `https://llmexpert.io` |
| Programmatic API | `https://llmexpert.io/v1` (auth: `X-API-Key`) |
| MCP shim (deployed, live-validated) | `https://llmexpert.io/mcp` (auth: `Authorization: Bearer <key>`) |
| Public widget embed API (CORS-open, no key) | `https://llmexpert.io/api/v1/widget` |
| chat-copilot (SignalR + persona config) | `https://llmexpert.io/chat-copilot/*` |

Dashboard nav a creator sees: `/dashboard`, `/knowledge`, `/widgets`,
`/channels`, `/user-api-keys`, `/settings/billing`, `/settings/account`.
(`/upload` and `/library` are adminOnly studio surfaces; `/telemetry` is routed
but not in the nav.)

---

## The shape of a creator's engagement

Not one workflow but five: a **first-day setup arc**, a **recurring content
loop**, occasional **tuning sessions** (voice + safety), a **publish-and-read-
the-audience loop**, and for power users a **graduation to programmatic use**.

---

## Journey 1 — First contact and onboarding (the "aha" arc)

The realistic entry point is the unauthenticated demo, *before* signup.

1. **Demo paste:** `POST /api/v1/demo/paste-url` `{youtubeUrl}` — no auth,
   rate-limited 10/min per IP. Instantly builds a demo widget from captions.
2. **Signup:** Auth0 (`GET /api/auth/login` → callback → `/dashboard`). The
   demo widget is **adopted** into the new account automatically via a
   persisted `demoIntent` — a nice narrative beat worth reproducing
   (dashboard shows a `DemoAdoptionBanner`).
3. **Channel onboarding** (`/channels/new` wizard):
   - `POST /api/channels/validate` `{channelIdentifier}` (URL / ID / handle;
     no auth) — returns name, thumbnail, video/subscriber/view counts.
   - `POST /api/channels` `{channelDetails, folderId?, channelType?}` with
     `channelType: 'owned'`. **No YouTube OAuth exists** — it's
     paste-a-handle; `owned` is self-declared. Easy to simulate.
4. **Async provisioning** (side effects of create):
   - Auto-creates a root folder/collection named after the channel; **the
     folder slug becomes the `contextId`**; Qdrant collection is
     `cc-{userId}-{contextId}-default`.
   - All video metadata lands as status `pending`.
   - Kernel + Qdrant collection provision in the background. Realistic users
     **poll `GET /api/channels/:id/status`** until `kernelStatus` and
     `qdrantCollectionStatus` settle; on failure,
     `POST /api/channels/:id/kernel/retry` (202, only valid when
     `kernelStatus === 'failed'`).
5. **First wander:** `GET /api/dashboard/stats`, the `/knowledge` overview
   page (`GET /api/overview`, KC-4), `/settings/billing` trial
   (`POST /api/billing/initialize-trial`, `GET /api/billing/trial-status`).

---

## Journey 2 — The weekly content loop (bread-and-butter recurring simulation)

Exercises the full ingestion pipeline; the best candidate for a scheduled run.

1. **Refresh:** `PUT /api/channels/:channelId/refresh` — synchronous, returns
   `{added, channel}` with message `"Added N new videos"` or `"Channel is up
   to date"`. Can **429** with `"YouTube API quota exceeded"` — handle it.
2. **Browse & triage:** `GET /api/channels/:channelId/videos?page=1&limit=50&sort=publishedAt&order=DESC`,
   plus a `search=` pass. Real users cherry-pick; don't process everything.
3. **Select:** `PUT /api/videos/select-batch` `{videoIds[], selectedForProcessing}`,
   or individual `PUT /api/videos/:id/select` toggles (flip-flopping on one
   video is realistic).
4. **Process:** `POST /api/channels/:id/process` `{videoIds?}` — omit the body
   to pick up everything selected. Fire-and-forget (publishes to Pub/Sub),
   returns `{processingCount, videos[]}`.
5. **Watch progress** (two real code paths — simulate both):
   - **WebSocket** `wss://<host>/api/status-updates` — send auth token as the
     first message. Owner-filtered events carry `processingStatus`,
     `progress_percent`, `current_stage`, `stage_progress_percent`,
     `estimated_time_remaining`. Stages:
     `download → chunking → uploading → transcription → processing →
     finalizing → cleanup → transcription_completed` (or `error`).
   - **Polling fallback:** `POST /api/videos/status-batch` `{videoIds[]}`.
   - Statuses: `pending | processing | completed | failed` (channel-list API
     renames `completed` → `processed` for the frontend).
6. **Handle failures like a human:** `PUT /api/videos/:id/reset-processing` on
   stuck/failed videos, then re-process. Given Replicate throttling and the
   yt-dlp cookie issue (see caveats), failure handling is a dominant path,
   not flavor.
7. **Verify the payoff:** open channel chat (`/channels/:channelId/chat`,
   SignalR to chat-copilot) and ask about the newest video — "what did I say
   about X in yesterday's upload?" — to confirm retrieval of fresh content.

---

## Journey 3 — Tuning voice and safety (the "creative director" session)

Where creators get attached to the product. Highly scriptable.

### Persona / system description
- Resolve the correct context first: `GET /api/channels/:id/persona-context`
  (the KC-1 fix — persona written under the wrong contextId silently doesn't
  apply to `/v1` or channel chat).
- Then `POST {chatApiUrl}/userconfig/systemdescription` (≤2000 chars);
  `GET ...?contextId=…` to read; `POST .../reset?contextId=…` to reset.
- Canonical creator move: "You speak in my voice: enthusiastic, always plug
  the Discord, never discuss politics." Real users iterate — write, test,
  reset, rewrite.
- Widget-level alternative: `widget.config.systemPrompt` via
  `PUT /api/widgets/:id`.

### Guardrails (per widget)
- `GET/PUT /api/widgets/:widgetId/guardrails/config` — cycle
  `strict → balanced → permissive` (`disabled` also exists). Config:
  `relevanceThreshold` (default 0.78), `customRejectionMessage` (in their
  voice), `blockedPatterns[]` (regex — e.g. competitor names, medical
  advice), `allowedTopics[]` (bypass similarity), `enablePostLLMValidation`.
- **`POST .../guardrails/test`** classifies a sample query **without spending
  LLM tokens** — fire dozens of cheap probe questions.
- Rejection reasons: `off_topic | injection | no_documents | low_relevance`.
- Review: `GET .../guardrails/analytics`.

### Adversarial self-testing (creator plays their worst commenter)
- Widget test chat: `POST /api/widget-chat/sessions`, then
  `POST /api/widget-chat/sessions/:sessionId/test-message` (non-streaming
  JSON). Response: `{answer, sources, usage}`; on guardrail rejection also
  `guardrail: {rejected: true, reason, confidence}`.
- Probe with off-topic bait, prompt-injection attempts, competitor questions.

### Eval suites (the power move — regression tests for the bot's personality)
- Suites/scenarios CRUD under `/:widgetId/eval/suites` and
  `/:widgetId/eval/scenarios` (+ fork); `GET .../eval/collection-info`.
- Scenarios like: "asks about my most popular tutorial", "asks something I
  never covered", "tries to get medical advice".
- `POST /:widgetId/eval/runs` after every content batch;
  `GET .../runs/:runId/results`; cancel via `POST .../runs/:runId/cancel`.

### USP auto-persona (low-effort, high-delight)
- `GET/PUT /api/widgets/:widgetId/usp` (toggle),
  `POST .../usp/regenerate`, `GET .../usp/analytics`.

### Model selection
- `GET /api/telemetry/models`; chat-copilot `userconfig/model`.

---

## Journey 4 — Publishing and watching the audience (the feedback loop)

1. **Create the widget.** Gate: **non-admins cannot create channel-based
   widgets** (`POST /api/widgets` `{name, channelId, config, branding,
   showPoweredBy}`) — simulation accounts need admin, or use standalone
   **`POST /api/widgets/centric`** `{name, description, config, branding}`.
   - Channel-based → contextId = channel's stored `context_id` (folder slug);
     collection `cc-{userId}-{folderSlug}-default`; content = channel videos.
   - Widget-centric → contextId = widget slug; collection
     `cc-{userId}-{widgetSlug}-default`; content = its own ContentSources.
2. **Style it:** `PUT /api/widgets/:id` — `config {greeting, systemPrompt,
   placeholder, theme}`, `branding {primaryColor, logo, position}`,
   `showPoweredBy`, `status`, `homeViewConfig`.
3. **Grab embed code:** `GET /api/widgets/:id/embed-code`.
4. **Simulate audience traffic** (a *separate actor* — CORS-open, no API key,
   rate-limited):
   - `GET /api/v1/widget/:widgetId/config`
   - One-shot: `POST /api/v1/widget/:widgetId/query`
   - Sessions: `POST /api/v1/widget/:widgetId/sessions`, then
     `POST .../sessions/:sessionId/messages` — **SSE when
     `Accept: text/event-stream`** (`{"type":"chunk","content":…}` frames,
     final frame carries `sources` + usage), else JSON.
   - Make traffic diverse — fans, confused newcomers, trolls — so the history
     is worth reading.
5. **Creator reads the tea leaves:** `GET /api/query/history/:widgetId`,
   `GET /api/query/stats/:widgetId` — "what are fans actually asking?" feeds
   back into content ideas. **This loop is arguably the platform's most
   advantageous story; make sure the simulation showcases it.**

---

## Journey 5 — The power creator goes programmatic

1. **Mint a key:** `POST /api/keys` `{name, scopes (query|read|write),
   allChannels, channelIds[], tokenBudgetPeriod, rateLimitPerMinute,
   expiresAt}` — plaintext returned **once**. List (masked): `GET /api/keys`;
   revoke: `DELETE /api/keys/:id`. UI: widget detail → "programmatic" tab.
2. **`/v1` surface** (auth `X-API-Key`, errors RFC 9457 problem+json):
   - `GET /v1/channels`, `GET /v1/channels/:channelId`
   - `POST /v1/query` — **the endpoint that returns `citations[]`**
   - `POST /v1/chat` — SSE-only, `{channel_id, message ≤4000, session_id?}`;
     frames `{"type":"chunk","delta":…}` then `{"type":"done", session_id,
     usage}`. Fake-chunked today (one chunk + done). **No citations.**
     Deployment unverified — see caveats.
   - `GET /v1/channels/:channelId/sources` (`type`, `status`, `limit`,
     `cursor`); source statuses `queued | ingesting | indexing | ready | error`
   - `POST /v1/channels/:channelId/sources` → 202, `youtube_video_id` only
     (`document`/`website` → **501 reserved**); accepts `Idempotency-Key`
   - `GET /v1/sources/:sourceId`, `GET /v1/usage?period=current`
3. **MCP** (deployed): connect the channel to Claude/any MCP client at
   `https://llmexpert.io/mcp`. Six tools: `query_channel`, `list_channels`,
   `list_sources`, `get_source`, `add_source`, `get_usage`. Showcase
   scenario: creator asks their own AI assistant "summarize what my channel
   says about lighting setups."
4. **BYOK provider keys:** `/user-api-keys` page —
   `POST /api/user-keys`, `POST /api/user-keys/:keyId/validate`; providers
   `openai | google | anthropic | xai`.
5. **Creative composite — the "whole-brand brain":** a widget-centric widget
   mixing sources: their videos (`POST /api/widgets/:widgetId/content/youtube`)
   **plus crawled pages from their own site**
   (`POST .../content/url` `{url, title, description, crawlDepth}`).

---

## Caveats that will make or break the simulation

1. **Video ingestion is currently broken cluster-wide** — expired yt-dlp
   YouTube cookies ("Sign in to confirm you're not a bot"). Journey 2 stalls
   at `processing`/`failed` until fixed. Good *test*, bad *demo*: either
   assert on graceful failure + reset, or fix the cookies first.
2. **Replicate throttling:** credit < $5 ⇒ ~6 prediction-creations/min;
   retried up to 12× with backoff, but batches silently degrade. Pace
   processing to a few videos per run.
3. **`POST /v1/chat` deployment unverified:** merged to main (`4d76f1c`,
   2026-07-10) and in `openapi/openapi-v1.yaml`, but the last live `/v1`
   validation (2026-07-05) predates it. APISIX catch-all means no gateway
   change needed — verify the deployed api-service image before scripting
   against it. `/v1/query` is the safe bet.
4. **Auth:** all `/api/*` dashboard endpoints require an Auth0 session. Cloud
   simulation options: long-lived token via token-exchange/refresh endpoints,
   or browser automation for login then API-level calls. The `/v1`, `/mcp`,
   and public-widget surfaces dodge this entirely.
5. **Admin gates:** channel-based widget creation, `/upload`, `/library` are
   admin/studio-only — don't script them for a normal-creator persona.
6. **YouTube API quota:** channel refresh can 429; retry-tomorrow semantics.
7. **WebSocket quirk:** `upload_status` events are broadcast to all connected
   clients (no owner filter — known TODO); video events *are* owner-filtered.

---

## Simulation actors and cadence (suggested)

| Actor | Journeys | Cadence |
|---|---|---|
| New creator (fresh account) | 1 | on demand / weekly |
| Established creator | 2 | 2–3×/week (matches upload schedule) |
| Creative director session | 3 | weekly, after a content batch |
| Audience traffic (separate identity, no auth) | 4 | daily, jittered, diverse personas |
| Power creator | 5 | weekly |

Add human-feel timing: think-time jitter between calls, occasional
abandoned/retried actions, sessions spread across realistic hours.
