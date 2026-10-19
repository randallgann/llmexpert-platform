# Issue #15 — /v1 query usage loses the prompt/completion split (chat-copilot agent path)

Packet lead → planner, 2026-10-19 22:30Z. GitHub randallgann/llmexpert-platform#15. Repo: chat-copilot `main` @ `abd85ce`.
Scope: **chat-copilot `webapi/Agents/ChatCopilotAgent.cs`** (+ its tests). rag-widget unchanged: it already maps
`metaPromptTemplate → input_tokens` and `responseCompletion → output_tokens` (`widgetService.ts:332`), and charges on the sum.
Hard stops per CLAUDE.local.md; host resource rule (dotnet build/test is a heavy verify: ask the lead for the slot).

## 0. Intent (lead)
`ChatCopilotAgent.cs:409` persists `TokenUsage["responseCompletion"] = promptCount + completionCount` and no prompt key, so `/v1`
reports `input_tokens 0, output_tokens = total` (observed live: 2207 for a ~50-token answer). Done when: the bot message's
`TokenUsage` carries `metaPromptTemplate = promptCount` and `responseCompletion = completionCount` (the frontend's existing key
convention; the sum rag-widget charges on is unchanged), a unit test pins the two keys, and a live keyed query reports a non-zero
`input_tokens` with `output_tokens` near the answer length. Do not touch RecordTurn/OBS-03 locals beyond what the split needs.
Deploy = chat-copilot-webapi image (scale 0 → 1), rollback tag `pre-issue15`, by the lead on the owner's word.

## 1. Baseline (planner, 2026-10-19 23:05Z)

chat-copilot `main` @ abd85ce = `origin/main` (verified after fetch). abd85ce is the docs-only review-artifact commit on top of
d2934ef, whose numbers the lead recorded in ISSUE_13 §11: build 0 errors / 564 warnings, tests 84 passed / 1 skipped / 0 failed
(`integration-tests/ChatCopilotIntegrationTests.csproj`, xunit, in-process). Reused as this issue's baseline; no dotnet run from the
planner's seat (host rule). Bar: 0 errors, no new warnings over 564 (new code trips analyzers: diff against a base build, see the
memory note), 0 failing, no new skips.

## 2. Investigation (planner, read-only)

- **The write.** `webapi/Agents/ChatCopilotAgent.cs:393-416`: the final streaming delta's `Metadata["Usage"]` is read by reflection into
  `promptCount` (`InputTokenCount` → `PromptTokenCount` → 0) and `completionCount` (`OutputTokenCount` → `CompletionTokenCount` → 0).
  When either is > 0 it sets `botMessage.TokenUsage = { ["responseCompletion"] = promptCount + completionCount }` (`:407-410`), then
  the OBS-03 locals `promptTokens = promptCount; completionTokens = completionCount` (`:413-414`), which `RecordTurn` consumes at
  `:442`. The comment at `:405-406` says it follows the `ChatPlugin.GetTokenUsages` convention; it does not: that convention is two keys.
- **The convention.** `TokenUtils.SemanticFunctions` (`webapi/Plugins/Utils/TokenUtils.cs:26-27`): `SystemMetaPrompt → "metaPromptTemplate"`,
  `SystemCompletion → "responseCompletion"`. The legacy path (`ChatPlugin.cs:640-660`) emits `metaPromptTemplate` from the kernel
  arguments and `responseCompletion = TokenCount(content)`: prompt and completion are separate keys there.
- **The consumer.** On the agent path `ChatController.cs:179-196` returns `AskResult.Variables = contextVariables`, which carries no
  `tokenUsage` entry (only the legacy `ChatPlugin.cs:236` writes that variable). rag-widget's immediate read at `widgetService.ts:325-333`
  therefore yields 0/0 on the agent path, and `fillFromPersistedMessage` (`widgetService.ts:465-483`) fetches the persisted bot message
  and maps `usage.metaPromptTemplate → promptTokens`, `usage.responseCompletion → completionTokens` (`widgetService.ts:555-557`).
  That is the live path behind the owner's observation (`input_tokens 0`, `output_tokens = total`). `v1QueryService.ts:193-195` charges
  on `inputTokens + outputTokens`, so the sum, and the charge, are unchanged by the split. The packet's cite of `:332` is the
  immediate-response read; the agent-path read is `:555-557`, same keys. No rag-widget change.
