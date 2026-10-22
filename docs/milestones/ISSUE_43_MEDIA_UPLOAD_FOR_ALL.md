# Issue #43: audio/video upload for every account (rag-widget)

**Owner's word (2026-10-22):** "make audio video upload for everyone."

**Repo / branch:** rag-widget, `feat/issue43-media-upload-all` off `origin/main` @ `25090a4` (= live).

## Today

- The media upload page `/upload` and `/library` are admin-only: `App.tsx:1001,1016` redirect non-admins to `/dashboard`, and the sidebar hides them. Every customer account is `role = user`, so no customer can upload audio or video.
- The API already accepts uploads from any signed-in user: `POST /api/uploads` is `requireAuth`, not admin.
- #34 P3 already built media upload charging:
  - the binding quote dialog;
  - `fast` priced at standard ($0.01/min), `accurate` at Whisper ($0.03/min);
  - the duration probe, which refuses an unreadable length;
  - a refund on failure.
- #38 made uploads stream to disk with a 100 MB cap.

## Intent and done

- Any signed-in account can open Upload and Library from the sidebar, upload audio or video (≤ 100 MB), see the price, process it, and use the result like any other content.
- **Isolation:** each user sees only their own uploads, in the library, search, stats, `GET /api/uploads/:id`, transcripts and audio paths. This was admin-only until now, so per-user scoping has to be verified, not assumed. Add tests: user A cannot list, read, process or delete user B's uploads.
- **Which surfaces:** decide whether media can also be added from Widget content (today that offers URL, document and YouTube) or only from the Upload page. Recommend the smallest change that lets a customer get an uploaded talk into a widget's knowledge, and show the path in screenshots.
- **Bars:**
  - jest full run, 0 failed
  - lint 0 errors, warnings ≤ 1102
  - tsc 0, build 0
  - screenshots of the sidebar, the upload with its price dialog, and the library, as a regular user at desktop and phone width

## Must answer before building (the dog's size)

**Real cost per minute for an upload:**
- A YouTube "standard" minute is cheap because it uses captions.
- An uploaded file has **no captions**, so even `fast` needs real speech-to-text.
- Find which engine `fast` and `accurate` uploads actually run (youtube-video-transcriptor path, model, provider) and its cost per audio minute.
- If `fast` at $0.01/min costs more than it earns, **stop and report**. Pricing is the owner's call, via the lead.

## Hard stops

The CLAUDE.md list applies: no push, deploy or real-DB write. Escalate a discovery that changes the owner's decisions.
