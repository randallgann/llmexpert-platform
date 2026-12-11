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
