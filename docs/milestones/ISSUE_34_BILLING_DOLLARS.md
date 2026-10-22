# Issue #34: Billing: one prepaid dollar balance everywhere

GitHub: https://github.com/randallgann/llmexpert-platform/issues/34

The owner asked (2026-10-21): "we have them purchasing tokens right from the billing page and that is what they are using correct?
tokens but the mcp is showing dollars right? and how is the api charging, it is reducing the token budget right? we need to make
this more clear across all our surfaces".

## §0 Lead brief

### Owner decisions (in chat, 2026-10-21; implement from these, don't re-plan them)

- **D1** "lets do dollars as the only customer facing unit". Tokens disappear from everything a customer sees: the dashboard,
  Billing page, API responses, MCP, errors and docs.
- **D2** "prepaid top ups in the amounts you suggested". These are one-time Stripe Checkout payments of **$10, $25 and $100**, and
  they replace the monthly subscriptions. The balance never expires.
- **D3** "dashboard imports should be charged the same". Dashboard channel ingest pays the same per-minute rate as the /v1 API
  ($0.01 standard, $0.03 whisper, 1-minute minimum per video). The planner checks whether `/v1/channels/{id}/sources` (MCP
  `add_source`, uncharged today) falls under D3 too, and rules.
- **D4** "new accounts should start with 5 dollars". This replaces the 10,000 trial tokens.
- **D5** "lets make it a flat .02 per message for everything". This is the dashboard channel chat and Test Chat, the same as
  /v1/query and /v1/chat.
  - The owner was told the risks first: premium "High Cost" models and long conversations can cost us more than $0.02 per
    message. The owner chose the flat price anyway.
  - The planner still measures them and reports what it finds. Don't change D5.

### Facts (lead's explore, at rag-widget `origin/main` 4bcc50e; live DB read-only on 2026-10-21)

- **Billing page** (`src/views/settings/billing.tsx`):
  - It lists the `subscription_plans` rows. Live: Starter $29/50K, Creator $49/250K, Pro $79/250K, Studio $149/500K, Business
    $199/1M, all active. Creator and Studio have no `stripe_price_id`.
  - Checkout is `mode: 'subscription'` (`stripeService.ts:76`). The `payment_intent.succeeded → addTokens` handler is dead code
    (`webhookController.ts:162-183`).
  - **Live: 7 users, 0 with a Stripe subscription.** No paying customer has to be migrated.
- **Wallet:**
  - `users.token_balance` and `users.trial_tokens_remaining` hold whole tokens; history is in `TokenTransaction`.
  - `USD_PER_1K_TOKENS = 0.316` (`costGovernance.ts:34-36`). Dollars → tokens rounds up and tokens → dollars rounds down
    (`:63-83`).
  - A new subscription or renewal **sets** the balance to the plan amount (`webhookController.ts:339-344, 541-545`), so leftovers
    are lost.
- **Debits today:**
  - /v1 ingest: `debitUsd`.
  - /v1 query and chat, and collection query: `chargeFlatFee` $0.02.
  - Dashboard chat: an estimate, then the real LLM tokens (`billingController.ts:380-405`).
  - Not charged: dashboard ingest; `/v1/channels/{id}/sources`; embedded widget chat (`publicWidgetController.ts:270-278`, usage log
    only).
  - x402 USDC is credited as tokens to a stand-in user, then debited (`x402PaidRequest.ts:383`).
- **Display today:**
  - Tokens: the dashboard badge (`token-balance.tsx`), the Billing page, the /v1 402 detail ("costs N tokens…", titled "Spend cap
    exceeded" even for an empty wallet; `costGovernance.ts:223`), dashboard chat 402 "Insufficient tokens", and `/v1/usage`
    `wallet_tokens_remaining`.
  - $: quote `price_usd`/`wallet_usd`, query `fee_usd`, MCP tool text.
  - openapi calls tokens "the billing unit".
- **Other:** each widget key's `tokenLimitDaily` is never enforced, and `consumeTokensWithMultiplier` has no production caller.
  rag-widget/CLAUDE.md's billing note is stale.

### Scope for the planner (phase it; probably 2–3 phases, each its own review and deploy)

- **Storage:**
  - Option 1: keep the token column internally at the fixed 0.316 rate, as a display-only change.
  - Option 2: move to an integer **USD micros** balance, with a migration converting existing balances (rate 0.316) and the
    ledger.
  - The planner recommends one with reasons. Migrations are numbered, idempotent and mirrored in init.sql. A backfill of real
    data is a hard stop until the owner says so.
- **Purchases:**
  - Stripe Checkout `mode: 'payment'` for $10/$25/$100.
  - Prefer inline `price_data` so no new Stripe products are needed; if Stripe objects must be created, that is the owner's
    action.
  - Credit on `checkout.session.completed`, idempotent by session id.
  - Retire the subscription UI. Keep the tables; deactivate the plans (data change, owner-gated) or hide them in code.
- **Charges:**
  - D3: the dashboard ingest path goes through the same pricing and debit as /v1 ingest, with a quote and sufficient-funds check
    before start. The owner must see the price before confirming in the UI.
  - D5: dashboard chat becomes `chargeFlatFee` $0.02.
  - Embedded widget end-user chat stays **free during early access**, as the landing page promises. D5's "everything" was said
    about the chat-pricing question. The lead confirms this reading with the owner; don't charge widget chat without it.
- **Signup:** new users get a $5 credit (D4). Decide whether existing trial balances convert at 0.316 or are left as they are.
- **Display (D1):**
  - Dashboard badge "Balance $X.XX".
  - Billing page: balance, top-up buttons, and a ledger in $.
  - `/v1/usage` adds `wallet_usd` and deprecates the token fields with a sunset note. Don't break clients abruptly.
  - The 402 says "Insufficient balance: this costs $X, your balance is $Y", with the title fixed.
  - MCP text, openapi-v1.yaml (the lead edits the openapi on close), rag-widget/CLAUDE.md billing note.
- **x402:** the behaviour is unchanged; it reports in $.

### Hard stops

As in culture. In particular:
- No live Stripe purchase without the owner. Test mode only, with Stripe's test keys and cards, on local hosts.
- Never read the Stripe secrets.
- No migration or backfill on the real DB without the owner's word.
- No deploy or push.

### Done when (per phase, as the planner defines)

- Code and tests green on the standard bar.
- Migrations validated in a throwaway Postgres in both orders.
- Screenshots of the dashboard badge, the Billing page and a 402 for the owner before deploy.

## §0b Owner decision D6 (lead, 2026-10-21)

Asked whether visitors' embedded-widget chats stay free, the owner said: "widget chats should also cost the creator". Embedded
widget end-user chat debits the **widget owner's** balance a flat **$0.02 per message** (D5's price). This replaces §0's "stays
free" line.

**Consequences for the plan (planner proposes, lead takes them to the owner):**
1. **Empty balance.** What a visitor sees when the creator's balance can't cover a message: a polite "this assistant is
   unavailable right now" in the widget, never a billing error. The creator gets a dashboard notice and, if one exists, an email.
   Consider a low-balance warning threshold.
2. **Abuse.** A public widget lets anyone spend the creator's money.
   - Inventory the existing per-widget/IP rate limits and the unenforced `tokenLimitDaily`.
   - Propose a per-widget daily spend cap in $ that the creator can set, enforced before the charge.
3. **Landing copy.** The landing page says the widget is "free during early access" (the owner confirmed that earlier today; D6
   changes it). This is a separate change in electric-landing-page-template, shipped with or before the phase that turns widget
   charging on. The lead routes it.
4. **Demo widgets.** The landing page's four sample-channel demos (`demo-*` widget IDs) must not drain a real account. The
   planner finds which account owns them and proposes an exemption or a house account.

## §1 Planner (read-only at rag-widget `origin/main` 4bcc50e, 2026-10-21; acked by the lead 23:20Z: storage USD micros, P1–P3, add_source charged)

The facts come from four read-only sweeps of the code (wallet, Stripe, charge paths, widget). Line numbers are at 4bcc50e. I did
not read the live DB.

### 1.1 Facts that change the brief

1. **Only /v1 money is in USD today.** The /v1 ingest price, the flat fees, x402 (USDC atomic units = micros),
   `ingest_jobs.*_usd_micros` and `collection_query_events.fee_usd_micros` are micros, converted to tokens at the debit. Dashboard chat, the
   subscription grants and renewals, the dead `addTokens` path and the 10,000-token trial are native tokens.
2. **Conversion costs the customer money.** $0.02 = 20,000 micros becomes `ceil(20000/316)` = 64 tokens, which is **$0.020224 actually debited
   (+1.1%)**. `/v1/usage` rounds it back to "$0.020", and the quote's `wallet_usd` floors, so it reads low.
3. **`payment_required` is the real spend gate.** It is set when a balance goes into debt (`tokenTrackingService.ts:865-879`) and
   checked in about 8 places (`:100,:225,:420`, `costGovernance.ts:156,210`, `ingestJobService.ts:512`, `v1UsageController.ts:80-96`).
   **Only the subscription webhooks clear it.** A top-up must clear it, or a paying user stays blocked.
4. **The Stripe webhook has no idempotency.** No event id is stored. The `creditUsd` pattern (lock the row, check for an existing ledger row,
   then increment, at `tokenTrackingService.ts:523-557`) is the one to copy. The subscription "upgrade" does an unlocked read-modify-write
   (`webhookController.ts:455`).
5. **Retiring subscriptions removes the only paid route to switching product surface.** Buying Creator or Studio sets
   `users.product_surface` (`webhookController.ts:274-286, 445`; `App.tsx:254`, post-login `?intent=checkout&plan=creator|studio`).
   No plan gates widgets or channels (`widgetsIncluded` is display-only). → owner question Q2.
6. **Dashboard ingest is uncharged and unquoted.**
   - `POST /api/channels/:id/process` (`videoController.ts:337`, also `videoRoutes.ts:34`) queues straight to Pub/Sub.
   - It does not filter by status, so completed videos can be re-queued.
   - `videos.duration_seconds` is set from YouTube, except on the fallback "Video details pending" rows
     (`channelService.ts:171-198`), which price at the 1-minute minimum.
   - **Media uploads are uncharged too, and their duration is unknown before processing** (`uploadService.ts:124-158`).
     → owner question Q3.
7. **`add_source` triggers paid work.** `POST /v1/channels/{id}/sources` (`v1WriteController.ts:162` →
   `v1IngestionService.addVideoSource` :27) fetches the YouTube duration (:71) and queues the same pipeline (:83), with no debit.
8. **Dashboard chat billing is client-driven.**
   - The browser pre-charges an estimate (`/api/billing/process-chat-message`, `billingController.ts:350-405`).
   - It then reports usage for reconciliation (`/api/chat/usage` → `chatMessageController.ts:337`). Test Chat reconciles on the server
     (`widgetChatController.ts:44`).
   - The model multiplier is never applied (`consumeTokensWithMultiplier` has no callers).
   - D5 removes all of this.
9. **Widget (D6):**
   - The per-day limit `token_limit_daily` is on **api_keys** (`init.sql:121`), not widgets, and is never enforced
     (`usageTracker.checkTokenLimit` has no callers).
   - Abuse controls today:
     - an express limiter of 100/min per widget key (10/min per IP when keyless), probably in-memory per pod;
     - ingress at 20 rps / 300 rpm per IP;
     - `allowedDomains`, which allows any origin when empty;
     - a 2,000-character message cap.
   - **What a visitor sees on an error:** the vanilla embed shows *nothing* (`widget-vanilla/src/widget.ts:220-224`; `showError` is never
     called), and the React widget shows the raw text "Failed to send message: 402". Neither handles 402.
   - The SSE path sends `done` at `publicWidgetController.ts:548`, before the usage is recorded (:595).
10. **Demo widgets:**
    - The `seed-demo-channels.ts` demos are `is_demo=true`, owned by the demo account `00000000-…-0001`
      (`DEMO_ACCOUNT_ID`, migration 010). They run keyless, are capped at 5 messages a session and 10/min per IP, and skip the origin check.
    - The landing page's `demo-*` ids are **fallbacks** (`demo-modal.tsx:20-55`), behind `NEXT_PUBLIC_DEMO_WIDGET_*`.
      `widgets.id` is a UUID, so a fallback id cannot resolve.
    - An existing bug: demo usage is never logged. `apiKeyId` falls back to `widget.userId` or `'demo'`, which breaks the FK, and the
      error is swallowed (`publicWidgetController.ts:449,596,673`). Out of scope; noted for a follow-up.
11. **There is no outbound email sender in `src`** (searched for nodemailer, sendgrid and sendEmail). The creator notice is a
    dashboard banner only, unless the owner wants email built.

### 1.2 Storage recommendation: **Option 2, USD micros** (one balance, one ledger amount)

**Why:**
- After D2–D6, *every* price is in dollars: the top-ups, the $5 credit, ingest per minute, and $0.02 per message for chat, queries
  and widgets.
- Option 1 keeps a conversion whose only effect is the +1.1% rounding overcharge and the low-reading `wallet_usd`, both of which
  show in a dollar UI.
- Option 2 makes the debits, the x402 credit, the ingest refunds and `remaining_usd` exact, with nothing to round.
- Option 1 is a display-only change, but it still needs a **new token-denominated top-up path**: $10 = 31,646 tokens = $10.000136
  displayed back. And it leaves every future price change converting twice.
- With 7 users and 0 subscribers, the migration risk is at its lowest now.

**Shape** (migration `020_wallet_usd_micros.sql`, idempotent, mirrored into `init.sql`, with a `.down.sql`):
- **`users.balance_usd_micros BIGINT NOT NULL DEFAULT 0 CHECK (>= 0)`.**
  - The backfill is `(token_balance + trial_tokens_remaining) * 316`, which is exact. The trial merges into the one balance;
    nobody loses value.
  - `BIGINT` because `INTEGER` micros cap at $2,147.
  - Q1 asks whether existing users are topped up to $5.