- **Existing test.** `integration-tests/AgentStreamingRelayTests.cs:210-267` (`Streaming_CapturesTokenUsageMetadata_OnFinalDelta`)
  drives `StreamAgentResponseAsync` with a `FakeUsageMetadata(promptCount: 42, completionCount: 18)` final delta and asserts only
  `TokenUsage.Values.Sum() > 0` ("exact key names vary"). The fixture is exactly what the new assertion needs.

## 3. Decisions

- **D1 (planner):** the fix is the two-key dictionary and nothing else:
  `["metaPromptTemplate"] = promptCount, ["responseCompletion"] = completionCount`. The `promptCount > 0 || completionCount > 0` guard,
  the reflection fallbacks and the OBS-03 locals stay exactly as they are (packet: do not touch RecordTurn/OBS-03 beyond the split).
- **D2 (planner):** a zero count is still written as the key with 0 when the other is > 0 (e.g. a provider that reports only output):
  the consumer treats a missing key and 0 the same (`|| 0`), and two keys always present is the simpler contract for the frontend.
- No ruling needed from the lead; the packet's done-when is met by D1 plus the test. Single phase.

## 4. Phase P1 (single phase) — builder

Branch `feat/issue15-token-split` off chat-copilot `origin/main` abd85ce (fetch first; the shared checkout sits on
`feat/issue13-citation-fields`; check `git branch --show-current` before each commit). Files: `webapi/Agents/ChatCopilotAgent.cs`
and `integration-tests/AgentStreamingRelayTests.cs` only. No rag-widget change.

1. `ChatCopilotAgent.cs:407-410`: replace the one-entry dictionary with the two entries per D1. Fix the comment at `:405-406` to say
   what is now true (two keys, the `TokenUtils.SemanticFunctions` names). Nothing else in the method changes.
2. `AgentStreamingRelayTests.cs:258-267`: replace the sum-only assertion with exact keys from the existing 42/18 fixture:
   `Assert.Equal(42, botMessage.TokenUsage["metaPromptTemplate"])`, `Assert.Equal(18, botMessage.TokenUsage["responseCompletion"])`,
   `Assert.Equal(2, botMessage.TokenUsage.Count)`, and keep one assertion that the sum is 60 (the charge rag-widget makes). Drop the
   "exact key names vary" comment. One new test is optional and welcome: a final delta with `OutputTokenCount` only (prompt 0) yields
   `metaPromptTemplate = 0`, `responseCompletion = n` (D2).
3. **Verify (one slot, ask the lead first; dotnet is heavy):** `dotnet build CopilotChat.sln` → 0 errors, warnings compared against a
   base build of abd85ce (the 564 bar; a new warning in the edited lines is a failure, not noise); then
   `dotnet test integration-tests/ChatCopilotIntegrationTests.csproj` → 0 failed, no new skips, total ≥ 84 passed.
4. **Handoff note:** branch + head, build/test numbers, the warning diff, anything that contradicted this plan.

