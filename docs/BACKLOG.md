# Backlog

Owner-requested work that is not in the current initiative (T3). Each item gets a plan or spec
before it is picked up. When an item moves into a milestone, link it here and mark it.

| # | Item | Added | Status |
|---|---|---|---|
| B1 | [Proxy chain (mobile LTE, home IP, residential)](#b1-proxy-chain) | 2026-10-17 | planned: `milestones/PROXY_CHAIN_PLAN.md` |
| B2 | [GitHub Project for stories and progress](#b2-github-project-for-stories-and-progress) | 2026-10-17 | idea |
| B3 | [Google login shows llmexpert domain, not Auth0](#b3-google-login-shows-the-llmexpert-domain-not-auth0) | 2026-10-17 | idea |

## B1. Proxy chain
Several YouTube egress options (mobile LTE phone, home IP, Webshare residential) behind one
`ProxyChain`, with ordering, cooldown and per-provider concurrency. Full plan, research and
phases: [`milestones/PROXY_CHAIN_PLAN.md`](milestones/PROXY_CHAIN_PLAN.md). Starts with a free
feasibility test by the owner (P0).

## B2. GitHub Project for stories and progress
**Want:** one board that tracks stories and development progress across the platform.

**Notes:**
- GitHub Projects belong to a user or org, not a single repo, and can pull issues from several
  repos. That suits this multi-repo setup (llmexpert-platform, rag-widget,
  youtube-video-transcriptor, chat-copilot), so create it at the user level (`randallgann`).
- Today progress lives in `TRANSCRIPTION_API_PLAN.md`'s status table and the OpenRig queue.
  Decide which one is the source of truth, or the board drifts. Suggested: the board holds
  stories and status; plan docs hold design and decisions and link to issues.
- Suggested fields: Status (Backlog / Ready / In progress / In review / Awaiting deploy / Done),
  Milestone (T3, Proxy chain, ...), Repo, Phase.
- Seed it from this backlog plus the T3 phases. Consider having the lead seat update the board
  when it records phase status.
- `gh project` needs the `project` token scope (`gh auth refresh -s project`). The owner runs that.

**Hard stop:** creating the project and issues writes to GitHub. That's outward-facing, so it
needs the owner's go-ahead when it's done.

## B3. Google login shows the llmexpert domain, not Auth0
**Problem:** choosing "Continue with Google" shows Google's account chooser saying it continues to
Auth0 (the tenant `dev-icvm6044xly707fh.us.auth0.com`), not LLMExpert.

**Cause (per Auth0 docs and community):** two things.
1. The Google connection probably uses Auth0's shared **developer keys**, so Google shows Auth0's
   app. (Verify in Auth0 Dashboard → Authentication → Social → google-oauth2.)
2. Google's account chooser now shows the **domain of the authorized redirect URI**. Even with our
   own Google client, it shows `*.auth0.com` unless Auth0 is served from our domain.

**Fix:**
1. **Auth0 custom domain**, e.g. `auth.llmexpert.io`: Auth0 Dashboard → Settings → Custom Domains,
   CNAME at Namecheap, Auth0-managed certificate. Verify our Auth0 plan includes custom domains
   (it may need a card on file).
2. **Our own Google OAuth client** in Google Cloud: consent screen app name "LLMExpert", logo,
   authorized domain `llmexpert.io`, redirect URI `https://auth.llmexpert.io/login/callback`. Put
   the client ID and secret into the Auth0 google-oauth2 connection. These credentials are entered
   by the owner in the dashboards and never committed.
3. **Point the apps at the custom domain.** `AUTH0_DOMAIN` lives in the k8s secret `auth0-secret`
   (`scripts/production/prod-secrets.sh`, `kubernetes/overlays/*/kustomization.yaml`, including
   `AUTH0_ISSUER_BASE_URL`). The frontend Auth0 SPA config and backend JWT validation (issuer +
   JWKS) must move together. Tokens issued through the custom domain carry issuer
   `https://auth.llmexpert.io/`. Check chat-copilot's JWT validation too.
4. **Google verification.** With a custom logo or sensitive scopes, Google caps the app at 100
   logins until the consent screen is verified (can take several days). Plain
   `openid email profile` with no logo avoids most of that.

**Risks:** the issuer change can log out every session or break API calls if frontend and backend
are not switched together. Plan a single coordinated deploy plus a rollback (keep the old tenant
domain accepted as a second issuer for a transition window).

**Who:** dashboard, DNS and secret steps are owner-run. The code changes (accepting the custom
issuer, frontend config) are small rag-widget work for the team.

Sources: https://auth0.com/docs/authenticate/identity-providers/social-identity-providers/google ,
https://community.auth0.com/t/how-do-we-get-our-logo-and-name-to-display-on-google-login-rather-than-auth0/6752/14 ,
https://community.auth0.com/t/google-sign-in-form-can-i-replace-the-text-auth0-with-our-company-app-name/7407
