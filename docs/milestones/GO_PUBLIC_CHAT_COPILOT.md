# Go public: chat-copilot (owner's word "b", 2026-12-11 22:18Z)

The .NET chat service (a fork of Microsoft's Chat Copilot, 1,079 commits, 225 of them ours over upstream `23b2782`) is the last private
piece a reader of the local stack needs. The owner chose to make the repo public after the same scrub the other three repos got.

## Audit (lead, 2026-12-11 22:19Z, read-only at main @ 62c9466 = origin/main)

- **History:** `gitleaks git` over 1,076 commits found **7 hits in 2 commits**. Four are in Microsoft's own sample `openapi.json`
  (upstream commit 7d5c59d, 2023, placeholder tokens in a spec: false positive). **Three are real-looking keys in `webapi/appsettings.json`
  in our commit `d14fe25` (2026-01-21): a Google API key, an Anthropic key and one generic key.** They are not in the current tree (removed in
  a later commit) but they are in history, so the history cannot be published as is.
- **Current tree:** the only tracked hit is the same upstream sample spec (false positive). `appsettings.json` at HEAD holds no key values.
  No server IP, no personal emails in tracked files. `scripts/.env` is Microsoft's defaults file (no secrets; see the culture note).
- **Internal folders tracked:** `.planning/` (10 files: ADRs, roadmap, codebase notes). The other repos untracked theirs.
- **License:** Microsoft's MIT. Stays; we add our notice line for the modifications.
- **Size:** `.git` 9.1 MB, 472 tracked files.

## Plan (needs the owner's go; same shape as the 12-10/11 scrubs)

1. **Owner, first and regardless of publishing:** revoke/rotate the three keys that sat in `d14fe25` (they were in a private repo, but a
   leaked key is a leaked key). The lead never prints them; `git show d14fe25 -- webapi/appsettings.json` shows the owner which ones.
2. Lead, in a fresh clone: `git filter-repo --replace-text` with the three values → `***REMOVED***` across all history (keeps the 1,079 commits
   and the upstream lineage), untrack `.planning/` (gitignored, kept on disk), add a README for a reader (what the service does, how it fits,
   link to the platform repo and the walkthroughs) and the modifications notice under the MIT header. Re-run `gitleaks git` and `trufflehog`
   on the result: must be clean except the upstream sample spec, which gets a `.gitleaksignore` fingerprint.
3. Owner's GitHub: rename `rag-widget-chat-copilot` → `rag-widget-chat-copilot-private`; the lead creates the new public repo
   `llmexpert-chat-service` (or the owner names it) under `randallgann`, pushes the rewritten `main`, and flips visibility — all on the owner's
   word, as with the platform repo. Local remote `private` keeps the old repo; the full pre-rewrite bundle goes to
   `~/source/llmexpert-backups-2026-12-10/` next to the others.
4. Update `clone-repos.sh` and the platform README (chat-copilot row → public, new URL); the local-stack compose `build:` line becomes the
   default (planner's §1.6 note).

## Bar

`gitleaks git` and `trufflehog git --only-verified` clean on the pushed history (sample-spec fingerprint excepted); `git grep` for the IP,
home IP and personal emails empty; `dotnet build` of `webapi` still succeeds on the rewritten tree (the rewrite touches only the three strings);
`clone-repos.sh` clones all four public repos on a fresh machine.

## Key rotation status (lead, 2026-12-13 01:3xZ)

The three keys in `d14fe25` are, by gitleaks rule: `gcp-api-key` (GoogleAI:ApiKey), `anthropic-api-key` (Anthropic:ApiKey),
`generic-api-key` (XAI:ApiKey). The production chat service reads all of them from Google Secret Manager, GCP project `rag-widget`
(`webapi/Extensions/GoogleCloudSecretManagerExtensions.cs`), not from a k8s Secret; the webapi pod mounts only `gcp-secrets`.

- Anthropic: rotated by the owner 2026-12-11 (Secret Manager version 2 added 17:59Z, webapi restarted 18:00Z). The owner then deleted
  that key at Anthropic by mistake, so a new version plus a restart is needed; commands sent to the owner on Slack 2026-12-13.
- Google AI: Secret Manager version 1 dates from 2026-07-11; whether it equals the leaked value is unknown (the lead does not read
  secret values). Owner to rotate anyway.
- xAI: no `XAI_API_KEY` secret exists in Secret Manager. Owner to revoke the leaked key at console.x.ai; nothing to re-add.

Step 1 of the plan is complete when the owner replies "rotated". Values were never printed; prefixes only.

## Step 1 done, step 2 done locally (lead, 2026-12-13 02:0xZ)

**Step 1 (owner):** Anthropic rotated (Secret Manager version 3 enabled 01:53Z, 1 and 2 disabled; webapi pod restarted 01:54Z and
logged the key retrieved). Google AI and xAI keys deleted at their consoles; the owner asked whether to recreate them. Answer from
`SemanticKernelProvider.cs` / `KernelManager.cs`: house keys are per-turn fallbacks behind the user's own saved key, used only when a
user picks Gemini or Grok without a key; the default path and Talks search run on the house OpenAI key. Recommendation: do not recreate.

**Step 2 (lead, local only, nothing pushed):** fresh clone rewritten with `git filter-repo` in four passes, working copy at
`~/source/chat-copilot-public` (head b615678, 977 commits, upstream root d5e9e99 kept), full pre-rewrite bundle at
`~/source/llmexpert-backups-2026-12-10/chat-copilot.bundle` and the rewritten one beside it.
1. `--replace-text`: the three key values → `REDACTED_<PROVIDER>_API_KEY` (rules file built from `git show`, never printed, deleted after).
2. `--invert-paths .planning plans todos docs/review`: internal notes removed from every commit (129 tracked files; 103 commits that
   touched only those folders vanished, 1,079 → 976). Beyond the plan's "untrack", because untracking leaves every version public.
3. `--replace-message` (no-op in the end) and `--mailmap`: the owner's personal address and a `rgann@<mac>.local` identity on 82
   commits → `24390941+randallgann@users.noreply.github.com`, the same identity as the other public repos.
4. Release commit b615678: reader README (Microsoft's README kept at `docs/UPSTREAM_README.md`), MIT modifications notice,
   `.gitignore` for the internal folders and `CLAUDE.local.md`, `.gitleaksignore` with the four upstream sample-spec fingerprints.

**Bar, measured on the rewritten repo:** gitleaks history "no leaks found" (with the four fingerprints; 4 upstream false positives
without); trufflehog `--only-verified` 0; key prefixes in any commit 0; server IP in any commit 0; owner addresses in content,
messages, author or committer 0; `dotnet build -c Release webapi` 0 errors / 459 warnings (analyzer baseline). Heavy-verify slot
taken and released by the lead; seats idle. Not checked: a home IP (unknown to the lead).

**Step 3 waits on the owner's "publish chat":** rename `rag-widget-chat-copilot` → `-private`, create public `llmexpert-chat-service`
(or the owner's name), push `main` from `~/source/chat-copilot-public`, flip visibility, then step 4 (clone script, platform README,
local-stack compose default).

## Steps 3 and 4 done (lead, 2026-12-13 02:1xZ, on the owner's "go ahead and publish chat")

- GitHub: `rag-widget-chat-copilot` renamed `rag-widget-chat-copilot-private` (still private); new public `randallgann/llmexpert-chat-service`
  created and `main` pushed from `~/source/chat-copilot-public` (head b615678, 977 commits). Verified from outside: visibility public,
  default branch main, `.planning` path Not Found, README served, the walkthrough anchors return 200.
- Tree proof: `git diff --stat old-main-pre-rewrite main~1` in the shared tree = exactly the 129 internal files, 21,443 deletions,
  nothing else; four anchor lines spot-checked byte-identical at the same line numbers.
- Shared tree `llmexpert-platform/chat-copilot`: remotes now `origin` = public repo, `private` = renamed old repo, `upstream` = Microsoft;
  `main` reset to the rewritten history and tracking `origin/main`; the pre-rewrite main kept as local branch `old-main-pre-rewrite`
  (never to be pushed to `origin`); the internal folders restored on disk as ignored files.
- Platform: `clone-repos.sh` clones the new URL; README row updated; the 30 chat-service anchors in learn 00 and 01 now point at
  `llmexpert-chat-service@75825a0`, the code-identical successor of `62c9466`.
- Not done: the local-stack compose `build:` default lives on the unmerged rag-widget `feat/local-stack` branch; the planner's §1.6
  note applies when that branch is merged after the owner-attended run.
