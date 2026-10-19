# Issue #18 — cap the downloaded audio bitrate (youtube-video-transcriptor only)

Packet lead → planner, 2026-10-19 23:00Z. GitHub randallgann/llmexpert-platform#18. Repo: youtube-video-transcriptor `main` @ `adb09d4`.
Scope: **`ytdlp_opts.py` and its tests only.** Not the proxy chain, not captions, not the processor loop (#17 is separate). Hard stops per
CLAUDE.local.md; pytest is a heavy verify (ask the lead for the slot; the scratch venv recipe is in ISSUE_3 §5).

## 0. Intent (lead)
Owner wants the queued 308 videos (4,178 min) to pull ≤ 5 GB through the per-GB proxy; today's `bestaudio/best` + 192 kbps
re-encode is ~1.4 MB/min (~5.7 GB). Done when: the yt-dlp format string prefers a stream at or under an env-set bitrate cap
(`YTDLP_MAX_ABR`, default 64 kbps) with sane fallbacks, the re-encode quality follows the cap, a unit test pins the options for cap
set/unset, and the existing 174 tests stay green. Urgent and small: one phase, one commit. Deploy by the lead on the owner's word
(transcriptor image + worker restart).
