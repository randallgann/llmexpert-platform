# Go public: llmexpert-platform (week 1 of the learning-platform plan)

**Owner's word (2026-12-11 20:25Z):** "yes" to making this repo public, packets and OpenRig culture included. The visibility flip and the
push are the owner's actions; the lead prepares the tree and reports.

## Audit (lead, 2026-12-11, read-only on main @ 3bd55e3)

- `gitleaks git . --redact`: 520 commits, **no leaks** (one false positive on the prose of the published culture file, fingerprinted in `.gitleaksignore`). `trufflehog git --only-verified`: **0 verified findings**.
- Personal emails in tracked files: none (only `git@github.com`, `user@example.com`, `support@smithery.ai`).
- Server IP: 7 tracked lines in 6 milestone docs, and 6 historical commits. DNS for `llmexpert.io` already resolves to that address, so the
  IP is public knowledge; the tracked lines are replaced (hostname or `<server-ip>`), **history is not rewritten for it**. Owner may
  overrule.
- Auth0 tenant domains (`dev-….us.auth0.com`, `rapid-rag.us.auth0.com`) appear in packets: these ship in every SPA bundle and are not
  secrets. Wallet addresses: `X402_PAY_TO` (receive-only, allowed by the culture) and the Base USDC contract. No private keys anywhere.
- Nested service repos are gitignored, not tracked. `CLAUDE.local.md` (the OpenRig culture) is untracked.
- `clone-repos.sh` pointed at the old landing-page repo name and at the private chat-copilot repo.

## Changes made in this packet (docs + scripts only, this repo)

1. Server IP → `root@llmexpert.io` in the deploy checklists and the plan; `<server-ip>` in the T4 baseline log excerpt.
2. `clone-repos.sh`: landing page URL → `llmexpert-landing-page`; a failed clone (chat-copilot, private) no longer aborts the script.
3. `docs/HOW_THE_AGENT_TEAM_WORKS.md`: the OpenRig culture published as a document (copied from the untracked `CLAUDE.local.md`, host-specific
   facts kept because they are part of the lesson).
4. `LICENSE`: MIT, matching the three service repos.
5. README rewritten for a reader: what this repo is (plans, packets, contracts, the record of how the system was built), where the code is,
   which repos are public, and the learning track pointer.

## Owner's steps after review

1. `git push origin main` (the lead does not push).
2. GitHub → Settings → change visibility to Public.
3. Confirm `docs/review/`, `.planning/`, `plans/`, `todos/` stay gitignored in the service repos (unchanged here; this repo has none tracked).

## Bar

`gitleaks` and `trufflehog` clean on the final tree; `git grep` for the IP, the home IP and personal emails returns nothing; `clone-repos.sh`
runs on a fresh machine without SSH access to the private repo and leaves the three public repos cloned.

## Done (owner's word "approved to push and merge. go ahead and flip the repo", 2026-12-11 20:33Z)

- Pushed `main` 724e588..4abcc5c to origin at 20:3xZ; `origin/main == HEAD`.
- Visibility flipped to **Public** with `gh repo edit --visibility public`; confirmed by `gh repo view`: https://github.com/randallgann/llmexpert-platform
- Final scans on the pushed tree: gitleaks 521 commits, no leaks; trufflehog 0 verified; no IP, home IP or personal emails in tracked files.
