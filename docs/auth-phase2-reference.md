# Auth for `/v1` — Phase 2 Reference (Auth0)

Reference for **B3 Phase 2**: adding Auth0-based auth to the programmatic API
*alongside* the Phase 1 self-issued API keys. See the B3 decision in
`ARCHITECTURE_DIAGRAMS.md`.

**Phase 1 (now):** the APISIX gateway validates self-issued, hashed API keys
locally. No Auth0 involvement — only the app service talks to Auth0.

**Phase 2 (this doc):** the gateway *additionally* accepts Auth0 access tokens
(M2M for machines/tenants, device-code for humans-as-themselves), enabling
unified "website vs API" visibility in the Auth0 dashboard. The gateway
validates these tokens offline via JWKS (cached) — it does not call Auth0 per
request and never issues tokens.

---

## Tenant facts (empirically verified via Auth0 CLI, dev tenant)

- Tenants: `dev-icvm6044xly707fh.us.auth0.com` (dev), `rapid-rag.us.auth0.com` (prod).
- Signing: **RS256**. Access-token lifetime: **86400s (24h)** on existing APIs.
- **Website app — "RAG Widget Dev"**: `app_type: regular_web` with
  `token_endpoint_auth_method: none` ⇒ **authorization_code + PKCE + refresh_token**,
  `oidc_conformant: true`. Callbacks at the API service (`:3001/api/auth/callback`).
- **Existing audiences (resource servers):**
  - `RAG Widget API` → `https://rapid-rag.com/api` (website's audience)
  - `SKWebAPI` → `https://skwebapi.com` (Chat Copilot / Semantic Kernel)
- **Greenfield confirmed:** no M2M application, no `client_credentials` grant, no
  `device_code` grant, and **0 scopes** defined on any API. So the scope/RBAC
  model (blocker **B4**) is unstarted in Auth0.
- Legacy hygiene: the default "Default App" still has the `implicit` grant enabled
  and is likely unused — candidate for deletion.

---

## The three communication shapes

### 1. Website — human, interactive (exists)
- **Application:** RAG Widget Dev · **Grant:** authorization_code + PKCE + refresh.
- **Principal:** the end user. Token `sub` = a user id (e.g. `auth0|…`).
- **Auth0 log event:** *Success Login*.

### 2. M2M — machine / tenant (Phase 2)
- **Application:** one Machine-to-Machine app per partner/tenant · **Grant:** client_credentials.
- **Principal:** the application itself — **no user**.
- **Auth0 log event:** *Success Client-Credentials Exchange* (per application).
- **Expected access-token shape** (standard Auth0 client-credentials token for
  this tenant — RS256; empirical capture pending, see note below):
  ```json
  // header
  { "alg": "RS256", "typ": "JWT", "kid": "<signing-key-id>" }
  // payload
  {
    "iss": "https://dev-icvm6044xly707fh.us.auth0.com/",
    "sub": "<client_id>@clients",
    "aud": "https://api.llmexpert.io/v1",
    "azp": "<client_id>",
    "scope": "query read write",
    "gty": "client-credentials",
    "iat": 0, "exp": 0
  }
  ```
  Note the tell-tales: `sub` ends in `@clients`, `gty: client-credentials`, and
  **no user claims**. Scopes are the API permissions granted to the client.

### 3. Device-code — human as themselves, via CLI/SDK (Phase 2)
- **Application:** a Native "CLI" app with the `device_code` grant · **Grant:** device authorization.
- **Principal:** the end user (same `sub` shape as the website token), but
  **`azp` = the CLI app's client_id**, not the website app's.
- **Auth0 log event:** *Success Login* — under a *different* Application.
- **Why it matters:** because each surface is a distinct Application, Auth0 Logs
  show the **same `user_id` arriving via the CLI app vs. the website app** — the
  per-human "did they come through the website or the API" view.

---

## Phase 2 setup checklist (Auth0)

1. Create a dedicated **`/v1` API (resource server)** — a stable audience e.g.
   `https://api.llmexpert.io/v1`, separate from the website's `rapid-rag.com/api`,
   so `/v1` scopes version independently.
2. Define scopes/permissions on it: `query`, `read`, `write` (this also advances **B4**).
3. **One Application per surface** (this is what makes the dashboard distinguish them):
   - keep the website app;
   - add an **M2M app per partner/tenant** (client_credentials), granted the `/v1` API + scopes;
   - add a **Native "CLI" app** with `device_code` for human-as-themselves.
4. Point the **APISIX gateway** at Auth0 for token validation: `openid-connect`/`jwt-auth`
   plugin with the tenant issuer + JWKS URI + `/v1` audience. Keep the API-key
   auth path in place — the gateway accepts either.

---

## Empirical capture note (M2M token)

Capturing a real M2M token via the CLI requires creating a client-grant, which
needs a Management API scope the **default `auth0 login` does not request**
(`create:client_grants`). Creating clients and resource servers *does* work with
the default login (verified). To capture the real decoded M2M token:

```
auth0 login --scopes create:client_grants,read:client_grants,delete:client_grants
```

…then create a throwaway M2M app + test `/v1` audience, grant it the scopes,
`POST /oauth/token` with `grant_type=client_credentials`, decode the JWT, and
delete the test artifacts. (All prior test artifacts from scouting were removed.)
