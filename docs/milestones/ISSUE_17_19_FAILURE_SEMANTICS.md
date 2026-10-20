# Issues #17 + #19 — failure semantics: worker ack/nack and refund timing (transcriptor + rag-widget)

Packet lead → planner, 2026-10-20 01:20Z. GitHub randallgann/llmexpert-platform#17 and #19 (one packet: the fix is one contract
between the worker and the billing side). Repos: youtube-video-transcriptor `main` @ `c0c762e` (`cloud-vm-processor.py` message
handling + tests), rag-widget `main` @ `e73fa05` (the ingest result handler and refund path in `src/services/ingest/` and
`src/services/billing/tokenTrackingService.ts` + tests). Nothing else; no migration unless the planner proves one is needed (escalate).
Hard stops per CLAUDE.local.md; host resource rule (one heavy verify at a time, slot from the lead).

## 0. Intent (lead)
Two live observations from the 2026-10-19 batch:
- **#17**: on a retryable download failure the worker publishes `status=failed` and leaves the message leased (neither ack nor
  nack, `cloud-vm-processor.py:1748`); with `FlowControl(max_messages=10)` ten poisoned messages held every slot and the worker sat
  idle with 308 videos queued until a restart.
- **#19**: api-service refunds the video the moment it sees that `failed` result (`tokenTrackingService.ts:468-495`); the message was
  later redelivered and succeeded, so ten videos (164 billed minutes, $16.40) were delivered free and the job reads 119/119 with a credit.

Done when: (1) a retryable failure **nacks** so the slot frees and Pub/Sub retries with backoff; a bounded attempt count (dead-letter
or the worker's own counter) makes the last failure **final**; (2) the worker's result distinguishes `failed` (final) from
`retrying` (or carries `final: true/false`), and api-service refunds **only on a final failure**, never on an interim one; (3) a
video that fails once and succeeds on redelivery is charged exactly once and shows as completed with no credit; (4) a video that
fails finally is refunded once (idempotent as today) and stays failed; (5) tests on both sides (worker: ack/nack decision table;
api-service: result handler for interim vs final); (6) the ingest job's `videos_failed`/`credited_usd` reflect final outcomes only.
Backward compatibility: the deployed worker and api-service roll separately; the result shape must be tolerated by the old consumer
(additive field), and the planner states the deploy order.
Deploy = transcriptor image + api-service image (lead, owner's word); live check = force one retryable failure (e.g. a private
video id) and one redelivery, watch the ledger.
