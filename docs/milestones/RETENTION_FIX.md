# RETENTION_FIX — the x402 retention sweep cannot delete payer collections that have chat sessions

Owner approved the cascade fix (Slack 2026-12-17 20:15Z). The hourly sweep (`src/services/x402/x402RetentionSweep.ts`,
`X402_RETENTION_DAYS` 30) deletes stale payer collections through `channelService.deleteChannel` and has failed every hour since at
least 2026-12-14 on channels `d7a35b6c-a71a-4c4e-abdc-901c74cad8b3` and `8535f901-95e9-4f38-b777-796bc473a5ed` (`docs/ops/USAGE_WATCH.md`:
"Failed to delete channel ... new row for relation "chat_sessions" viol..."). About 60 error lines a day, no user impact.

## §1 Plan (planner, 2026-12-17, read-only; anchors at rag-widget `origin/main` c40655d)

### 1.1 Facts: it is the CHECK constraint, not the foreign key

- `chat_sessions.channel_id` already has `ON DELETE SET NULL` (`database/init.sql:278`, since commit 16868b6, 2026-01-20, so production
  was created with it). A foreign-key failure would read "update or delete on table "channels" violates foreign key constraint".
  **"new row for relation "chat_sessions" violates ..." is Postgres's wording for a CHECK violation.** The one CHECK on the table is
  `chat_session_context_check` (`init.sql:294`): `channel_id IS NOT NULL OR widget_id IS NOT NULL`. Deleting the channel sets
  `channel_id` to NULL on each of its sessions; a channel chat has no `widget_id` (`chatSessionController.ts:49` creates sessions with
  `channelId` only), so the SET NULL produces a row that fails the CHECK, and Postgres aborts the DELETE on `channels`.
- **Everything else cascades.** `chat_messages.chat_session_id` is `ON DELETE CASCADE` (`init.sql:300`); the one other reference to
  `chat_sessions` (`init.sql:350`) is `ON DELETE SET NULL` with no CHECK; `videos`, `widgets`, `talk_metadata`, `collection_query_events`
  and the rest cascade from `channels` (`init.sql:97, 149, 488, 1033, 1180, 1369, 1406, 1555`).
- **The same defect blocks every dashboard channel delete that has chat history**, not only the sweep: `deleteChannel`
  (`channelService.ts:565`) ends in `channel.destroy()` with no session handling, so a user deleting a channel they have chatted with gets
  the same error as a 500. And the mirror case: `widget_id` is also `ON DELETE SET NULL` (`init.sql:279`), so deleting a widget whose
  sessions have no `channel_id` (widget chats) fails the same CHECK. Neither is verified live; both follow from the schema.
- The sweep catches per channel and continues (`x402RetentionSweep.ts:76-78`), so the two rows retry every hour and nothing else is held up.
- The sweep's unit test mocks `deleteChannel` entirely (`x402RetentionSweep.test.ts:8-10`), so a constraint failure cannot be reproduced
  there; the reproduction belongs in the migration's Docker validation, where the real constraint runs.
- Migration numbering: `023_eval_fix_1` is the last on `main`; `scripts/validate-migration-023.sh` is the pattern (disposable postgres:15,
  never a real DB). TALKS_INGEST_AGENT P1 had planned 024; it moves to 025 (its doc is corrected in this same commit).

### 1.2 Mechanism: ON DELETE CASCADE on the channel FK (R1); the widget FK too (R2, lead confirms)

| option | effect | verdict |
|---|---|---|
| (a) `channel_id` FK → `ON DELETE CASCADE` | sessions and, through the existing cascade, their messages go with the collection; fixes the sweep and the dashboard delete in one DDL change; no code | **chosen** |
| (b) `ON DELETE SET NULL` (today) + drop or widen the CHECK | leaves orphan sessions with neither context, which the UI cannot open and nothing cleans | no |
| (c) sweep or `deleteChannel` deletes sessions first in code | works, but every delete path must remember it (the widget delete would not), and `deleteChannel` runs without a transaction | not as the fix; not needed as belt-and-braces once (a) holds |