- **`token_transactions` gains `amount_usd_micros BIGINT`,** with old rows backfilled as `tokens * 316` and `tokens` made nullable for
  new rows.
  - New types: `signup_credit`, `topup`, `chat_fee`, `widget_fee`, `balance_conversion` (one row per user, recording the
    backfill).
  - It also gains `widget_id UUID NULL` (D6 cap) and `stripe_checkout_session_id VARCHAR UNIQUE` (top-up idempotency).
  - The table name stays.
- **`programmatic_api_keys` gains `budget_usd_micros_period BIGINT`,** backfilled as `token_budget_period * 316`.
  - Redis moves to a **new namespace** `v1:spendusd:<keyId>:<YYYYMM>` in micros, seeded from the ledger's `amount_usd_micros`.
    Old keys expire (TTL 900 s).
  - The key UI shows the cap in $.
- **`widgets` gains `daily_cap_usd_micros BIGINT NULL`** (D6). NULL means the default from Q4.
- The old token columns stay **unread**. Dropping them is a later issue, not #34.
- `USD_PER_1K_TOKENS` survives only in the migration and in the deprecated `/v1/usage` token fields (§1.4).

**Real-data gate:** applying 020 is a backfill of live balances, so it needs the owner's word at deploy (hard stop).
- **Rollout race:** an old pod still running after the init container's backfill would debit `token_balance` and be lost.
  api-service runs 1 replica (HPA 1–5).
- The lead's deploy step is: scale api-service to 0 → migrate → roll out. Or, if the lead prefers, a post-deploy
  read-only check that `balance_usd_micros` equals the expected value for each of the 7 users.
- Validate in a throwaway Postgres in both orders. Include a fixture user with a trial balance, a token balance and a debt
  (`payment_required`).

### 1.3 Phases (each its own review and deploy)

**P1, Dollars (storage, display, D4, D5).** rag-widget plus mcp-shim, on branch `feat/issue34-p1-dollars`.
- **Migration 020** (§1.2). All ledger writers go native micros:
  - `debitUsd` and `creditUsd` store micros, with no conversion;
  - `refundIngest` refunds exact micros;
  - the trial-first ordering is gone (one balance);
  - `payment_required` is set as today and cleared by any credit that leaves the balance > 0 (shared helper).
- **D4:** new users get `signup_credit` of 5,000,000 micros in the user-create path (`userService.ts:25`, which today relies on the DB default).
  - x402 payers get nothing (`payerIdentity.ts:62-71`).
  - `initializeTrial` is retired; the endpoint stays and returns the balance. Demo-account adoption doesn't grant twice.
- **D5:** channel chat and Test Chat charge **$0.02 per assistant answer, server-side.**
  - The browser estimate, `/api/billing/process-chat-message` and the reconcile debit are removed. Token usage is still recorded
    for analytics, unpriced.
  - The pre-flight check is balance ≥ $0.02, or a 402 with the D1 copy.
  - The charge goes where the server knows the answer finished:
    - Test Chat at `widgetChatController.ts` ~:915;
    - channel chat at the existing `/api/chat/usage` report, keyed by **message id**, idempotent;
    - never on the browser's estimate.
  - If the builder finds no server-side "answer finished" point for channel chat, that is a ruling question; don't improvise.
  - A guardrail (off-topic) rejection is free.
- **D1 display:**
  - The badge (`token-balance.tsx`) reads "Balance $X.XX". Rounding for display is `floor` to the cent, so the dashboard never
    shows more than the user has.
  - Billing page: the balance, and the ledger in $ with the new types labelled. The subscription UI is hidden in P1 only if
    P2 deploys with it; otherwise P2 does it.
  - `account.tsx`, `trial-status.tsx` (it becomes a balance notice), dashboard, `chat.tsx`, `WidgetChatInterface.tsx`,
    `useTokenTracking.ts`: no token counts shown to the customer.
- **/v1:**
  - **402:** a new `problems.insufficientBalance` titled **"Insufficient balance"**, with detail "This costs $X.XX; your balance is
    $Y.YY." plus `price_usd`/`balance_usd`. "Spend cap exceeded" is used only for a real per-key cap, in $. Errors
    from `costGovernance.ts:160-234` are rewritten.
  - **`/v1/usage`:** adds `wallet_usd`, plus `consumed_usd` for the period, both exact.
    `wallet_tokens_remaining`/`tokens_consumed`/`tokens_remaining` stay, computed as `floor(micros/316)`. The response gets
    `Deprecation: true` and `Sunset: <date>` headers (the lead picks the date; I suggest 90 days) and a doc note.
  - The quote's `wallet_usd` is exact.
- **mcp-shim:**
  - Remove "tokens" from the `get_usage` text (`tools.ts:233`).
  - `mcpServer.ts:53-54` also lists `query_channel` as charged.
  - The README price table.
  - No tool schema changes beyond descriptions.
- **Docs:** rag-widget `CLAUDE.md` gets a "Billing" section: one prepaid USD-micros balance, the ledger types, the debt flag.
  The lead edits openapi on close: `wallet_usd`, the 402 schema, and the "billing unit" wording.
- **Subscriptions in P1:** the webhooks still work, crediting `tokensIncluded * 316` micros as an *add*, not a set, so nothing is
  overwritten. They become dead once P2 hides checkout.
- **Tests:**
  - migration 020 both orders (the validate script, like 018);
  - debit/credit/refund in micros, including the exact $0.02 = 20,000 micros;
  - D4 signup credit once;
  - D5 charge once per answer (idempotent on message id), no charge on a guardrail rejection, 402 on an empty balance;
  - the 402 title and copy;
  - `/v1/usage` new and deprecated fields;
  - `payment_required` cleared by credit;
  - the existing token-pinned suites (about 14 files, §1.1 sweep) updated, never deleted.
- **Screenshots** for the owner: the badge, the Billing page (balance and ledger), a /v1 402 body and a dashboard chat 402.

**P2, Top-ups (D2).** rag-widget, on branch `feat/issue34-p2-topups` off P1. Stripe **test mode only**, local.
- **Checkout:** `POST /api/billing/topup {tier: 10|25|100}`. The **server** maps the tier to the amount (the client never sends an
  amount).
  - It creates a Checkout session with `mode:'payment'`, `payment_method_types:['card']` and inline
    `price_data {currency:'usd', unit_amount, product_data.name:'LLMExpert balance top-up'}`.
  - Metadata: `user_id`, `tier`, `amount_usd_micros`. Success and cancel go to `/settings/billing`.
  - No new Stripe objects, so no owner action in Stripe.
  - The existing customer creation (`stripeService.ts:60-72`) is reused.
- **Credit:** on `checkout.session.completed` with `mode==='payment' && payment_status==='paid'`, in one transaction:
  1. lock the user row;
  2. if a ledger row with that `stripe_checkout_session_id` exists, return 200 (idempotent across Stripe retries);
  3. otherwise credit `amount_total * 10_000` micros. Stripe cents → micros; use **Stripe's `amount_total`**, and log a mismatch with
     the metadata.
  4. write a `topup` row and clear `payment_required`.

  Card-only means there is no async payment to handle. The existing `checkout.session.completed` product-surface logic runs only
  for `mode==='subscription'`.
- **Retire subscriptions:**
  - Hide the plan grid, the "Subscribe" buttons, the current-subscription card and the usage bar on the Billing page.
  - The Portal stays only if the owner wants receipts (Stripe Checkout emails receipts anyway); I propose removing it.
  - `getAllowedPriceIdsFromDb` returns none, so `create-checkout-session` answers 410 Gone with a pointer to top-ups.
  - Subscription webhooks stay, inert-safe, for any stray event.
  - **Plans are not deactivated in the DB** (that is a data change); code hides them.
  - The `App.tsx` post-login `intent=checkout&plan=…` flow follows Q2.
  - The `payment_intent.succeeded → addTokens` dead handler is deleted.
- **Billing page:** the balance, three top-up buttons ($10/$25/$100), "Balance never expires", and the ledger. The return URL
  polls the balance until the top-up appears (max ~10 s, then "Your payment is processing").
- **Tests:**
  - tier mapping, and amount injection refused;
  - session params (`mode`, `price_data`, metadata);
  - webhook: credits once on a duplicate event; unpaid session ignored; subscription-mode session unchanged; amount from
    `amount_total`; clears `payment_required`;
  - 410 on the old checkout.
- **Local test-mode proof by the builder:** `stripe listen` forwarding to the local webhook, with the owner's *test* keys already in
  their local env. **The seats never read them.** If the test keys are not available to the builder's run, the lead asks the owner
  to run that one proof. Card 4242…, one $10 top-up, a screenshot of the ledger row.