Deploy (lead, owner's word): chat-copilot-webapi image (scale 0 → 1), rollback tag `pre-issue15`; live: one keyed `/v1` query on a
known collection reports non-zero `input_tokens` and `output_tokens` near the answer length, and the sum matches the token
transaction written for it (the `v1 query on channel <id>` consumption row's `actualTokensUsed`); the two ISSUE_2 §4 phrasings
still cite (the agent path is otherwise untouched).

## 5. Not verified by the planner
- No build or test run here; numbers are the lead's at d2934ef (§1).
- The live observation is the owner's and the lead's; the planner traced the path in source only (§2).
- That the OpenAI .NET SDK usage object on the live provider exposes `InputTokenCount` with a non-zero value is assumed from the
  observed total: if prompt tokens were missing at the source, `metaPromptTemplate` would read 0 after the fix and the live check in
  §4 would show it; that would be a provider/SDK finding, not a reason to change the split.

## 6. P1 handed to review (planner record, 2026-10-19 23:30Z)

Builder report 22:24Z: chat-copilot `feat/issue15-token-split` @ 2ecad64; build 0 errors / 564 warnings; tests 85 passed / 1 skipped /
0 failed (one new); "mutation caught" (the exact-key test fails against the old one-key write). Handed to the reviewer. Not pushed.

Verified by the planner (read-only on 2ecad64): one commit on abd85ce; two files only, `webapi/Agents/ChatCopilotAgent.cs` (+5/−3)
and `integration-tests/AgentStreamingRelayTests.cs`; the agent diff is exactly D1: the one-entry dictionary becomes
`["metaPromptTemplate"] = promptCount, ["responseCompletion"] = completionCount`, the comment now states the two-key convention,
nothing else in the method changed (guard, reflection fallbacks and the OBS-03 locals untouched). Tests: the existing 42/18 case now
asserts `Count == 2`, `metaPromptTemplate == 42`, `responseCompletion == 18`, sum 60; the new
`StreamingOutputOnlyUsageWritesPromptKeyAsZero` asserts `metaPromptTemplate == 0`, `responseCompletion == 25` (D2). No rag-widget
change, as planned. Not verified by the planner: the build/test numbers and the warning diff against the base build (builder's run;
reviewer's and lead's follow, one slot at a time).

**Reviewer (22:25Z):** cleared at 2ecad64, no blocking findings, no implementation edited; two-file diff reviewed against D1/D2 and §4.
Reviewer's run: `dotnet build CopilotChat.sln --no-incremental -m:1` exit 0, 564 warnings / 0 errors (= baseline), warning locations
intersected with the changed lines: zero hits; `dotnet test integration-tests/ChatCopilotIntegrationTests.csproj --no-build -m:1`
exit 0, 85 passed / 1 skipped (the existing MetadataAuditTests skip) / 0 failed. Artifacts committed docs-only by the builder at
a414185 on 2ecad64 (`docs/review/issue-15-p1/01-*`, three files; the 573-line build log scanned, warnings and boilerplate only),
verified by the planner. Code head for the lead's run and deploy: 2ecad64; branch tip: a414185.

## 7. P1 closed (lead, 2026-10-19 22:50Z)

chat-copilot `feat/issue15-token-split` @ `2ecad64` (2 files: `ChatCopilotAgent.cs` writes `metaPromptTemplate = promptCount` and
`responseCompletion = completionCount`, OBS-03 locals untouched; `AgentStreamingRelayTests.cs` pins the exact keys and an
output-only case). Builder: 0/564, 85/1/0, mutation caught. Reviewer (row `qitem-20261019222534-02ca2cb8`): 0/564, 85/1/0, no
warnings on changed lines. Lead's independent run (throwaway worktree, `-m:1`, no-incremental, sequenced): **0 errors / 564 warnings**,
**85 passed / 1 skipped / 0 failed**. **Closed.** Not verified: live. Deploy = chat-copilot-webapi image from `2ecad64` (scale 0 → 1),
rollback tag `pre-issue15`; live check: a keyed collection query reports non-zero `input_tokens` and a small `output_tokens`, and the
ledger row still debits the flat fee. Awaiting the owner's "deploy".

## 8. Deployed; live pass (lead, 2026-10-19 23:34Z)

chat-copilot-webapi image from a throwaway worktree at `2ecad64`, pushed, scale 0 → 1; rollback tag `pre-issue15` (= the #13 P2
image). Live keyed collection query (`d2fd8c55`, pineywoodsweb key): `usage.input_tokens 2157, output_tokens 62` for a 258-character
answer; ledger row `-159` tokens (flat $0.05) unchanged. **Pass.**

Docker hygiene after the three deploys: 2 image tags removed, 5.4 GB build cache pruned, `docker system df` = 0 B.
