# Issue #51: public Conference Talks search page

**Owner's word (2026-11-03):** after a week with zero outside users, the owner chose two directions: (2) we publish curated
knowledge products built from our collections, and (3) a research workspace for agencies. "Start with the public search page."

## Why (the plot)

Conference Talks search exists only as an API route and an MCP tool. A person who hears about it has no page to try it on. Every
piece of content we publish, every directory listing and every outreach email needs a human-facing door, and this is it.

## Outcome (what "done" looks like for a visitor)

1. A visitor opens **llmexpert.io/talks** on a phone or desktop, with no account and no key.
2. They see what it is in one glance: "Ask 488 talks from 9 conferences of 2026", the conference list, and a few example questions
   they can click.
3. They type a question, optionally filter by conference, year or speaker, and within ~10 s get the answer with citations:
   talk title, conference, speakers, a short excerpt, and a **link that opens the video at the cited second**. The result has a
   **shareable URL** (question + filters in the query string) so a thread or digest can link to a live result.
4. After the free allowance (today 3/day per IP for keyless callers), the page says so and offers **sign in / create a free
   account** (Auth0, $5 credit, 20 free searches a day). A signed-in visitor keeps searching on the same page; the sign-in is the
   email capture.
5. We can count: searches per day, free vs paid vs refused-for-allowance, sign-ups that followed a search. `collection_query_events`
   already records outcomes; the page must make them attributable (a `source=web` marker, or whatever the planner prefers, without a
   schema change if possible).

Out of scope: payments on the page beyond "sign in"; new ranking or model work; any change to pricing. The AI Career collection
reuses this page later with its own slug, so don't hard-code `talks` where a slug will do.

## Facts the planner must settle first (how big the dog is)

- **Where the page lives.** Two candidates:
  - the rag-widget dashboard SPA (api-service serves it; a new route needs `App.tsx`, the SPA fallback and **both** ingress files,
    per rag-widget/CLAUDE.md). It already has the Auth0 session, so "sign in for more" and keyed searches come for free;
  - the landing site (electric-landing-page-template, Next.js static export): better SEO and share previews, no session.

  Recommend one with reasons. The lead's lean: the SPA for the search itself (session + allowance), a static landing section that
  links to it; revisit SSR when content starts linking in.
- **How the browser calls the API.** Keyless calls go through the APISIX x402 route (`POST /v1/search/talks`) and get the 3-per-IP
  free tier, then a 402. Confirm same-origin fetch works from the page, how a 402 is shown (not as an x402 payment prompt), and how a
  signed-in user's search is keyed to their account (session → server-side call with the user's allowance, or an API key minted
  behind the scenes; the planner rules, the lead vetoes anything that exposes a key in the browser).
- **Allowance for the page.** 3/day per IP may be too few for a page meant to hook people; the planner proposes a number for
  web-origin keyless searches (the env defaults exist) and the lead brings it to the owner.
- **Thumbnails** via `img.youtube.com/vi/<id>/mqdefault.jpg` need no API; confirm it's fine to hotlink.

## Bars

The usual rag-widget bar (full jest 0 failed, lint 0 errors, warnings ≤ last count, tsc 0, build 0), screenshots at 390 and 1440 as
an anonymous visitor and as a signed-in user (search, filters, result with timestamps, the allowance-reached state), and the
reviewer's browser proof. Heavy verifies need the lead's slot. Hard stops per CLAUDE.md.