**P3, Charge everything (D3, D6).** rag-widget, on branch `feat/issue34-p3-charging` off P2, plus a landing copy change in
electric-landing-page-template (§1.5).
- **D3, dashboard ingest:**
  - A new `POST /api/channels/:id/quote {videoIds}` reuses `pricingService.priceIngest`, with quality `standard` (what the
    dashboard runs, `environment.ts:160`) and the cached `duration_seconds`. It returns `price_usd`, per-video lines,
    `balance_usd` and `sufficient_funds`.
  - `process` takes the quote id (or re-prices and checks equality). It **debits before queueing**, in one transaction with an
    `IngestJob` that references the existing video rows (new `ingestJobService` entry point; **no new video rows**). Refunds
    reuse `onVideoTerminal`/`refundIngest`.
  - The server refuses already-`completed` and in-flight videos (today it doesn't filter), so a mis-click can't pay twice.
  - Reprocessing a failed video is charged again, the same as /v1. A transcript-cache hit is charged the same, as /v1 does.
  - **UI:** the Process button opens a confirm dialog: "Process N videos (M min) for $X.XX. Balance $Y.YY." With insufficient
    funds, a "Top up" link instead of Confirm.
- **`add_source` ruling: yes, D3 covers it.** It is a channel ingest that runs paid transcription.
  - It quotes and debits like `/v1/collections/{id}/sources`, using the same `ingestJobService` path keyed by the API key's user.
  - A 402 with the D1 copy when funds are short.
  - mcp-shim `add_source` text gains the price line, `payable: false` stays (keyed only, no x402), and the README row gets a price.
  - **This changes a public API's behaviour:** the lead's openapi note and a changelog line.
- **Uploads:** per Q3. Documents (pdf/docx/txt) stay free under any answer; there is no transcription.
- **D6, widget charging:** the public widget path (`publicWidgetController.ts`, both `queryWidget` and `sendWidgetMessage`) debits
  **the widget owner** $0.02 per delivered answer.
  - The `widget_fee` row carries `widget_id`.
  - JSON path: the debit goes before `res.json`. SSE path: it goes at the usage record after `done`.
  - It is idempotent by assistant message id. A failed debit is logged and does not error the visitor, the same as `chargeFlatFee`.
  - **The pre-flight runs before the guardrail** (around :388, so it covers the embedding cost). Proceed only if:
    - the owner's balance ≥ $0.02;
    - and today's (UTC) `widget_fee` total for this widget + $0.02 ≤ the widget's daily cap.
  - Otherwise answer **HTTP 402** with `{code:'assistant_unavailable', message:'This assistant is unavailable right now.'}` and no
    billing text.
  - A guardrail rejection is free.
  - **Demo widgets are exempt:** `widget.isDemo === true` or owner `DEMO_ACCOUNT_ID` means no pre-flight and no debit. They keep the
    existing 5-message and 10/min/IP caps. No house account is needed. The landing `demo-*` fallback ids are a landing-env concern;
    the lead confirms that `NEXT_PUBLIC_DEMO_WIDGET_*` is set in the frontend image, since otherwise the demos 500 today.
  - **Widgets, both:**
    - the vanilla embed renders `assistant_unavailable` (and any non-OK chat response) with the existing unused `showError` as
      that one polite line;
    - the React widget shows the same line in place of the raw text;
    - 429 stays "Please slow down" in the same style.
  - **Creator side:** a dashboard banner when the balance is below **$1** ("Your widgets stop answering at $0"), and a widget
    status line "Paused: daily cap reached" or "Paused: balance empty".
  - The cap is editable on the widget settings page in $; the default is per Q4.
  - The never-enforced `api_keys.token_limit_daily` is left as it is; the $ cap supersedes it. A cleanup issue is optional.
- **Tests:**
  - quote matches debit; already-completed refused; insufficient-funds 402; refund on failure;
  - `add_source` charged;
  - widget: debit once per answer; owner billed, not the visitor; cap boundary (exactly at the cap is allowed, one cent over is refused);
    empty balance gives 402 `assistant_unavailable` with no billing words; demo exempt; guardrail free; SSE debit after `done`;
  - vanilla widget shows the line (unit test on `handleError`).
- **Screenshots:** the Process confirm dialog, an insufficient-funds dialog, the widget's unavailable line (vanilla, phone), the low-balance
  banner, and the widget cap setting.

**Order and deploy:** P1 → P2 → P3, each reviewed and deployed by the lead on the owner's word.
- **P1 and P2 should deploy together, or P2 soon after.** P1 alone leaves the subscription checkout as the only way to buy.
- **P3's widget charging must not go live before the landing copy change (§1.5) is live.**
- Each phase has the standard bar: 0 failing tests, 1 skipped suite, 0 lint errors, warnings ≤ 1167, tsc 0, the full jest before hand-off, and mcp-shim's own
  build/lint/test when touched.

### 1.4 D5 risk measurement (what I can and can't say)

- **I could not measure live per-message cost.** That needs the live DB, which I don't read. Read-only SQL for the lead:

  ```sql
  -- dashboard channel chat: tokens per assistant message by model
  SELECT token_usage->>'model' AS model, count(*),
         round(avg((token_usage->>'totalTokens')::int)) AS avg_tok,
         percentile_disc(0.95) WITHIN GROUP (ORDER BY (token_usage->>'totalTokens')::int) AS p95_tok,
         max((token_usage->>'totalTokens')::int) AS max_tok
  FROM chat_messages
  WHERE token_usage ? 'totalTokens'
  GROUP BY 1 ORDER BY 2 DESC;
  -- embedded widget: tokens per answer
  SELECT count(*), round(avg(prompt_tokens+completion_tokens)) avg_tok,
         max(prompt_tokens+completion_tokens) max_tok
  FROM usage_logs;
  ```
- **Estimate from provider list prices (from memory, not verified today), for a RAG answer of about 4k prompt + 500
  completion tokens:**
  - gpt-4o-mini or Gemini Flash: about $0.001;
  - gpt-4o: about $0.015;
  - Claude 3.5 Sonnet: about $0.02;
  - Claude Opus: about **$0.10**.
- Long conversations grow the prompt with history, so a 20-turn chat on a premium model can run several times $0.02 per message.
- **Live result (the lead ran the SQL read-only, 2026-10-21 23:2xZ):** `chat_messages` with `totalTokens`: **4 rows**, model NULL,
  avg 3,349 tokens, p95 and max 4,309. `usage_logs`: **0 rows**.
  - **Too little data to measure D5.** The averages are consistent with the ~4k-token estimate below, but with no model recorded
    they say nothing about cost.
  - A real measurement needs the model on each row. P1's server-side charge records `model` with the token usage it already
    keeps, unpriced, so a later check can price it.
- **Conclusion:** at $0.02, cheap models keep a margin, Sonnet-class roughly breaks even, and Opus-class loses money on each message.
  D5 stands (owner's choice). This is the data for a later decision, e.g. hiding Opus-class models from the selector. No change
  in #34.

### 1.5 Landing copy (D6 consequence 3, the lead routes it)

electric-landing-page-template says the widget is "free during early access". It changes to say a visitor's chat costs the creator $0.02 per
message from their prepaid balance, with a $5 starting credit. It goes in its own small packet, live before or with P3.

### 1.6 Owner questions (planner proposals; the lead takes them to the owner)

- **Q1, existing balances:** convert exactly at 0.316 (a fresh trial of 10,000 tokens becomes $3.16). Or top every existing
  non-x402 user up to at least $5, so they match new signups? I propose **the top-up to $5** (7 users, at most $35, simple
  fairness). It would be a `signup_credit` row written by the migration, so it is part of the owner-gated backfill.
- **Q2, product surface without plans:** today only buying Creator or Studio switches `product_surface`. I propose making the surface a
  free choice: the landing intent (`?intent=…&plan=creator|studio`) sets the surface after login with no payment, and Settings
  has a switch. Or does the owner want surfaces gated by something else?
- **Q3, media uploads:** dashboard uploads of audio and video run the same transcription, but their duration is unknown until
  processed. Options:
  - (a) probe the duration at upload and quote like a video, which is new work;
  - (b) charge after processing from the measured duration, allowing the balance to hit $0 and set `payment_required`;
  - (c) leave uploads free for now.

  I propose **(a)**, if the upload path can read the duration cheaply, otherwise (b). Documents stay free.
- **Q4, the default widget daily cap:** I propose **$1/day** (50 answers) per widget, which the creator can raise.
- **Q5, a low-balance email:** there is no email sender in rag-widget. Is the dashboard banner enough for #34? I propose yes.

## §2 Owner answers to §1.6 (lead, 2026-10-21)

The owner said: "all recommendations are good, with the exception to just remove the distinction between creator and studio modes
altogether, all accounts are the same and are top off and charged the same".
- **Q1:** top every existing non-x402 user up to at least $5 (`signup_credit` row in migration 020; owner-gated backfill).
- **Q2 (owner override): remove the creator/studio distinction.** Every account gets the same app, the same top-ups and the same
  charges. Lead's facts (rag-widget `origin/main` 4bcc50e; live DB read-only):
  - `useSurface` (`src/views/hooks/useSurface.ts`, default `'studio'`) gates:
    - the AI model selector on channel and widget detail (`channels/detail.tsx:1223`, `widgets/detail.tsx:477`; Studio only);
    - the AddContentModal non-YouTube tabs (`AddContentModal.tsx:261`; Studio only);
    - the Upload and Library nav items (`DashboardLayout.tsx:56-57`; Studio and also `adminOnly`);
    - the Creator-only "Studio features" upsell card (`dashboard/index.tsx:771`).
  - The webhooks flip `product_surface` from plan rows (`webhookController.ts:268-285, 443-446`); `billingController.ts:473-493`
    accepts `{surface}`.
  - **Live: all 7 users are `product_surface = studio`.** So "everyone gets the Studio experience" changes nothing visible for any
    current user.
  - **Plan:** remove the `useSurface` gating (everyone sees what Studio sees today; `adminOnly` stays as it is), delete the
    upsell card and the surface flips in the webhooks/checkout, and drop the landing `?plan=creator|studio` handling.
  - The column and enum may stay unused, or be dropped in a later migration; planner's call, with no data loss.
  - Landing copy that names Creator/Studio plans goes with the D6 landing change.
- **Q3:** (a) probe the upload duration and quote before charging; (b) if the probe is not cheap. Documents stay free.
- **Q4:** default widget daily cap of $1/day, creator-adjustable.
- **Q5:** a dashboard banner only, no email in #34.

**Consequence the owner was told about:** with Q2, every account can choose any model in the selector, including Opus-class at
about $0.10 per message cost to us against the flat $0.02 (§1.4). The lead asked the owner whether to hide the loss-making models.

## §3 Planner rulings on §2 (2026-10-21 23:3xZ)

- **R1, Q1 in migration 020.** After the conversion (§1.2), for each user with `user_kind <> 'x402_payer'` and
  `id <> '00000000-0000-0000-0000-000000000001'` (the demo account, which pays for nothing, §1.3 D6):
  - If the balance is below 5,000,000 micros, credit the difference as one `signup_credit` row and add it to `balance_usd_micros`.
    Nobody is lowered; a user above $5 gets nothing.
  - **Idempotent:** skip a user who already has a `signup_credit` or `balance_conversion` row, so a rerun grants nothing twice.
  - A user left with balance > 0 and `subscription_status = 'payment_required'` is set to `'none'` (the top-up clears the debt
    flag, §1.1.3).
  - New users from P1 on get the $5 in code (§1.3 D4), not from the migration.
  - **Test in the both-orders validation:** fixture users at 0 tokens, a 10,000-token trial ($3.16 → $5), 20,000 tokens
    ($6.32, untouched), an x402 payer, the demo account and a `payment_required` user. Rerun the migration and assert nothing
    changes.
- **R2, Q2 goes in P2,** with the plan retirement (the same files: webhooks, checkout, billing UI).
  - Remove `useSurface` gating at every site in §2: everyone sees what Studio sees, and `adminOnly` is unchanged.
  - Delete the Creator upsell card.
  - Delete the surface flips in `webhookController.ts:268-285, 443-446` and the `{surface}` branch in `billingController.ts:473-493`.
  - Drop the `App.tsx:254` `?intent=checkout&plan=…` handling. A login with that intent lands on the dashboard; no checkout, no error.
  - Delete `useSurface` itself once it has no callers.
  - **`users.product_surface` (column and enum) stays, unread, in #34.** Dropping it later loses nothing, since every live user is
    `studio`. No migration in P2 for it.
  - Tests: no surface-gated element is hidden for a user whose stored surface is `creator` (a fixture), and the old intent URL doesn't
    start a checkout.
- **R3, the model selector.** The owner's open question (hide Opus-class models) does **not** block P1 or P2. If the owner says
  hide, it is a small change in the `model_pricing`-driven list and lands in P2 or P3, wherever the answer arrives. Until then,
  no change.
- **R4, Q3, Q4 and Q5 as recommended:**
  - P3 probes the upload duration. The builder reports whether the upload path can read it cheaply, and if not, the ruling falls
    back to (b).
  - Widget cap default $1/day.
  - Banner only.
- **Lead ack (23:32Z):** R1–R3 accepted. **The `/v1/usage` token-field sunset is 2027-01-19** (90 days): a `Sunset` header plus a doc note.

## §4 R5: where channel chat is charged (planner, 2026-10-21 23:3xZ; the builder's stop-and-ask)

**The fact (builder, confirmed in source):**
- Channel chat goes browser → chat-copilot directly (`chat.tsx:1109`), so rag-widget has no server-side "answer finished" point.
- It sees two browser calls:
  - the pre-send `POST /api/billing/process-chat-message` (`chat.tsx:1037`);
  - the after-answer `POST /api/chat/usage` (`chatMessageController.ts:337`).
- The after-answer call checks:
  - that the message is a `chat_messages` row of **this** user (`:366-378`) in the named session (`:382-391`);
  - then fetches it back from chat-copilot (`tokenVerificationService.ts:95`).
- Channel chat has no guardrail, so "a rejection is free" does not arise there.

**Ruling: option A.**
1. **The charge** is $0.02 at `/api/chat/usage` (`chat_fee` row), made only after the existing ownership/session checks pass **and** the
   chat-copilot fetch confirms the message exists and is an assistant answer (`authorRole` = bot).
   - It is **idempotent on the chat-copilot message id**: the second report of the same id charges nothing.
   - Model and token usage are recorded unpriced (§1.4).
2. **Pre-flight:** `process-chat-message` no longer debits. It answers 402 (D1 copy) when the balance is under $0.02, and
   otherwise 200 with the balance. The client estimate is ignored.
3. **Short balance at charge time** (a race between the pre-flight and the answer): the answer is already delivered. Debit nothing,
   log it, and let the next pre-flight's balance check block. The balance never goes negative (CHECK ≥ 0).
   No `payment_required` flip.
4. **Test Chat** is server-side already (`widgetChatController.ts`), so it is charged there as §1.3 says. R5 is about channel chat only.

**Why A over B:**
- D5 prices a *message answered*. A charges exactly that, with server verification, and needs no refund path for a failed or
  never-answered send.
- B charges sends, which would need refunds to be fair.
- Both are equally bypassable by a client that skips our calls.

**Known gap (recorded, not fixed in P1):** a client that talks to chat-copilot directly with its access token, or never sends
the after-answer report, gets answers free. This is the same as today. The real fix is option C: chat-copilot reports each
completed answer server-to-server, or rag-widget proxies chat. That is the chat-copilot repo, outside #34. **Opened as GitHub #35 (backlog; lead ack 23:34Z).**

**Tests:**
- a verified assistant message charges once;
- a repeat report charges nothing;
- a user (non-assistant) message, a message of another user and a session mismatch charge nothing;
- the chat-copilot fetch failing charges nothing (logged);
- the pre-flight returns 402 below $0.02 and debits nothing;
- a short balance at charge time debits nothing and the balance stays ≥ 0.

## §5 P1 head `dbba486`: planner verification and rulings R6–R7 (read-only, 2026-10-22 00:1xZ)

**Verified:**
- `4bcc50e` is an ancestor of `dbba486`, which is one commit with 76 files (+2970/−3213).
- The paths are `src/` (api, services, views, components, db, types), `tests/`, `database/` (020 plus its down, and `init.sql`),
  `scripts/validate-migration-020.sh`, `mcp-shim/src` and its README, and `CLAUDE.md`. All are inside P1's scope.
- **Migration 020 against R1:**
  - Exact `×316` conversion of balance + trial, as `BIGINT`.
  - A top-up to $5 only for `user_kind <> 'x402_payer'` and not the demo account.
  - It skips users who already have a `balance_conversion` or `signup_credit` row, so a rerun grants nothing.
  - It clears `payment_required` when the balance ends > 0.
  - Old ledger rows are backfilled as `tokens×316`, and per-key budgets as `×316`.
  - The type CHECK is widened. There are unique partial indexes on `stripe_checkout_session_id` and on
    `(transaction_type, idempotency_key)` (R5), and the `widget_id` and `daily_cap_usd_micros` columns, as §1.2 planned.
- **Per-key caps:** the /v1 flat fee still writes `consumption` (`v1QueryService.ts:356-364`), so `getPeriodConsumption` (consumption
  + ingest − ingest refunds, in micros) still counts it. `chat_fee` is used only on the dashboard paths (no API key), so no key's
  cap can be bypassed through it.

**Builder-reported, not rerun by me:**
- jest 2232 / 13 skipped / 0 failed;
- lint 0 errors / 1104 warnings (below 1167);
- tsc 0, build 0;
- shim 78/78;
- the 020 validator 60/60.

**R6, the conversion row records the conversion, not money (change).**
- 020 writes `balance_conversion` with `amount_usd_micros = converted` (positive). The old rows it converts are already in the
  ledger at `tokens×316` (e.g. `trial_grant` +$3.16).
- So the Billing history shows "+$3.16 Trial grant" *and* "+$3.16 Converted to dollars" for one $3.16. The history overstates the
  money, and any future sum over the ledger double-counts.
- **Ruling:** the `balance_conversion` row is written with `amount_usd_micros = 0`. `tokens` keeps the count, and the description
  carries the value: "Balance of N tokens converted to $X.XX (Issue #34)". `transaction-history.tsx` already renders 0 as a
  grey "$0.00".
- The top-up `signup_credit` row is unchanged (that is real money).
- Add a validator assertion: for each user, the conversion row amount is 0.
- 020 has not been applied to any real DB, so changing it now costs nothing.

**R7, mcp-shim version: bump to 0.2.3.**
- The tool descriptions changed (tokens → dollars). MCP clients cache tool lists and key them on `serverInfo.version`, so the
  version moves.
- Change it in `mcp-shim/package.json` (and the lock file's own version field), `registry/server.json`, `SERVER_VERSION` in
  `mcpServer.ts`, and `tests/registry.test.ts`.
- **No registry publish.** Publishing 0.2.3 (and the still-unpublished 0.2.2) is outward-facing and needs the owner's word; the lead takes
  that separately.

**Sequencing:** the reviewer is reviewing `dbba486` on the shared tree. The builder applies R6 and R7 **after the reviewer releases
the tree**, as one rework commit. The reviewer then checks the delta: 020, the validator, the shim version, and the history
display.

### §5.1 Rework `79cccca` verified; R8 the signup grant design (planner, read-only, 2026-10-22 00:2xZ)

- **Scope:** `dbba486` is an ancestor of `79cccca`, which adds one commit and 12 files: 020, `init.sql`, the validator, five mcp-shim
  version sites, `tokenTrackingService.ts`, `userService.ts`, and two test files.
- **R6 as ruled:** the `balance_conversion` row is written with amount `0`, and the description is "Balance of N tokens converted to
  $X.XX (Issue #34)", floored to the cent. The change is in both 020 and `init.sql`.
- **R7 as ruled:** 0.2.3 in `package.json`, the lock file, `registry/server.json`, `SERVER_VERSION` and `registry.test.ts`.
  Nothing is published.
- **R8, the reviewer's signup must-fix: the builder's design is accepted** (a durable retry, not an atomic create+grant).
  - `grantSignupCredit` runs in `findOrCreateUser`, whose only caller is `handleCallback`, the Auth0 login callback
    (`authController.ts:124,255`). So it runs **once per sign-in, not per request**, and a row lock plus one lookup there costs nothing
    that matters.
  - It is checked and credited in one transaction with the user row locked. It grants only if the user has no `signup_credit` or
    `balance_conversion` row, and never to an x402 payer or the demo account. The unique `signup:<userId>` idempotency key backs it up
    at the DB level.
  - So a grant that failed at creation is repaired at the next sign-in. A user who spent the $5 down to $0 is never granted again
    (the marker row stays), and two concurrent sign-ins grant once.
  - A credit failure is logged and does not fail the sign-in, which is right: a sign-in must not break on the wallet.
  - Why it beats atomic create+grant: atomic would fail sign-ups on a credit error, and it would never repair accounts whose grant
    had already failed.
- **Builder-reported, not rerun by me:** jest 2237 / 0 failed, and the validator 64/64.

### §5.2 P1 reviewer clearance and artifacts (planner record, 2026-10-22 00:2xZ)

- **Cleared by review-reviewer at `79cccca`** (round 2). The round-1 review at `dbba486` asked for rework on one MUST-FIX: a failed
  signup credit forfeited the $5 for good. That was resolved by R8.
- **Artifacts** are committed docs-only at `8e5069d`: 12 files under `docs/review/issue-34-p1/`. `79cccca` is an ancestor of `8e5069d`, and
  nothing outside that folder changed.
- **Gates, run by the reviewer at `79cccca`,** sequentially in a detached worktree:
  - lint: 0 errors / 1104 warnings;
  - jest `--maxWorkers=2`: 2237 passed / 13 skipped / 0 failed (131 suites, 1 skipped);
  - tsc: 0;
  - build: 0;
  - shim: lint/build 0, 78/78.
- **Migration 020,** `BASE_REF=4bcc50e`: 64 PASS. That covers fresh init, the previous release + psql, the previous release + the
  compiled runner, pg_dump convergence, the R1 balances and exclusions, zero-value conversion markers, idempotency, and a guarded
  down and reapply.
- **Real-Postgres service proof** (the compiled service against a disposable DB):
  - an injected ledger failure rolls back, and the next grant gives exactly $5;
  - two concurrent first grants produce one credit;
  - two concurrent fees for one answer produce one debit of 20,000 micros;
  - a spent balance is never replenished;
  - migrated, x402 and demo accounts are excluded.
- **Not verified, by the reviewer or by me:**
  - live chat-copilot verification of the R5 charge;
  - Stripe (P2);
  - the builder's screenshots, which are packet evidence and were not independently generated.
  - The R5 bypass is tracked as GitHub #35.
- **Deploy gates (the lead's):**
  - the owner's word for the 020 backfill on the live DB (§1.2);
  - scale api-service to 0 during the migration;
  - the owner's screenshot review (the badge, the Billing page, the 402s).
  - **Recommended:** deploy P1 together with P2, or P2 soon after (§1.3), because P1 alone leaves the subscription checkout as the
    only way to buy.

## §6 P2 head `654c726`: planner verification and rulings R9–R10 (read-only, 2026-10-22 03:1xZ)

**Verified:**
- `8e5069d` is an ancestor of `654c726`, which is one commit with 25 files (+1027/−876). It has **no migration or `init.sql` change**,
  as P2 planned: the P1 columns carry it.
- The webhook top-up path (`webhookController.ts:212-290`):
  - credits only `mode === 'payment'` sessions with `payment_status === 'paid'`;
  - takes the amount from Stripe's `amount_total`, logs a mismatch against the metadata, and credits nothing on a missing amount;
  - is keyed on `stripeCheckoutSessionId`, the P1 unique partial index.
- Subscription-mode sessions keep the old handling, minus the surface flip.

**Builder-reported, not rerun by me:** jest 2305 / 0 failed, and lint 0 errors / 1103 warnings.

**R9, the return check polls the top-up, not the balance: accepted (a deviation from §1.3).**
- After Stripe's full-page redirect, the page has no pre-payment balance to compare against, so polling the balance cannot tell
  "credited" from "not yet".
- The builder's `GET /api/billing/topup/status?session_id=cs_…` (`billingController.ts:414-433`) checks the right thing:
  - it validates the id format (`^cs_[A-Za-z0-9_]{1,255}$`);
  - it only looks up a `topup` row of **the signed-in user** with that session id, so another user's session reads "not credited";
  - it makes no Stripe call.
- It keeps the same ~10 s window and the same "Your payment is processing" copy.

**R10, leftovers outside the named scope: leave them in #34, list them for a cleanup issue.** Each is harmless with 0 subscribers
live:
- `account.tsx` still shows a legacy subscriber's status;
- `/api/studio-access-request` has no caller after R2;
- the portal and `checkout-success` endpoints remain with no UI.

None shows tokens or sells a subscription. They go to a cleanup follow-up, together with the old token columns,
`product_surface`, and the never-enforced `api_keys.token_limit_daily`: **GitHub #36** (backlog, after #34 is live; lead ack 03:13Z).

### §6.1 P2 rework `172f22c` verified (planner, read-only)

- `654c726` is an ancestor of `172f22c`, which adds one commit and touches 2 files: `src/views/settings/billing.tsx` (+7/−1) and
  `tests/unit/components/billingTopups.test.tsx` (+27).
- **The fix:** each wallet refresh takes a generation number (`useRef`), and only the newest refresh may write its results. A slow
  initial load can no longer overwrite the credited balance that a later refresh already showed (the reviewer's race).
  It is UI-only, with no server change.
- **Builder-reported, not rerun by me:** the reviewer's repro is test F, failing on `654c726` and passing on `172f22c`; bar green.

### §6.2 P2 reviewer clearance and artifacts (planner record, 2026-10-22 03:2xZ)

- **Cleared by review-reviewer at `172f22c`.** The artifacts are committed docs-only at `c9c85be`: 6 files under `docs/review/issue-34-p2/`.
  `172f22c` is an ancestor of `c9c85be`, and nothing outside that folder changed.
- **Gates:**
  - Full run by the reviewer at `654c726`: jest 2305 / 13 / 0, lint 0 / 1103, tsc 0, build 0.
  - At `172f22c`, the **focused** delta proof only, as the lead chose, to keep the slot free for the owner's local Stripe build: the
    race fixture, `billingTopups` and `billingController`, 3 suites, 51 tests, 0 failed. The delayed snapshot no longer overwrites
    the credited balance (29.98 kept).
  - Builder-reported full gates at `172f22c`: 2306 / 13 / 0, lint 0 / 1103, tsc 0, build 0. **Not independently repeated.**
- **Pending, not covered by the clearance:** the real Stripe test-mode purchase and the webhook proof, by the owner and the lead.
  The shared tree is **frozen** while the owner's local Stripe stack runs.
- **Deploy gate:** P1 and P2 deploy together, after the owner's word on the 020 backfill and the deploy (asked once), with
  api-service scaled to 0 during the migration (§1.2).

## §7 P3 detailed plan (planner, read-only at the P2 head `c9c85be`, 2026-10-22 03:3xZ)

**Status:** planned in parallel, as the lead asked (03:19Z). **No build until P1+P2 are deployed.** Branch `feat/issue34-p3-charging`
off the **deployed** P2 head. This refines §1.3 P3 with what a read-only sweep at `c9c85be` found. Where this differs from §1.3,
this wins.

### 7.1 Facts at `c9c85be`

- **`ingestJobService.accept()`** (`:662`) cannot take existing dashboard rows.
  - It treats videos already in the channel as free and never creates them (`:710-712`).
  - It is tied to an API key: `ProgrammaticPrincipal.keyId`, `checkIngestBudget` (`:721`), and `recordSpendInRedis` (`:814`).
  - It debits per job (`debitUsd`, `:756`) and links videos by `videos.ingest_job_id` (a non-unique FK, migration 015).
  - `onVideoTerminal` (`:893`) refunds per job and video.
  - Nothing blocks re-linking a video to a new job when it is reprocessed: the only unique key is `(channel_id, youtube_id)`.
- **Quotes** live in Redis `v1:quote:<keyId>:<quoteId>`, TTL `INGEST_QUOTE_TTL_SECONDS` (900 s), with ids `qt_…`. A quote is spent
  atomically (`:237`).
- **Dashboard process routes:**
  - `POST /api/channels/:id/process` (`channelRoutes.ts:68` → `videoController.ts:337`) is the live one; both frontend calls use it
    (`detail.tsx:895-927`, `:1018`).
  - The duplicate `POST /api/videos/channels/:channelId/process` (`videoRoutes.ts:34`) is **broken**: the controller reads
    `req.params.id`. It has no caller.
- **Durations:**
  - Normal imports set `durationSeconds`.
  - The fallback "basic" rows (`channelService.ts:170-176`) are NULL.
  - Live and upcoming videos parse P0D to 0.
  - `billableMinutes` turns both into the 1-minute minimum.
- **Price tier:** a dashboard video's tier comes only from its job's `quality` (`videoProcessor.ts:~75`). The model type (`'fast'`)
  is a separate setting.
- **`add_source`** creates the `Video` itself with a known duration and no job, queues it, and deletes the row if queueing fails
  (`v1IngestionService.ts:27-91`). It returns 409 for an existing video.
- **Uploads:**
  - Media goes through the API (multer `memoryStorage`, 2 GB, `upload.ts:5,64-71`), so the whole file is in `file.buffer` at
    upload.
  - No duration tool is installed (no ffprobe or music-metadata; the image is `node:22-alpine` with curl and python3).
  - `Upload.durationSeconds` exists and **nothing writes it**.
  - The upload quality is `'fast' | 'accurate'` (`UploadContext.tsx:342`).
- **Widget fees:** P1's `chargeFee` already supports `widget_fee` with `widgetId` and an idempotency key. `widgets.daily_cap_usd_micros`
  and the index `idx_token_transactions_widget (widget_id, created_at)` exist (020).
- **Landing copy** (on the latest landing branch at `3484b84`; master advances when #32 P3 lands):
  - `hero.tsx:123` "…free during early access";
  - `final-cta.tsx:38` "Join now to get free access…";
  - the `pricing.tsx` heading and subline "Pay as you go / Usage pricing for the Transcription API and MCP server…", which has no
    widget or balance;
  - `faq.tsx:50`, the pay-as-you-go answer, which covers the API and MCP only.

### 7.2 Rulings for P3

- **P3-R1, dashboard ingest uses a new `ingestJobService.acceptExisting(ownerUserId, channel, videoIds, quality, quote)`.**
  - In one transaction it:
    1. creates the `IngestJob`;
    2. `debitUsd`s the owner;
    3. updates the selected rows with `ingestJobId = job.id` and `processingStatus = 'pending'`;
    4. queues them after commit, with per-video queue-failure refunds, reusing the `accept()` tail.
  - **Session principal:** there is no `keyId`, so no per-key budget check and no Redis key spend; the owner's balance is the gate.
    Refactor `accept()`'s shared pieces around the owner `userId` rather than duplicating them.
  - The quality is **`standard`**: the dashboard has no whisper choice today, and adding one is not in #34.
- **P3-R2, the quote is binding.**
  - `POST /api/channels/:id/quote {videoIds}` returns `quote_id`, `price_usd`, `billed_minutes`, per-video lines, `balance_usd` and
    `sufficient_funds`.
  - It is stored in Redis under a **session namespace** `dash:quote:<userId>:<quoteId>` with the same TTL and spend-once Lua.
  - `process` requires `quote_id`. The server re-validates the videos and debits **exactly the quoted amount**. If the selection
    or a duration changed, or the quote expired, it answers 409 with a fresh quote and debits nothing.
  - The user is never charged more than the dialog showed.
- **P3-R3, what can be processed.**
  - Only `pending` or `failed` rows can be processed. A completed or in-flight row is refused per video in the quote response
    (`not_processable`), so a mis-click can't pay twice.
  - Reprocessing a failed video is a new job and a new charge, the same as /v1. A transcript-cache hit costs the same.
  - **Durations:** before quoting, a NULL or 0 duration is re-fetched from YouTube.
    - If it is still NULL, it bills the 1-minute minimum, the same as /v1 (D3: "the same").
    - If it is still 0 (live or upcoming), the video is refused as `not_processable: live` (it can't be transcribed yet).
- **P3-R4: delete the broken duplicate route** `videoRoutes.ts:34`. It has no caller, it can't work, and it would be an uncharged way
  into the pipeline. `videoController.processChannelVideos` becomes the charged handler, reached only through `channelRoutes.ts:68`.
  Audit for any other caller of `queueVideosForProcessing` that starts paid work for a user. The builder lists them; the
  pipeline's own internal requeues are exempt.
- **P3-R5, `add_source` goes through `accept()`** with `{url}` for the target channel, keyed as today; the key owner pays.
  - **Keep its public contract:** 201 with the Source shape (map the job's single video). An existing video stays **409** (not a
    free settled job), and a short balance is 402 with the D1 copy.
  - Queue-failure refund and row cleanup come from `accept()`.
  - The mcp-shim `add_source` text gets the price line, `payable:false` stays, and the README row gets the price.
  - **This changes a public API's behaviour:** the lead's openapi edit and a changelog line on close.
- **P3-R6, uploads (Q3a).**
  - Add **`music-metadata`** (pure JS, no image change). At upload, `parseBuffer(file.buffer, mime, {duration:true})` writes
    `Upload.durationSeconds` for audio and video.
  - Charging happens at `/api/uploads/:id/process`, with the same binding-quote dialog (P3-R2, keyed `upload:<id>`). The debit
    comes before publishing.
  - **A readable duration is required:** if it is missing, processing is refused with "We couldn't read this file's length. Try
    MP3, M4A, MP4 or MOV." This narrows Q3's (b) fallback, because nothing writes a duration after processing either.
    **The lead confirms this with the owner;** otherwise (b) needs a duration source from the transcriptor, which is out of scope.
  - **Tier:** `fast` → standard ($0.01/min), `accurate` → whisper ($0.03/min). The dialog shows the price for the chosen one.
  - **Refund on a failed terminal status:** the upload status path refunds the line once. Make it idempotent on `upload:<id>:<job>`,
    the builder's design. Reprocessing charges again.
  - Documents (pdf, docx, txt) stay free and never reach the probe.
- **P3-R7, widget charging,** as in §1.3 D6 with these specifics:
  - The owner is `widget.userId ?? channel.userId` (`apiKeyAuth.ts:156`).
  - The fee is `chargeFee({feeType:'widget_fee', usdMicros:20_000, idempotencyKey:<assistant message id>, widgetId})`. It goes
    after the answer: JSON before `res.json`, SSE at the usage record after `done`.
  - **Pre-flight** before the guardrail: the owner's balance ≥ $0.02, **and** `sum(widget_fee today UTC for this widget) + $0.02 ≤
    cap`. The cap is `widgets.daily_cap_usd_micros ?? 1_000_000` ($1, Q4).
  - Otherwise, **402 `{code:'assistant_unavailable', message:'This assistant is unavailable right now.'}`**, with no billing words.
  - A guardrail rejection is free.
  - **Demo exempt:** `isDemo` or `DEMO_ACCOUNT_ID` means no pre-flight and no fee.
  - **Visitor UX:** `widget-vanilla` calls the existing `showError` with that line for any non-OK chat response (429 keeps
    "Please slow down"). The React widget shows the same line in place of the raw status text.
  - **Creator UX:**
    - a dashboard banner under $1 ("Your widgets stop answering at $0.00");
    - a widget status "Paused: daily cap reached" or "Paused: balance empty", computed from the same checks;
    - the cap editable in $ on the widget settings page (min $0.02, no max), NULL showing "Default ($1.00/day)".
- **P3-R8: the landing copy is its own packet** (electric-landing-page-template, routed by the lead), live **before or with** P3. Draft
  copy for the owner:
  - **Hero:** "Add AI chat to your site. New accounts start with $5 of credit."
  - **Final CTA:** "LLMExpert is in early access. Join now: your account starts with $5 of credit, plus direct founder support."
  - **Pricing:**
    - The heading stays "Pay as you go".
    - The subline becomes "One prepaid balance for everything: top up $10, $25 or $100; it never expires. New accounts start with
      $5."
    - Add the row "Widget or dashboard chat answer: $0.02 per message, paid by the site owner".
    - Re-word the row "Each query" as "API or MCP query".
  - **FAQ (`faq.tsx:50`):** extend it with the balance, top-ups, the widget charge and the $5 credit.
  - The fact grep on `out/` checks for: no "free during early access" and no "free access", and the presence of "$5", "$0.02 per
    message" and "$10".

### 7.3 Tests (in addition to §1.3 P3)

- **Dashboard ingest:**
  - quote → process debits exactly the quoted amount;
  - a changed selection or an expired quote gives 409 and no debit;
  - completed or in-flight videos are refused;
  - a NULL duration is re-fetched, and still NULL bills the minimum;
  - a live video is refused;
  - a failed video is refunded once;
  - reprocessing charges again;
  - the deleted route returns 404.
- **`add_source`:** charged at the quote rate; still 201 with the Source shape; 409 for an existing video; 402 on a short balance.
- **Uploads:**
  - the probe stores the duration (fixtures: a short mp3 and an mp4);
  - an unreadable duration refuses processing;
  - fast prices standard and accurate prices whisper;
  - debit before publish;
  - a failed processing run is refunded once;
  - documents are never charged.
- **Widget:**
  - one fee per answer to the owner;
  - the cap boundary (exactly at the cap answers, the next is refused);
  - an empty balance gives 402 `assistant_unavailable` with no billing words;
  - a guardrail rejection is free;
  - a demo widget is exempt;
  - on SSE the fee comes after `done`;
  - the vanilla `handleError` shows the line.
- **Bar:** the standard bar, plus mcp-shim's checks when touched. Warnings at or below the P2 count (1103).
- **Screenshots:**
  - the Process dialog, including an insufficient-funds dialog;
  - the upload price dialog;
  - the widget "unavailable" line (vanilla, at phone width);
  - the low-balance banner;
  - the widget cap setting.

### 7.4 For the lead / owner

- **Confirm P3-R6's unreadable-duration refusal** (the narrower form of Q3(b)).
- **Approve the P3-R8 landing copy draft.**
- R3 (hiding models) is still open.

## §8 P2 Stripe test-mode proof: PASSED (lead, 2026-10-22 ~13:09Z)

Local compose stack on `feat/issue34-p2-topups` at `c9c85be`. The owner loaded a Stripe **test** key (prefix checked `sk_test_`) and the `stripe listen` webhook secret in their own shell. The `.env` key was a placeholder (`…_dev`, rejected 401), so the owner supplied a real sandbox key by `read -s`; `.env` was not opened or edited. The lead drove the browser.

- Starting balance $5.00 (`balance_usd_micros` 5000000), 0 `topup` rows.
- Add $10 → Stripe Checkout (Sandbox, `cs_test_…`) → test card 4242 → back to Billing.
- api-service log: `Credited topup: 10000000 USD micros`, then `POST /api/webhooks/stripe 200`; the return page polled `GET /api/billing/topup/status 200`.
- Page: green "$10.00 has been added to your balance.", balance **$15.00**, ledger first row **Top-up +$10.00 "Top-up: $10.00"**.
- DB: one row `topup | 10000000 | has_session t | Top-up: $10.00`; balance 15000000.
- Not run: the duplicate-event resend (needs the key in the owner's shell); covered by the idempotency tests.
- Observation for production: the test key's Stripe account is the **Pineywoods Web** sandbox (Checkout branding "Pineywoods Web", domain pay.pineywoodsweb.com). The live key in the k8s Secret decides which account real top-ups go to. Owner to confirm that is the intended account before P2 goes live.

Screenshot: scratchpad `i34p2/stripe-test-billing-after.jpg`. The shared tree is unfrozen; api-service stopped.

### §8.1 Lead combined P1+P2 independent run at `c9c85be`: PASSED

Throwaway worktree, one heavy slot, `--maxWorkers=2`, 2 GB heap.
- eslint 0 errors / 1103 warnings (bar 1103–1104); tsc 0.
- jest: 135 passed + 1 skipped suite; 2306 passed / 13 skipped / 0 failed.
- `npm run build` exit 0, then `scripts/validate-migration-020.sh` exit 0: "ALL CHECKS PASSED — fresh, baseline+psql, baseline+compiled runner, pg_dump, data, shape, R1 backfill, idempotency, rollback". The `migtest020` container was removed.

P1+P2 are ready to deploy. Waiting on the owner's word for the deploy and the 020 backfill on the production DB.

## §9 P1+P2 deployed (lead, owner's word "deploy #34", 2026-10-22 13:43Z)

- Built from `c9c85be` (contains origin/main `4bcc50e`) in a throwaway worktree, `linux/amd64`.
- Rollback tags on the host: `api-service:pre-issue34` = `sha256:eddde5649946…`, `mcp-shim:pre-issue34` = `sha256:d8f424cf44ff…`.
- Production DB backup before the backfill: `root@64.177.115.211:/root/backups/pre-issue34.dump` (pg_dump -Fc, 1.9 MB).
- Stripe (owner): payments go to the Pineywoods Web account (owner's decision). The live endpoint `https://llmexpert.io/api/webhooks/stripe` had been disabled by Stripe after delivery failures on 2026-05-14 (history no longer available). The owner re-enabled it, confirmed `checkout.session.completed`, rolled the signing secret, and patched `stripe-secret/STRIPE_WEBHOOK_SECRET` from their own terminal.
- api-service: image imported, scaled 1→0 (old pod gone 13:43:54Z), then 0→1; the init container applied **020** ("Migration 020 applied successfully"); rolled out 13:44:33Z. Downtime about 40 s. Live image `sha256:3b9d9f71b1b0…`.
- Backfill result, all 8 users, as the validator predicted:
  - gannsystems 881,543 tokens → $278.567588
  - etexdigital (31,646 + 10,000 trial) → $13.160136
  - 469 tokens → $5.00, and the 10k-trial user → $5.00 (two `signup_credit` rows, $6.691796)
  - the demo account → $3.16, no top-up
  - three x402 payers → $0
  - 8 `balance_conversion` rows
- mcp-shim: 0.2.3 deployed (`serverInfo.version` "0.2.3"). The registry republish is **not** done (separate owner word).
- Live checks:
  - `GET /api/billing/config` 200
  - unsigned `POST /api/webhooks/stripe` → 400 "Webhook signature verification failed" (route up, signature enforced)
  - MCP `get_usage` → `wallet_usd "278.567588"`, `consumed_usd`, `quota.budget_usd`
- Not verified by the lead:
  - The signed-in Billing page on llmexpert.io; the lead's browser has no live session, so the owner checks it.
  - A real live top-up. Proposed: one owner-made $10 top-up to their own account (Stripe fee ≈ $0.59), pending the owner's word.
- openapi-v1.yaml: billing-unit section (dollars), the `SpendCapExceeded` 402 body (`price_usd`/`balance_usd`, "Insufficient balance"), and the `Usage` schema (`wallet_usd`, `consumed_usd`, `budget_usd`; token fields deprecated, Sunset 2027-01-19).
- Local Docker hygiene: about 8.1 GB reclaimed (build cache 7.05 GB, volumes 0.86 GB, images about 0.2 GB).
- Branches not pushed: `feat/issue34-p1-dollars`, `feat/issue34-p2-topups` (owner's word needed).

### §9.1 Live top-up proof, pushes and the registry (owner's word, 2026-10-22 13:5xZ)

- **Live top-up:** the owner paid $10 on llmexpert.io. Live DB: one `topup` row, $10.00, `cs_live_` session, 13:51:54Z; balance $15.00. The re-enabled webhook and the rolled secret work end to end.
- **Pushed by refspec:** `feat/issue34-p1-dollars` @ `8e5069d`, `feat/issue34-p2-topups` @ `c9c85be` (remote == local). `main` is not moved; it is still `4bcc50e` while live runs `c9c85be`.
- **MCP Registry:** DNS login (key read from `~/.config/llmexpert/mcp-registry-ed25519.pem` into a variable, never printed), then `mcp-publisher publish`: "Server io.llmexpert/transcription version 0.2.3". The API lists 0.2.3 `active`, `isLatest true`, published 13:53:01Z. 0.2.0 and 0.2.1 are still listed; 0.2.2 was never published.

## §10 Owner answers for P3 (2026-10-22)

- **P3-R8 landing copy:** approved as drafted (§7, around line 792).
- **Opus-class models (R3):** not hidden; every model stays in the picker. The flat $0.02 is fixed next round: GitHub #37.
- **P3-R6 unreadable upload duration: refuse + tracking (owner, confirmed).** Production has 0 uploads ever, so there is no history.
  - Processing is refused with "We couldn't read this file's length. Try MP3, M4A, MP4 or MOV."
  - Tracking: a structured `logger.warn` event `upload_duration_unreadable` carrying the upload id, mime type and byte size (no file name, no user content). The upload row keeps `duration_seconds` NULL, so `SELECT mime_type, count(*) FROM uploads WHERE mime_type ~ '^(audio|video)/' AND duration_seconds IS NULL GROUP BY 1` counts the cases.
  - Expected failures: AVI, FLV, browser-MediaRecorder WebM, some fragmented MP4. The builder confirms the real behaviour with fixtures and the test records which accepted types read and which don't.

### §7.5 §10 folded in; branches for P3 (planner, 2026-10-22 14:0xZ)

§7 stands. The owner's §10 answers change only these:
- **P3-R6, final form:** an unreadable duration refuses processing with "We couldn't read this file's length. Try MP3, M4A, MP4 or
  MOV."
  - The upload logs a structured `logger.warn` event `upload_duration_unreadable` with `{uploadId, mimeType, byteSize}`: no file
    name, no content.
  - `uploads.duration_seconds` stays NULL, so the §10 SQL counts the cases.
  - **A fixture test records the result per accepted mime type** (read / not read). It includes AVI, FLV, a MediaRecorder-style
    WebM and a fragmented MP4 where a small fixture is practical. The test file is the record.
- **R3:** every model stays in the picker; the flat-fee follow-up is GitHub #37. No model change in P3.
- **P3-R8:** the landing copy is approved as drafted in §7.2.

**Branches:**
- **rag-widget:** `feat/issue34-p3-charging` off `feat/issue34-p2-topups` @ `c9c85be` (= live). rag-widget `main` is still `4bcc50e`.
- **electric-landing-page-template:** `feat/issue34-landing-copy` off `fix/issue32-registry-search` @ `3484b84`. **Not
  `origin/master`:** `origin/master` is at `7f48989` and lacks #32 P2/P3. The live frontend was built from `173dabc` (#32 §14), so a
  branch off master would roll back the registry-link fixes when deployed. `3484b84` = `173dabc` plus the reviewer docs.
- The two ship as separate deploys. The landing copy goes **before or with** P3's widget charging.

### §7.6 Landing copy head `04dd4c3` verified; R11–R12 (planner, read-only, 2026-10-22 14:0xZ)

- `3484b84` is an ancestor of `04dd4c3`, which adds one commit and touches 4 files: `hero.tsx`, `final-cta.tsx`, `pricing.tsx` and
  `faq.tsx` (+7/−6). The hero, final CTA, pricing subline and the two pricing rows are word for word as approved in §7.2 P3-R8.
- The FAQ answer is extended with the balance, the top-ups, the $5 and the widget charge; the existing rates are kept. The rate
  grid goes from 3 columns to 2 (four rows now).
- **R11, the pricing card heading.** `pricing.tsx`'s `<h3>` "Transcription API & MCP" now sits over the widget and dashboard chat
  row as well, so it misdescribes the card. Rename it to **"Prices"**. That is the minimal, accurate label, and the owner sees it in
  the screenshot round and can veto it. One line.
- **R12, the demo nudge** "Sign up free" / "Create free account" (`message-cap-nudge.tsx`) **stays**. Signing up is free and comes with $5
  of credit, so the claim is true, and it is outside the approved change.
- Builder-run gates are reported in the hand-off; not rerun by me.
- **R11 verified at `28aef06`** (read-only): one commit on `04dd4c3`, `pricing.tsx` only (+1/−1). The `<h3>` now reads "Prices". R12:
  no change, as ruled.

### §10.1 Landing copy (P3-R8) cleared at `28aef06` (reviewer, 14:07Z)

On electric-landing-page-template `feat/issue34-landing-copy`, off `3484b84` (not pushed):
- `04dd4c3` holds the approved copy; `28aef06` applies R11 (pricing h3 "Prices"). R12: "Sign up free" stays.
- Reviewer's independent run: build 0; tsc shows only the `final-cta.tsx:25` baseline error.
- Built facts:
  - no "free during early access" or "free access"
  - $5, $0.02 per message and $10 present
  - Registry `?q=` kept
  - no $49/$149
- Dark screenshots at 390 and 1440 show no overflow. Artifacts are in that repo's `docs/review/issue-34-landing/`.
- It ships with (or before) the P3 widget charge. The owner sees the screenshots at the P3 deploy ask.

### §7.7 R13–R14: the P3-R4 audit findings (planner, 2026-10-22 14:1xZ; the builder's audit, read-only at `c9c85be`)

The builder found two more user-reachable paths that start paid transcription with no charge. `/api/transcription/trigger` is
never mounted (dead code). The internal requeues are exempt.

- **R13, widget content is in P3 and charged under D3** ("dashboard imports should be charged the same"). Leaving it free would also
  be a way around the D3 charge.
  - **Paths:** `POST /api/widgets/:widgetId/content/youtube` → `contentSourceService.createYouTubeContent` (`:84-138`), and
    `POST /api/widgets/:widgetId/content/:contentId/retry` → `retry` (`:353-410`).
  - **YouTube content:**
    - It uses the same binding-quote flow as P3-R2, with a quote keyed by `content:<widgetId>` in the session namespace and a
      confirm dialog in the add-content UI.
    - **The duration is fetched server-side from YouTube.** Never price from the client's `dto.durationSeconds`/`dto.duration`; the
      browser supplies them (`:92-98`).
    - Standard quality. Debit before `publishProcessingJob`.
    - `ContentSource` is not a `Video`, so the refund follows P3-R6's pattern: refund once on the content source's failed terminal
      status, idempotent on `content:<contentSourceId>:<attempt>`.
  - **Media upload content** (`createUploadContent`, audio and video) follows P3-R6: probe at upload, refuse when the duration is
    unreadable, with the same tracking event. Document and URL content stay free (no transcription).
  - **`retry`:** a YouTube or media retry is a new charge (like reprocessing a failed video, P3-R3), quoted the same way. A URL retry
    is free.
  - Tests: quote = debit; the client-sent duration is ignored (a fixture with a lying `durationSeconds`); a failed source is refunded
    once; a retry charges again; documents and URLs are free.
- **R14, demo adoption stays free: an onboarding exemption.** `demoWidgetService` (~`:296`) transcribes the one demo video the
  visitor already tried, once, when they adopt it after signing up.
  - Charging it would take money from the new $5 with no quote shown, as a surprise first debit.
  - It is bounded to one video per adoption, by the existing adoption gate.
  - Add a `logger.info` `demo_adoption_transcription` event (user id and video id) so the cost is visible.
  - **The lead tells the owner this is free as onboarding.** If the owner wants it charged, it is a one-line follow-up.
  - **The owner confirmed R14 (lead, 14:24Z): the demo video stays free.**
- **R4 unchanged:** delete only `videoRoutes.ts:34`. List the dead `transcriptionRoutes` in the hand-off for #36 (cleanup); don't
  delete it in P3.

### §7.8 Landing copy: reviewer clearance and artifacts (planner record, 2026-10-22 14:1xZ)

- **Cleared by review-reviewer at `28aef06`** (electric-landing-page-template `feat/issue34-landing-copy`).
- The artifacts are committed docs-only at `fa1b80e`: 12 files under `docs/review/issue-34-landing/` (4 text files, 8 PNGs). `28aef06` is an
  ancestor of `fa1b80e`, and nothing outside that folder changed.
- **Gates, run by the reviewer at `04dd4c3` and again at `28aef06`:** tsc exits 2 with only the `final-cta.tsx:25` baseline error;
  build 0.
- **`out/` facts:**
  - no "free during early access", "free access", `$49` or `$149`;
  - "$5", "$10" and "$0.02 per message" are present. The last is in the FAQ client chunk; the reviewer opened the accordion in a
    browser to confirm it;
  - the Registry `?q=` link appears once.
- **Headless Chrome, dark, at 1440 and 390:** "Prices" heading, four rows, the FAQ text verified in the DOM, no overflow, 8 screenshots.
- **Deploy:** the lead's, **before or with** P3 widget charging. The base keeps the live #32 registry fix. The landing `master`
  fast-forward is still waiting on the owner (§7.5).

### §7.9 R15: P3-R6's duration probe, made safe (planner, 2026-10-22 14:2xZ; the builder's stop)

**Fact (builder, from `npm audit`):** `music-metadata` 7.14.0, the last CommonJS line and the only one this build can `require`, has
unpatched HIGH advisories:
- infinite loops in the ASF and MP4 `stsd` parsers: GHSA-v6c2-xwv6-8xf7, GHSA-f94x-6692-553q;
- memory exhaustion in ID3v2/APEv2/EBML: GHSA-jjpr-9cvf-cq55, GHSA-53v6-4h7p-p4gj, GHSA-5gfj-9q3v-qfp3;
- an uncatchable crash on a crafted `.dsf`: GHSA-8j4c-6x6g-rq3j.

The fixes (≥11.16, 12.x) are ESM-only. P3-R6 would parse untrusted uploads of up to 2 GB inside api-service, so one crafted file could
hang or kill the API for every user. **P3-R6 as written is withdrawn.** Its intent stands: read the duration at upload, and refuse
and track when it can't be read.

**Ruling R15:**
1. **Use `music-metadata` 12.x** (patched). It is loaded only inside the probe worker, which is a plain ESM worker script (e.g.
   `uploadDurationWorker.mjs`), so the ESM import is native. The main CommonJS code never imports the library. The worker file must
   be in the production build output: the builder makes the build copy it next to the compiled code, the same way the migration
   `.sql` files are copied, and shows it in `dist/`.
2. **Isolation:** run each probe in a `worker_threads` Worker with `resourceLimits` (old generation about 256 MB) and a **10 s wall-clock
   timeout**. The parent `terminate()`s the worker on timeout.
   - A timeout, a worker `error` or `exit`, a resource-limit kill, or no duration in the result all mean **unreadable**: refuse
     processing, log `upload_duration_unreadable`, and keep `duration_seconds` NULL (§10).
   - The API process never parses the media itself.
3. **Don't double memory.** Do not copy the up-to-2 GB `file.buffer` into the worker. Write it once to a temp file under `TMPDIR`
   (it is already in memory from multer), pass the **path**, and use `parseFile` in the worker, which reads what it needs.
   Delete the temp file in a `finally`. If the GCS upload happens first and the buffer isn't needed afterwards, transferring the
   `ArrayBuffer` is also fine. The builder picks one and says which.
4. **Run at most one probe at a time per pod** (a simple in-process queue/semaphore). A burst of uploads must not start N workers of
   256 MB each. A queued probe still counts against its own 10 s only once it starts.
5. Only the `audio/*` and `video/*` mimes are probed. Documents never are.
6. **Dependency hygiene:** after adding it, `npm audit --omit=dev` shows **no high or critical advisory for `music-metadata` or its
   dependencies**. Paste the output into the hand-off. Do not commit any 7.x.
7. **Tests:**
   - the per-mime fixture record (§7.5);
   - a worker timeout makes the upload unreadable: a test with a stub worker that never answers, and the parent terminates it;
   - a worker crash makes it unreadable;
   - the temp file is removed on every path;
   - only one probe runs at a time.

   Jest may need the worker stubbed for the main-thread tests. The real worker gets one integration test on a real fixture
   (mp3 and mp4) if jest can run it; if not, a small script run whose output goes in the hand-off.

**Rejected:**
- ffprobe in a child process (an image change, outside #34);
- `music-metadata` 7.x in a worker (still known-vulnerable; contained only by limits).
- **Lead ack (14:15Z), with one addition:** the `upload_duration_unreadable` event also carries **`reason`**:
  - `no_duration`: parsed, no duration;
  - `parse_error`;
  - `timeout`;
  - `worker_crash`, which includes a resource-limit kill.

  `{uploadId, mimeType, byteSize, reason}`. The temp file is deleted on every path, and a test covers each reason.

### §10.2 Owner: demo video stays free; mains moved (2026-10-22)

- **R14 confirmed by the owner:** demo adoption (one video after signup) stays free, with a log event.
- **Pushed on the owner's word, fast-forward only:**
  - rag-widget `main` 4bcc50e → `c9c85be` (= live api-service)
  - electric-landing-page-template `master` 7f48989 → `3484b84` (= live frontend 173dabc plus docs)
- R15 (music-metadata 12.x in an isolated worker) acked by the lead, with two conditions: the temp file is removed on every path, and the log records the failure kind.

**Bases moved (lead, 14:24Z):** rag-widget `main` = `c9c85be` (live P1+P2), and the landing `master` = `3484b84`, both pushed. P3 and
the landing copy branches already sit on those commits, so nothing needs rebasing.

### §7.10 R16: the `music-metadata` version (planner, 2026-10-22 14:3xZ)

**Builder:** pinned `music-metadata` **12.2.3**.
- 12.0.0–12.1.1 return no duration for MOV (QuickTime `qt` brand). 12.2.0 added it, and the owner-approved refusal copy promises MOV.
- `npm audit --omit=dev` is clean for `music-metadata`, `file-type`, `strtok3` and `token-types`.
- The fixture record:
  - reads: mp3, wav, flac, aac, ogg, m4a, wma, mp4, m4v, mov, mkv, webm, wmv and fragmented mp4;
  - unreadable: avi and flv (`parse_error`), and MediaRecorder-style webm (`no_duration`).

**What I checked (npm registry, read-only):**
- Every 12.2.x release is **under two weeks old**: 12.2.0 on 10-12, 12.2.3 on 10-18.
- The newest release older than that, 11.16.1 (09-24), predates MOV support.
- None of 11.16.1, 12.2.0 or 12.2.3 carries npm provenance.
- **All three have the same sole maintainer** (`borewit`) and the same repository, so there is no sign of a takeover.
- **The worker gives resource isolation, not a security sandbox.** Code in the worker runs with the API's privileges and environment.
  That makes a supply-chain compromise of this dependency tree a real risk, and the reason for these checks.

**Ruling R16: accept 12.2.3, with conditions.**
1. **Exact pin** in `package.json` (`"music-metadata": "12.2.3"`, no caret), with the lock file committed. Integrity hashes are recorded
   for it and its whole subtree.
2. **In the hand-off,** list every package the lock file adds for this subtree, with its version and publish date. **Flag** any
   published in the last 14 days.
3. **Before deploy (the lead's check):**
   - re-run `npm audit --omit=dev`;
   - confirm 12.2.3 is not deprecated or unpublished, and that its maintainer list is unchanged;
   - P3's review and owner screenshots are likely to put the deploy past 11-01, when 12.2.3 turns 14 days old. If a deploy comes
     sooner, note the age in the deploy record.
4. **Rejected:**
   - 11.16.1, because MOV would be refused against the owner-approved copy, and changing the copy needs the owner for a smaller benefit;
   - 12.0–12.1, for the same MOV gap and not older anyway.
- **Lead ack (14:27Z), with a try-first:** 11.16.1 (09-24, four weeks old) audits **clean**; 11.15.0 still carries the stsd/EBML
  advisories.
  - The builder tests 11.16.1 (also ESM-only, so the same worker) with the MOV fixture, passing the mime type **`video/mp4`**
    (MOV is QuickTime/ISO-BMFF), and with MP4, M4A and MP3.
  - **If all four read, exact-pin 11.16.1** (aged and clean), and rerun the full per-mime fixture record on it.
  - Otherwise keep 12.2.3 under R16's conditions.
  - Worker isolation stays either way.
  - **The outcome and the reason are recorded here by the planner from the builder's hand-off.** If the MOV read on 11.16.1 depends on
    passing `video/mp4` for a `video/quicktime` upload, the worker maps `video/quicktime` → `video/mp4` for the parse only. The stored
    and logged mime type stay as uploaded.
- **Outcome (builder, 14:27Z): 12.2.3 stays, exact-pinned, with the lock file.**
  - **Why:** on 11.16.1, MP4 (2.128 s), M4A (2.128 s) and MP3 (2.16 s) read, but **MOV returns no duration** (container `qt`) all three
    ways:
    - `parseFile` with `.mov`;
    - `parseFile` on a copy renamed `.mp4`;
    - `parseBuffer` with `video/mp4`.

    It detects the QuickTime brand from the bytes, so no mime or extension mapping helps. 12.0.0–12.1.1 behave the same; 12.2.0
    added MOV.
  - **Subtree in the lock file:**
    - **Under 14 days:** `music-metadata` 12.2.3 (10-18), `strtok3` 10.6.2 (10-18), `file-type` 22.2.0 (10-14) and
      `@tokenizer/inflate` 0.5.1 (10-13).
    - **Older:** `content-type` 3.1.1, `uint8array-extras` 1.6.0, `media-typer` 2.0.0, `@borewit/text-codec` 0.2.2, `win-guid` 0.2.1,
      `token-types` 6.1.2, `@tokenizer/token` 0.3.0 and `ieee754` 1.2.1.
    - No existing package changed version.
  - The flagged transitive versions are the **minimums** that 12.2.3's own ranges require (`^10.6.2`, `^22.2.0`), so they can't be
    pinned older.
  - **The lead's pre-deploy check (R16.3) covers all four flagged packages:** audit, not deprecated, and the maintainers unchanged.

### §7.11 Builder notes during P3 (planner record, 2026-10-22 14:4xZ)

- **mcp-shim → 0.2.4** in the five R7 places. The `add_source` description gains the price line, and per R7's reasoning a tool
  description change moves the version. **Accepted.** No publish (owner-gated, as for 0.2.3).
- **The YouTube widget-content retry job lacked `video_url`/`correlation`.** The transcriptor drops such jobs, so under R13 a paid
  retry would have charged for nothing. It is fixed in R13's scope: retry publishes the same job as the first attempt. **Accepted.**
  Under R13, a charged retry needs a job that runs. The hand-off includes a test that the retry job carries `video_url` and
  `correlation`.

## §8 P3 head `114a31e`: planner verification and R17–R18 (read-only, 2026-10-22 15:0xZ)

**Verified:**
- `c9c85be` is an ancestor of `114a31e`, which is one commit with 85 files (+4758/−375). It has **no migration or `init.sql` change**:
  020 carries the columns.
- The paths are `src/` (services, api, views, db, contexts, components), `widget/src` and `widget-vanilla/src` (the visitor line),
  `mcp-shim/src`, `tests/` (21 fixture files, which are the media fixtures), `package.json` and the lock file.
- **R4:** the duplicate `POST …/channels/:channelId/process` in `videoRoutes.ts` is gone. The remaining routes there are status reads
  and `PUT /:id/reset-processing`, which sets `pending` and does not queue.
- **R15/R16:**
  - `"music-metadata": "12.2.3"` is exact.
  - The worker `src/services/uploads/mediaDurationWorker.mjs` is copied by `build:workers`, which is part of `build`, into
    `dist/services/uploads/`.
  - The Dockerfile runs `npm run build` and ships `dist`, so the worker is in the image.

**Builder-reported, not rerun by me:** jest 2445 / 0 failed, and lint 0 errors / 1102 warnings.

**R17, `add_source` keeps 202: accepted. That was my error.** P3-R5 said "201 with the Source shape", but the live
`addSource` answers **202** (`v1WriteController.ts`, `res.status(202).json(mapVideoSource(video))` at `c9c85be`). Keeping the
public contract means 202. Unchanged: the Source shape, 409 for an existing video, and 402 on a short balance.

**R18, the widget cap can overshoot under concurrency: accepted, bounded.**
- The pre-flight (balance ≥ fee and today + fee ≤ cap) runs before the answer. The fee is charged after it, in `chargeFee`'s own
  locked transaction.
- So N answers in flight at once for one widget can each pass the pre-flight, and the day's total can pass the cap by up to
  (N−1) × $0.02.
- **The balance is never overdrawn:** `chargeFee` locks the owner row, and a short balance debits nothing (R5.3).
- N is bounded by the existing limits: the per-key limiter (100/min by default, 10/min keyless) and the ingress (20 rps / 20 connections
  per IP).
- Making it exact would need a reservation before the answer and a release on failure: new machinery for a cents-level gap on a
  soft cap.
- **Recorded as known.** Revisit if a creator reports it.

### §8.1 R18 withdrawn; R19 makes the widget cap exact (planner, 2026-10-22 15:0xZ)

**R18 was wrong.** I called the overshoot "bounded by the rate limits". The reviewer's repro at `114a31e`: 100 concurrent answers
starting from 98¢ spent reached **$2.98, 198¢ over the $1 cap**; in general 2·(N−1)¢. That is well inside the 100/min per-key limit.
Any cap the pre-flight checks separately from the charge is not a cap. R18 is withdrawn.

**R19: reserve the fee before the answer, in the same locked transaction as the checks; refund it if no answer is delivered.**
1. **Reserve (the pre-flight), before the guardrail.**
   - One transaction that locks the **owner's `users` row** (`FOR UPDATE`; this serializes every fee of that owner, so concurrent
     answers of one widget, or of the owner's widgets, queue here).
   - Inside it:
     - `today` = the net `SUM(amount_usd_micros)` of this widget's rows with `transaction_type IN ('widget_fee','refund')` since
       00:00 UTC, using the 020 index `(widget_id, created_at)`;
     - require `balance ≥ 20_000` **and** `−today + 20_000 ≤ cap`, where cap = `daily_cap_usd_micros ?? 1_000_000`;
     - on pass, debit 20,000 as a `widget_fee` row with `widget_id` and `idempotency_key = <request id>`, and commit;
     - on fail, commit nothing and answer 402 `assistant_unavailable`.
   - The request id is server-generated per visitor message, before the answer.
2. **Answer.** A delivered answer keeps the fee. Delivered means the JSON response was sent, or the SSE `done` was written.
3. **Release.** If no answer is delivered, refund the reservation exactly once:
   - a guardrail rejection, which is free (D6);
   - an error before delivery;
   - an SSE stream aborted before `done`.

   The refund is a `refund` row: `amount = +20_000`, the same `widget_id`, `idempotency_key = 'widget:' + <request id>`. The 020
   unique `(transaction_type, idempotency_key)` makes it once-only. Run it in a `finally` keyed on "not delivered".
4. **Result:** the cap and the balance are exact. The day's net never exceeds the cap, and the balance never goes below 0, under any
   concurrency. **No migration is needed:** the columns, the types and the unique index are all from 020.
5. **The post-answer `chargeFee` call for widgets is removed:** the reservation is the charge. `chargeFee` stays for the dashboard
   `chat_fee` (R5), which has no cap.
6. **Tests:**
   - the reviewer's repro, 100 concurrent requests from 98¢, ends with **exactly** one more answer and a total of $1.00 (and its
     inverse at $0.99 → one, at $1.00 → none);
   - a guardrail rejection is refunded and nets $0;
   - an error before delivery is refunded once, even if the refund runs twice;
   - an SSE abort before `done` is refunded;
   - after `done` the fee is kept;
   - a short balance gets 402 with nothing debited;
   - a demo widget takes no reservation at all.

The other §-findings from the reviewer's packet (concurrent quotes double-charging, a committed debit with no publish or refund,
refunds not tied to the attempt) are ruled when the packet lands.

### §8.2 Rulings on the P3 review (planner, 2026-10-22 15:1xZ; `docs/review/issue-34-p3/01-review-reviewer.md` at `114a31e`)

One set of rulings for the rework. MF numbers are the reviewer's.

**MF1, the widget cap → R19 (§8.1) stands, as the lead acked.** The reservation is a ledger debit taken under the owner's row lock,
which checks the balance and the day's net cap, and is refunded once if no answer is delivered. **The builder's Redis Lua proposal
is not adopted.** R19 is exact on Postgres alone, needs no Redis seed or fallback path, and the 020 index carries the daily sum. Postgres
is already the source of truth for money (B5).

**MF2, double charge on distinct quotes → R20: the claim happens inside the debit transaction.**
- Every paid start (dashboard `acceptExisting`, upload `startProcessing`, content create and retry) takes this one transaction:
  1. a **conditional update that makes the work unprocessable**: videos `pending|failed → processing` with stage `queued`; uploads and
     content sources the same on `processing_status`, re-checking the processability predicate in the `WHERE`;
  2. the debit;
  3. the job link (videos: `ingestJobId`).
- **0 rows updated = rollback** (no debit), and the answer is **409** with a fresh quote. The spent quote is given back (`restoreQuote`
  pattern), because nothing was charged.
- **More than one live quote per row is allowed.** A quote is only a price. Acceptance is the single gate: whichever accepts first
  claims the row, and every other quote then gets 409 with nothing debited. No quote-invalidation machinery is needed.

**MF3, charged but not processing → R21: no money is kept for a start that never published.**
- With R20 the status change is inside the debit transaction, so the "charge committed, status write failed" shape cannot happen.
- **Any failure after commit and before a successful publish** (publish error, crash before publish) refunds that attempt once
  (keyed by its attempt key, R22) and sets the row back to `failed`, so it can be retried.
- Covered for dashboard videos (the existing per-video publish-failure refund in the `accept()` tail), uploads, and content create
  and retry.

**MF4, refunds from interim, stale or other-attempt statuses → R22: attempt identity without a producer change.**
1. **`final:false` is a retry, not an outcome,** on the upload and content status paths too, as the video path already does (#17/#19): no
   status change, no refund.
2. **The failure write is atomic and guarded:** only `processing` (or `pending`) → `failed`. **Never `completed` → `failed`.** A refund runs
   only if that guarded update changed a row.
3. **Attempt identity:**
   - The debit transaction (R20) stamps `processing_started_at = now()` on the row. For content it also writes
     `metadata.currentAttemptKey` (that key is the ledger `idempotency_key`).
   - A failure message is **stale** if its `timestamp` is before the row's `processing_started_at`: it is ignored (no status change, no
     refund, an info log).
   - Videos follow the same rule, using `processing_started_at`. The builder confirms the column is written by the claim; the job link
     is `ingestJobId`.
4. **Refund exactly the current attempt:**
   - content by `metadata.currentAttemptKey`;
   - uploads by the debit created in the same transaction as the current `processing_started_at` (R20 guarantees one in flight);
   - videos through `onVideoTerminal` for the row's current `ingestJobId`.
   - **Never "the latest debit by prefix".** Refunds stay once-only through the unique `(transaction_type, idempotency_key)`; a repeated
     failure report is a no-op.
5. **A failure message with no timestamp: no automatic refund.** The row still goes to `failed` under the guard in (2). A
   `logger.warn` `refund_unattributed {kind, resourceId, rowStartedAt}` records it for a manual reconcile. **Every in-repo producer of
   these messages must send `timestamp`:** `documentProcessor.ts` and `urlContentProcessor.ts`. Add it where missing; they are in
   this repo and in scope. The transcriptor already sends it (`publish_progress`, `cloud-vm-processor.py`). So this branch should be
   unreachable in practice, and if it is reached we don't guess which charge to refund (the reviewer's ask). **This differs from the
   builder's proposal** (treat it as current), because the guard in (2) stops a *completed* row from losing, but it doesn't stop
   an older attempt's failure from failing and refunding a newer attempt that is *in flight*.
6. The new refund calls in **`transcriptMemoryService`** follow the same rules (1)–(5).

**Residual risk, recorded:** stale-detection compares the producer's clock with the database's (`processing_started_at`). Skew of a few
seconds could misclassify a failure that arrives within seconds of a new attempt's start. That is rare, since a retry follows a
failure, and it is bounded to one fee either way. The exact fix is an attempt id echoed by the transcriptor, which is a producer
change outside #34.

**Tests:**
- **The reviewer's 8 repros pass unchanged:** copy the `01-reviewer-*.test.ts.txt` fixtures in, as the review says.
- **R20:** two quotes on one row accepted concurrently → one debit, one 409 with nothing debited, and the quote given back.
- **R21:** an injected status-write failure leaves no debit; an injected publish failure refunds once and the row is retryable.
- **R22:**
  - an interim failure gives no refund;
  - a completed row is never failed;
  - a stale timestamp is ignored;
  - only the current attempt is refunded;
  - a second failure report is a no-op;
  - a missing timestamp gives no refund plus the warn log.
- **R19:** the reviewer's cap repro gives exactly $1.00.
- **R20a (15:0xZ), the reviewer repros versus R20's 409.**
  - In `reviewer-dashboard` ("two quotes must not relink…") and `reviewer-upload` ("concurrent process requests…"), the second request
    is a bare `await` that now rejects with R20's conflict.
  - **Ruling: option (a).** Only those two lines change, to expect the refusal:
    `await expect(…).rejects.toBeInstanceOf(DashboardQuoteConflict)`, and the upload's equivalent conflict error.
  - **Every money assertion stays as written:** one debit, no relink, one publish.
  - "Pass unchanged" in §8.2 meant the money assertions. The builder makes the two-line edit in the copied fixtures and names it in
    the hand-off. **The reviewer confirms the edit** at re-review.
  - Option (b), where a duplicate silently resolves as a no-op, is rejected: a second paid request deserves an explicit refusal and a
    fresh quote.
- **Upload guard:** no in-process "in-flight" guard. The guarantee is R20's **conditional claim on `uploads.processing_status`, in the
  same transaction as, and before, the debit**. That has to live in `uploadService` so it holds even when `uploadBilling` is mocked: the
  fake honours the `WHERE`, as the reviewer notes. A per-pod memory guard adds state without adding safety across pods.
- **R20b (15:0xZ), the upload path and its two repros: the builder's proposal is accepted.**
  - **`uploadService.startProcessing`:**
    1. open a transaction;
    2. `findByPk(id, {lock: UPDATE})`;
    3. if the row isn't processable (`processing`), answer 409 `UploadAlreadyProcessing` and take nothing;
    4. `chargeUploadAttempt(…, transaction)`;
    5. write the claim (`processing`, `processing_started_at`) in the same transaction;
    6. commit.
  - A publish failure after the commit refunds that attempt and sets `failed` (R21).
  - Taking the row lock before the status check gives the same guarantee as R20's conditional update.
  - **Repro edits, both named in the hand-off and confirmed by the reviewer at re-review:**
    - **Mocks the real path needs:** the `config/db` transaction, `Upload.findByPk` with the lock, and the claim write. The
      transaction mock must **model rollback**: a debit made inside a rolled-back transaction isn't counted. It must not merely satisfy
      call counts.
    - **The concurrent repro:** the second call expects the refusal (R20a). One debit, one publish.
    - **Repro 1 (the state write fails after the debit):** the assertion changes from "charge ×1 + refund ×1" to **"the transaction
      rolled back: net charge 0, nothing published, and the row is still eligible"**. The intent is the same (no money kept for an
      upload that never processes), and it is now achieved by rollback instead of compensation. Calling the refund there "because it
      finds nothing" is **not** acceptable as the proof.
  - The dashboard repro needs only R20a's one-line change.
- **R20c (15:1xZ), the builder's details, all accepted:**
  - **`FOR UPDATE SKIP LOCKED`** in `uploadService`.
    - A row another start holds answers 409 "already being processed" **immediately**, instead of waiting for that commit.
      Plain `FOR UPDATE` would make the second start wait, and in the reviewer's repro never finish.
    - A missing row is still 404, which means a plain lookup separates "missing" from "locked".
    - Side effect, accepted: a row briefly locked by another writer (e.g. a status update) also gives a 409, and the user retries.
    - The rollback-modelling mock and repro 1's `ledger == []`, row still `pending`, no refund call are as ruled in R20b.
  - **Videos have no `processing_started_at` column.** The attempt start for R22's stale check is **the ingest job's `created_at`**.
    The job is created in the same transaction as the claim and the debit, so it marks that attempt. R22.3 for videos reads this way.
    No migration.
  - **Uploads have no attempt key column.** The refund takes **the one debit created at or after the row's `processing_started_at`**.
    The claim stamps it under the lock *before* the debit, in the same transaction, and R20 allows one attempt in flight. Combined with
    R22's stale check, this identifies the exact attempt. It is not a "latest by prefix" lookup.

### §8.3 P3 rework `78e5a3e` verified (planner, read-only, 2026-10-22 15:3xZ)

- `114a31e` is an ancestor of `78e5a3e`, which adds one commit and 36 files (+1619/−277). There is **no migration**.
- **The reviewer's repros, copied and diffed against `docs/review/issue-34-p3/01-reviewer-*.test.ts.txt`** (each `review:` block compared
  with whitespace normalized):
  - **cap** (`tests/unit/services/billing/reviewerCap.test.ts`): the `review:` block is **identical**.
  - **status** (`processing/reviewerStatus.test.ts`): the **whole file is identical**, apart from a one-line header comment.
  - **dashboard** (`ingest/reviewerDashboard.test.ts`): one change, the R20a line. The bare `await acceptExisting(…q2)` becomes
    `rejects.toBeInstanceOf(DashboardQuoteConflict)`. The money assertions are unchanged.
  - **upload** (`services/reviewerUpload.test.ts`): the two R20a/R20b changes.
    - The concurrent repro expects `rejects.toMatchObject({statusCode:409})`.
    - Repro 1's `expect(mockRefund).toHaveBeenCalledTimes(1)` becomes `expect(ledger).toEqual([])`, row still `pending`, and the refund
      not called.
    - The added transaction mock counts debits **only on commit** (`commit: ledger.push(...tx.debits)`), so rollback is modelled as
      R20b required.
- **Non-`review:` cases** that the reviewer's fixtures duplicated from the existing suites now live only in their original suites,
  updated for the rulings. For example, `widgetBilling`'s old "chargeWidgetAnswer debits" became "keeps the reservation" (R19.5). The
  reviewer confirms those updates are faithful.
- **R22 reach (builder):**
  - the in-flight-only failure guard is also on `cacheImportWorker`'s own failure write, and on the direct failure writes in
    `documentProcessor` and `urlContentProcessor`;
  - both in-repo producers already send `timestamp`, so there is no producer change.
- **Not rerun by me:** the bar and the repro run; those are the reviewer's.

### §8.4 P3 rework 2 `94fb003` (planner record, read-only, 2026-10-22 15:5xZ)

**Re-review at `78e5a3e`** (`docs/review/issue-34-p3/02-rereview-reviewer.md`):
- The original 8 repros pass, and the R20a/b/c edits were confirmed faithful.
- The full bar is green: 2502 / 13 / 0, lint 0 / 1102, tsc and build 0, shim 78/78.
- **Three new blockers:**
  1. **The failure write didn't pin the attempt.** A time-of-check/time-of-use race: the `UPDATE … WHERE` checked only id + status, so
     attempt A's late failure could fail a new attempt B.
  2. **`final:false` interim writes could set a completed row back to `processing`.**
  3. **R19 over SSE:**
     - the release listened on `req` `close` after the request had already completed, so a real client disconnect never released;
     - a logging error after `done` refunded a delivered answer.
- **The real-Postgres proof (the lead's clearance gate) did not run:** the Docker daemon was unavailable. **It remains a gate.**

**Rework 2 at `94fb003`:** `78e5a3e` is an ancestor; one commit, 19 files (+937/−146), with no migration and no dependency change.
- **(1)** Each upload and content status write is pinned to the attempt it read (`status` + `processing_started_at` in the `WHERE`), and
  the refund uses the identity read alongside the failure, never a re-read. Video failures are pinned to the ingest job read, and
  `onVideoTerminal` refunds that job.
- **(2)** Progress and retry writes only touch in-flight rows.
- **(3)** The widget fee is kept at `done`, and an abort is detected through the **response's** `close`.
- **Builder's extra fix, accepted under the R22 rules:** `updateContentSourceStatusFromVideo` (YouTube widget content on the
  transcriptor's video path) wrote `final:false` as `failed` and never refunded paid failures. Both are now handled as R22 says. No new
  ruling is needed.
- **Not verified by me:**
  - the reviewer's new repros (`02-reviewer-attempt-race`, `02-reviewer-sse`), which run in the reviewer's next round;
  - the real-Postgres proof (gate).

### §8.5 P3 reviewer clearance and artifacts (planner record, 2026-10-22 15:5xZ)

- **Cleared by review-reviewer at `94fb003`,** round 3. The artifacts are committed docs-only at `ef28f2c`: 20 files under
  `docs/review/issue-34-p3/`, covering rounds 01–03. `94fb003` is an ancestor of `ef28f2c`, and nothing outside that folder changed.
- **Gates, run by the reviewer at `94fb003` with the exclusive slot, sequentially:**
  - lint: 0 errors / 1102 warnings;
  - jest: 2532 passed / 13 skipped / 0 failed (156 suites, 1 skipped);
  - tsc and build: 0;
  - shim: lint/build 0, 78/78;
  - widget-vanilla build: 0.
- All 8 round-1 and 6 round-2 reviewer repros pass. The round-2 blocks are byte-identical to the saved fixtures; the round-1
  R20a/b/c edits are as ruled.
- **Real-Postgres proof** (one disposable `postgres:15`, a fresh `init.sql`, this head's compiled services; Pub/Sub a local counter, Redis
  quotes a local fake). All five groups passed:
  1. **R19:** with 98¢ seeded, 100 concurrent admissions give exactly **one** 2¢ charge and 99 refusals, for a total of **exactly
     $1.00**, an overshoot of 0.
  2. **A release run twice:** true, then false; the net is back to 98¢.
  3. **R20c:** while the first upload's claim is held, a second quote gets **409 at once (SKIP LOCKED)**; after release there is one
     debit and one publish.
  4. **R22:** in real `UPDATE`s, stale attempt A affects 0 rows once B is claimed, and an interim write affects 0 rows after completion.
  5. **R20b:** a claim `UPDATE` failed by a trigger leaves the row eligible, with no committed debit and no publish.

  A harness seed bug (a non-existent column) was fixed and the proof was rerun in full. It was not a product finding. The container
  was removed.
- **Not verified, by the reviewer or by me:**
  - live worker delivery, paid model calls, and live deploy behaviour;
  - the R22 clock-skew residual, accepted, with its follow-up proposed to the owner.
- **Deploy (the lead's), with these gates:**
  - **the landing copy deploys before or with P3** (§7.8; the frontend is cleared at `28aef06`);
  - **the R16 pre-deploy checks** on the four young lock packages (§7.10);
  - **the owner's screenshot review and deploy word;**
  - shim 0.2.4 is code only, and publishing it needs the owner.

## §11 P3 cleared; lead's independent run and R16 supply-chain check (2026-10-22 ~16:2xZ)

- The reviewer cleared round 3 at `94fb003` (artifacts `ef28f2c`, docs-only): 8+6 regressions pass, and the real-Postgres proof passes 5/5 (cap exact at $1.00, release once, SKIP LOCKED 409, attempt-pinned writes, rollback on claim failure).
- The lead's run at `94fb003` in a throwaway worktree: eslint 0 errors / 1102 warnings (bar 1103); tsc 0; jest 156 + 1 skipped suites, 2532 passed / 13 skipped / 0 failed; `npm run build` 0, with `dist/services/uploads/mediaDurationWorker.mjs` present; mcp-shim jest 78/78. No migration.
- R16 check (npm, 2026-10-22). None is deprecated; each is still the latest release; the maintainers are unchanged:

  | Package | Published | Age | Maintainer |
  |---|---|---|---|
  | music-metadata 12.2.3 | 10-18 | 3 days | borewit |
  | strtok3 10.6.2 | 10-18 | 4 days | borewit |
  | file-type 22.2.0 | 10-14 | 7 days | sindresorhus |
  | @tokenizer/inflate 0.5.1 | 10-13 | 8 days | borewit |

  `npm audit --omit=dev` at `94fb003`: 28 (1 critical, 9 high, 18 moderate), identical to live `c9c85be`; none names these four (GitHub #39).
- The deploy waits on the owner's screenshot check and word. It ships together: api-service at `ef28f2c`, mcp-shim 0.2.4, and the landing frontend at `fa1b80e` (copy cleared at 28aef06). Registry 0.2.4 is a separate owner word.

## §12 P3 deployed (lead, owner's word "deploy #34 P3", 2026-10-22 16:22–16:25Z)

- Built from rag-widget `ef28f2c` (= cleared `94fb003` plus docs) and landing `fa1b80e` (copy cleared at `28aef06`), `linux/amd64`, in throwaway worktrees.
- Rollback tags on the host, `:pre-issue34p3`:
  - api-service `sha256:3b9d9f71b1b0…`
  - frontend `sha256:7787cfd819de…`
  - mcp-shim `sha256:fb7c7a9f3ef4…`
- **Incident during the build:** the Mac's disk filled (119 MB free); Docker went read-only and the mcp-shim and frontend builds failed. Nothing reached the host.
  - Cause: 156 stale Chrome `code_sign_clone` copies (temp, `/private/var/folders/…/X/com.google.Chrome.code_sign_clone`, 219 GB apparent).
  - The owner approved deleting them; mostly APFS-shared blocks, so only about 3–4 GB was freed.
  - Docker was restarted and all three images rebuilt.
  - The disk is still at 99% (about 3.3 GB free); owner follow-up.
- Rolling restarts with no migration: api-service, then frontend, then mcp-shim. Live images:
  - api-service `sha256:950f78d8ba9a…`
  - frontend `sha256:f0544637b96a…`
  - mcp-shim `sha256:b97aef27fd10…`
- Pre-push image checks:
  - the api image has `dist/services/uploads/mediaDurationWorker.mjs` and music-metadata 12.2.3
  - the frontend image has "Pay as you go" and no "free during early access"
- Live checks:
  - llmexpert.io `/` serves "Pay as you go", "New accounts start with $5" and "per message, paid by the site owner", with no $49/$149
  - `/api/billing/config` 200
  - MCP `serverInfo.version` "0.2.4"; the `add_source` description carries the price and the 402
  - api-service logs show 0 errors in the first 3 minutes
- Not verified live (would need real spend or traffic):
  - a widget answer debiting its owner $0.02, and the cap pause
  - a charged dashboard import and add_source
  - an upload refusal

  These are covered by the reviewer's real-Postgres proof and the suites; the first real events will show in the ledger (`widget_fee`, ingest debits) and the `upload_duration_unreadable` log.
- openapi-v1.yaml: `addSource` documents the charge and the `402` (status still `202`).
- Local Docker hygiene: about 4.4 GB inside the Docker VM (build cache 3.23 GB, images about 1.1 GB, volumes 0.1 GB). Docker.raw does not shrink on the host on its own.
- Registry 0.2.4: not published (separate owner word). The branches are not pushed: rag-widget `feat/issue34-p3-charging` @ `ef28f2c`, landing `feat/issue34-landing-copy` @ `fa1b80e`.
