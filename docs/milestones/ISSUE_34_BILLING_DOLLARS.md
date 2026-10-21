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

## §1 Planner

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
