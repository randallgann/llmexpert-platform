# T1 deploy checklist (Transcription API: collections, any-URL ingest, metering)

Prepared by intake-lead 2026-10-16. All four T1 phases are code-complete, reviewed and closed
(see `T1_BASELINE.md` sections 7, 10, 13, 15). Nothing has been pushed, merged or deployed.
Every step below is the human's to run; the rig does not deploy.

## What ships

One image: `api-service` (the dashboard bundle is built into it by webpack, so P4's UI ships in the
same image; there is no separate frontend build for this change).

| Phase | Branch | Head (code) |
|---|---|---|
| P1 schema + URL resolver + pricing | `feat/t1-schema-resolver-pricing` | `f4e0a97` (`59ada13`) |
| P2 ingest jobs + metering | `feat/t1-ingest-metering` | `8a40ba4` (`a7dbed7`) |
| P3 `/v1` collections, quote, transcribe, jobs | `feat/t1-collections-api` | `9d81600` (`c8cd43d`) |
| P4 Developer API keys on `/settings/account` | `feat/t1-developer-keys` | `334acb5` (`a97c8cc`) |

Integration branch: `release/t1` = `main` + P3 (which contains P1 and P2) + P4. The lead proved this
merge in a throwaway worktree: no conflicts; `npx jest --ci` 1168 passed / 13 skipped / 0 failed;
lint 0 errors / 1168 warnings (= baseline). **`release/t1` head: `0863726`** (13 commits over `main` `74c9aa9`; builder's independent run on it: 1168 passed / 0 failed, lint 0 / 1168, build exit 0).

Migrations: `015_collections_ingest_jobs.sql`, `016_token_transactions_ingest.sql` (both idempotent,
mirrored in `init.sql`, validated in throwaway Postgres in both orders by builder and reviewer; `.down.sql`
present for each). Both are additive: the previous image keeps working against the new schema.

Not changed, no action: APISIX (routes `/v1/*` wildcard, forward-auth is in the api-service image),
ingress (`/v1` prefix already routed), transcriptor, chat-copilot, Qdrant collections.

Pricing defaults are compiled in: standard $0.10/min, whisper $0.25/min, collection query $0.05 flat.
Env overrides exist (`PRICE_INGEST_STANDARD_USD_PER_MIN`, `PRICE_INGEST_WHISPER_USD_PER_MIN`,
`PRICE_QUERY_USD`, `INGEST_*` limits, `INGEST_QUOTE_TTL_SECONDS`) but none is required for this deploy.

## Steps

```bash
export KUBECONFIG=~/.kube/llmexpert-k3s
cd /Users/rgann/source/llmexpert-platform/rag-widget
git checkout release/t1 && git log --oneline -1          # expect 0863726

# 1. Build (Docker Desktop running; amd64 required from the Mac)
docker build --platform linux/amd64 -t llmexpert.local/api-service:latest .

# 2. Record the current image for rollback, then push + restart
kubectl -n rag-widget get deploy api-service -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
scripts/production/k3s-push-image.sh llmexpert.local/api-service:latest api-service

# 3. Migrations run in the run-migrations init container on pod start. Verify:
POD=$(kubectl -n rag-widget get pod -l app=api-service -o jsonpath='{.items[0].metadata.name}')
kubectl -n rag-widget logs "$POD" -c run-migrations | tail -5          # "Migrations complete."
PG=$(kubectl -n rag-widget get pod -l app=postgres -o jsonpath='{.items[0].metadata.name}')
kubectl -n rag-widget exec "$PG" -- psql -U postgres -d youtube_rag -c \
  "SELECT * FROM schema_migrations ORDER BY 1 DESC LIMIT 3; \d ingest_jobs" | head -40
```

## Live checks (the plan's T1 verification)

Use a fresh key. Either mint one in the dashboard (this is the P4 check) or seed one per the
`vultr-testing-deploy` memory recipe. Replace `$KEY` and `$H` (`https://llmexpert.io/v1`).

1. **P4 dashboard.** Log in, open `/settings/account`, find "Developer API keys", mint a write-scope,
   all-collections key. Expect: key shown once; `programmatic_api_keys` row with `scopes` containing
   `write` and `all_channels=true`; an `issue` audit row. (Nobody ran this in a browser pre-deploy.)
2. **Quote is free and exact.**
   `curl -s -H "X-API-Key: $KEY" -X POST $H/quote -d '{"url":"https://youtu.be/<short video>"}'`
   Expect 200 with `quote_id`, `billed_minutes = ceil(duration/60)`, `price_usd = minutes × 0.10`,
   no wallet change.
3. **One-shot transcribe, one video + an `@handle` with `max_videos_per_channel: 3`.**
   `POST $H/transcribe` body `{"url":"…","channel_url":"https://www.youtube.com/@<handle>","max_videos_per_channel":3,"quote_id":"<from 2 if same sources>"}`
   Expect 202 `{job_id, collection_id, status: queued, videos.accepted ≤ 4, price_usd}`.
   **Debit equals quote:** `token_transactions` row `transaction_type='ingest'`, `ingest_job_id` set,
   `api_key_id` set; USD value = `price_usd` (tokens = ceil(micros / (0.316 × 1000))).
4. **Idempotent replay.** Repeat the exact transcribe call with the same `Idempotency-Key` header: same
   `job_id` and `collection_id`, no second debit, no second collection.
5. **Job completes only when queryable.** Poll `GET $H/jobs/{job_id}`. It must stay `processing` until
   the memory import finishes, then `completed` (or `partial` with `credited_usd > 0` if a video failed).
   Caveat: the Webshare proxy pool is free-tier (~30 proxied downloads/month, half the IPs hit the bot
   check), so a `partial` here is a proxy failure, not a T1 bug; it exercises the refund path.
6. **Cross-channel citations.** `POST $H/collections/{collection_id}/query` `{"query":"…"}`. Expect 200,
   citations from both the single video and the handle's videos, `usage.fee_usd = "0.05"`, a
   `consumption` transaction of 0.05 USD and **no** token-multiplier charge for this call.
7. **Forced failure credits back.** Either observe a `partial` from step 5, or add a video that will fail
   (e.g. a region-locked id); expect `credited_usd` on the job, a `refund` transaction, wallet restored
   for that video's share, and never a refund larger than the debit.
8. **402 path leaves nothing behind.** With a key whose `token_budget_period` is tiny (seed per memory
   recipe), `POST $H/transcribe` → 402 problem+json with `quote_id, price_usd, price_usd_micros,
   billed_minutes`; no new `channels` row, no `ingest_jobs` row, no debit.
9. **Usage.** `GET $H/usage` → `ingest {jobs, billed_minutes, price_usd, credited_usd}` matches steps
   3–7; `tokens_consumed` includes the ingest debit net of refunds.
10. **Existing surface unchanged.** `GET $H/channels` lists only `kind=channel` rows (no collections);
    `POST $H/query` on an existing channel still bills by tokens; dashboard channel pages unaffected.
11. **Console.** Browser console clean on `/settings/account`; api-service logs show no stack traces
    during the above.

## Rollback

`scripts/production/k3s-push-image.sh <previous image from step 2> api-service`. The schema can stay
(additive). Only if the schema must go too: apply `016_*.down.sql` then `015_*.down.sql` by hand via
psql; that drops `ingest_jobs` and any jobs created during the test.

## After

Tell intake-lead the result (pass/fail per check, SHA deployed). The lead records it in the plan's
status table and `T1_BASELINE.md`. Then merge `release/t1` into `main` and push (human; the rig does
not push), and the lead merges `docs/t1-in-progress` in this repo.

## Result (2026-10-17)

Deployed by intake-lead on the owner's instruction: `release/t1` @ `0863726`, migrations 015/016 applied,
rollback image `llmexpert.local/api-service:pre-t1` kept on the node. Checks 1–6 and 8–11 passed (check 1 run by the
owner in a browser 2026-10-17); check 7 (refund on failure) was not verified live. Full table: `T1_BASELINE.md` §16.
