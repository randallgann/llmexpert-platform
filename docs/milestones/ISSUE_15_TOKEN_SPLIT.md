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