- **R1 Migration `024_chat_sessions_cascade.sql`:** replace the `channel_id` FK action with `ON DELETE CASCADE` (keep `ON UPDATE CASCADE`).
  Idempotent: look the constraint up by table and column in `pg_constraint` (the inline FK has the default name
  `chat_sessions_channel_id_fkey` in a fresh `init.sql` database, but production's name is read, not assumed) and skip when `confdeltype`
  is already `c`. One `DO $$ ... $$` block: drop the found constraint, add the new one. `init.sql:278` changes to `ON DELETE CASCADE`
  (mirror, same commit). `.down.sql` restores `ON DELETE SET NULL` the same way.
- **R2 The `widget_id` FK** (`init.sql:279`) has the same latent failure for widget deletes. Recommended: the same migration cascades it
  too (a widget's sessions are the widget's). The owner approved the fix for the sweep; **the lead confirms R2 with the owner before the
  builder includes it**; the builder builds R1 either way and lands R2 as a second commit on the same branch if confirmed.
- **R3 No code change to the sweep or `deleteChannel`.** They are correct once the schema lets the delete through. One log improvement is
  allowed: the sweep's error line includes the Postgres constraint name when present (`error.original?.constraint`), so the next such
  failure is diagnosed from the usage tick. Optional; the builder may skip it.
- **R4 Validation, `scripts/validate-migration-024.sh`** (copy of 023's): disposable postgres:15 both orders: (i) fresh `init.sql` then the
  runner replaying 001..024 (the 020 replay note in memory applies: record 001..023 first as 023's script does); (ii) `init.sql` as of
  c40655d plus 024. In each order a fixture proves the defect and the fix: insert a user, a channel, a chat session with `widget_id NULL`
  and one chat message; **before 024** `DELETE FROM channels WHERE id = ...` must fail with `chat_session_context_check`; **after 024** the
  same DELETE succeeds and `SELECT count(*) FROM chat_sessions` and `chat_messages` for it are 0. Run the down migration, repeat the
  failing DELETE, run 024 again (idempotency). Under R2 the same with a widget session and a widget delete.
- **R5 Tests (jest `--maxWorkers=2`):** the sweep suite gains one case for the R3 log line if built; `nameGuardrail.test.ts` and the
  channel service suites must stay green (no behaviour change expected). The Docker fixture (R4) is the reproduction; the brief's "unit
  test reproducing the FK failure" is honoured there, because a mock cannot raise a real constraint.
- **R6 Scope** (branch `feat/retention-fix` off rag-widget `origin/main` c40655d): `database/migrations/024_chat_sessions_cascade.sql`,
  `.down.sql`, `database/init.sql` (lines 278, and 279 under R2), `scripts/validate-migration-024.sh`, optionally
  `src/services/x402/x402RetentionSweep.ts` + its test (R3). Nothing else. Bar per CLAUDE.local.md: tsc 0, eslint 0 errors / no new
  warnings, full jest no new failures, the validation script green in both orders, on the lead's slot; the throwaway container removed.
- **R7 Deploy and done (lead, owner's word):** the migration runs in the api-service init container at deploy (`node dist/database/migrate.js`).
  Done when: the next hourly sweep logs "deleted payer collection" for both ids; the following 8 h usage tick shows 0 "Failed to delete
  channel" lines; the lead's read-only psql shows 0 `chat_sessions` rows for the two ids; and the Qdrant collections for the two payers
  are gone (the sweep is the one Qdrant delete the rig writes, through `deleteChannel`'s cleanup). Rollback: the image tag plus
  `024_*.down.sql` through the runner's rollback; the down migration restores SET NULL and the two channels stay until the fix returns.
- **R8 For the lead to fetch (read-only) and paste into §2:** the full error line from `kubectl logs` once, to confirm the constraint name
  is `chat_session_context_check`. If it names an FK instead, stop and send it back to the planner before the builder starts.

### 1.3 Not verified here
- The live constraint name and the exact error text beyond "new row for relation "chat_sessions" viol" (R8).
- That a dashboard channel delete with history fails today (follows from the schema; the lead can confirm from any past "Failed to
  delete channel" line for a non-payer channel, or leave it as the explanation of why the fix is wider than the sweep).
- Whether the two payer collections still have Qdrant collections to clean (the cleanup logs and continues either way).

## §2 Lead record

- **R8 (2026-12-17 20:20Z), the full error lines from the api-service log, one hourly pair, verbatim:**
  `2026-12-17 19:28:06 error: Failed to delete channel 8535f901-95e9-4f38-b777-796bc473a5ed new row for relation "chat_sessions" violates check constraint "chat_session_context_check"`
  `2026-12-17 19:28:07 error: Failed to delete channel d7a35b6c-a71a-4c4e-abdc-901c74cad8b3 new row for relation "chat_sessions" violates check constraint "chat_session_context_check"`
  Each is preceded by `error: x402 retention sweep: could not delete payer collection` and `info: Starting channel deletion` / `Cleaning up kernel resources for channel …`. No FK is named; §1.1's diagnosis stands. R1 is a go.
- **R2:** asked of the owner 20:21Z ("widgets too" / "channels only"); pending. The builder starts R1.
- **Lead ruling R9 (20:46Z), the full-jest failure:** the reviewer's full run on `1fd91b6` failed once at `rateLimiter.test.ts:111` (429 expected, 200 received). Reproduction by the builder: 8 full runs on `1fd91b6` (rateLimiter green in all 8; one unrelated failure in `v1Api.test.ts:684/845`, 404s), 6 full runs on base `c40655d` clean, `rateLimiter` ×30 and `v1Api` ×20 isolated clean. The diff is SQL plus one log line in the sweep's catch and cannot reach either suite; the library mechanism for a 200 on the 11th hit needs a 60 s wall-clock gap inside one test. Ruling: `1fd91b6` is judged on its diff and its own green full run (builder) plus the reviewer's otherwise-green run; the two suites' nondeterminism is pre-existing and gets its own test-only row (TEST_FLAKES: make `rateLimiter.test.ts` and `v1Api.test.ts` independent of wall clock and worker load). Not a flake dismissal: the cause is unknown and is being pursued, outside this fix.
- **R2 answered (owner, Slack 2026-12-17 21:56Z): "yes widgets too."** Migration 024 cascades `chat_sessions.widget_id` as well; the builder adds the entry on `feat/retention-fix`, reruns the migration validation and the bar, and the reviewer re-reads. The owner also asked whether such failures should be logged so they do not fail silently; that is the OBSERVABILITY packet (the sweep already logs; what was missing is anything that tells a person).

### §2.3 Deployed (lead, owner's "deploy retention" 23:22Z)

- rag-widget `main` = `b77ec7e` (feat/retention-fix b76faec rebased onto d1dc33b + 3bdcfd6, manifests-only base change; gitleaks clean). Rollback tag `llmexpert.local/api-service:pre-retention-fix` = `3826b28079a2` on the node.
- Build note: two builds from the `rag-widget-retention` worktree failed in buildkit ("cannot replace to directory .../cachemounts/.../node_modules with file"): the worktree's `node_modules` is a symlink to the main tree and the worktree had no `.dockerignore` checked out at that path, so `COPY . .` copied the symlink over the cache mount. Built instead from `git archive b77ec7e` into a clean directory. Rule for next time: build images from a clean export or the main checkout, never from a symlinked worktree.
- Rollout 23:38Z: pod `api-service-65d84676b7-68gv4` Running; migration `chat sessions cascade` applied 23:38:39Z by the startup runner; live `chat_sessions_channel_id_fkey` and `chat_sessions_widget_id_fkey` are now `ON DELETE CASCADE` (read from pg_constraint). Verification of the hourly retention sweep: next tick after 00:00Z 2026-12-18 should log success with no `chat_session_context_check` error (the usage watch's 03:08Z tick reads it).
- Docker cleanup after the deploy 23:40Z: rmi api-service:latest, builder prune, image + volume prune; reclaimed 0 MB by df (the builder prune had already run during the failed-build diagnosis; 4 GB free). Transcriptor :optimized image kept for the R3 push.
