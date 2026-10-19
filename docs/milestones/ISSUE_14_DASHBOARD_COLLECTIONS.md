# Issue #14 — dashboard: API collections as their own section (rag-widget only)

Packet lead → planner, 2026-10-19 14:40Z. GitHub issue randallgann/llmexpert-platform#14. Repo: rag-widget `main` @ `7dad2c1`.
Scope: **rag-widget/ only** (dashboard API + views + tests + SPA fallback + both ingress files). Not chat-copilot, not the
transcriptor, no change to the `/v1` controllers or `openapi/openapi-v1.yaml` (the lead owns the contract; nothing changes there).
Hard stops per CLAUDE.local.md. Host resource rule in force (one heavy verify at a time; ask the lead for the slot).

## 0. Intent (lead)

Owner, 2026-10-19: rows titled `Transcription 2026-10-17T…` (collections created by the keyed API tests, `channels.kind = 'collection'`,
migration 015 façade) show up in the dashboard channel list. **Owner decision: do not hide them; show them as separate things.**

Done when (from the issue):
- the dashboard channel list (`GET /api/channels`, `channelController.ts:93` `Channel.findAll`) returns only `kind = 'channel'` rows;
- a Collections view lists the signed-in user's `kind = 'collection'` rows: title, created, sources (count), ingest job status
  (`IngestJob` model), price paid / credited (the job's `price_usd` / `credited_usd` as the `/v1` job shape exposes them), query count
  (from the usage/token-transaction records the `/v1` query path writes — planner to confirm the source);
- unit tests on both queries (channel list excludes collections; collections list is per-user and kind-filtered);
- `/v1` lists unchanged (regression test or an existing test cited);
- new dashboard page rules (rag-widget/CLAUDE.md): `src/views/App.tsx` route, `src/app.ts:397` SPA fallback list, both ingress files
  (`kubernetes/ingress.yml`, `kubernetes/overlays/production/ingress-prod.yaml` — CRLF file, keep line endings).

Planner: baseline (lint, jest with `--maxWorkers=2`, slot from the lead), investigate the surfaces, then a short phase plan
(expect one phase, two at most: P1 API filter + collections endpoint + tests; P2 view + routing + ingress). Any choice that
changes what a collection *is* (model, migrations, Qdrant) is out of scope: escalate, don't improvise.
Deploy is an api-service image (dashboard is served by it) + applying the rendered Ingress object only; lead does it on the owner's word.
