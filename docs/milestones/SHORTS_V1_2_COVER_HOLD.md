# SHORTS v1.2 — bake the cover into frame 0 (harness change)

Owner's word (Slack, 2026-12-14 14:52Z): every video needs a thumbnail that every social feed shows, usable on TikTok now and
YouTube Shorts next. Covers were set by hand on the eleven posted shorts; this packet makes the next short carry its cover itself.

Repo: the pilot folder `~/llmx-pilot/tiktok/488talks` (local git, no remote). Seat: build-builder. Scope: `lib/short.py`,
`make_cover.py`, `make_TEMPLATE.py`, `NEW_SHORT.md`, and a re-render of ONE existing short as proof. Nothing posted, nothing deleted.

## Outcome
A film built on the harness opens on a 0.5 s hold of its cover frame (the diagram complete, no captions, no progress bar), cuts
straight to the normal opening (no fade), and the rest of the film is unchanged. `make_cover.py` and the hold use the same frame.

## Required
1. `lib/short.py`: a `cover_hold` (default 0.5 s) that shifts the audio clip, every caption pill, the scene/end/strip clips and all
   tween times by the hold, raises `data-duration` by the hold, and during the hold shows the scene's final diagram state (reuse the
   end-of-beats DOM at `T.one - 1.0`, seeked by a zero-duration set at t=0, then reset at t=hold). Captions and `.bar` hidden in the hold.
   HyperFrames determinism rules apply: one paused timeline, no `display` tween, `autoAlpha` only.
2. `make_cover.py`: unchanged output, but defaults its moment to the same frame the hold uses, read from the film's `T` table.
3. `make_TEMPLATE.py` and `NEW_SHORT.md`: nothing for the builder of a short to do; the hold is on by default. `--no-cover-hold` for
   the old behaviour.
4. Proof: `VO=l00-oai python3 make_l00.py` → gate 1 `node check/layout.mjs` 0 errors, HyperFrames check ok, snapshot at 0.0, 0.25,
   0.6 and 1.5 s: first two show the diagram, no captions; third shows the normal opening title. Render to `renders/post/l00-system.v12.mp4`;
   ffprobe duration = old + 0.5. Do not overwrite the posted file.
5. Builder bar: both gates on the proof film; `git add` named paths; commit; tag `shorts-v1.2`; hand to the lead with the snapshot
   paths. No post. Heavy slot: ask the lead before the render.

## Not in scope
Re-rendering or re-posting the eleven live shorts (TikTok cannot replace a video; their covers are set). YouTube channel creation
(owner's word first). Any change to the diagrams.
