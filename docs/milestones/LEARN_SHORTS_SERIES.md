# LEARN shorts: the walkthroughs as diagram videos

Owner (Slack 2026-12-13 22:17Z): "start a set of videos using this template that are explainer videos diagrams of this project
... convert the best parts of our new walkthroughs to this TikTok diagrams/videos." Same spirit as the learning-platform
direction: teach, don't sell.

## Where the work happens
Repo: `~/llmx-pilot/tiktok/488talks` (local git, template v1.1, tag `shorts-v1.1`). Guide: `NEW_SHORT.md`; skeleton:
`make_TEMPLATE.py`; rules: `AGENTS.md`, `TEMPLATE_V1.md`. A builder seat may create files there named in `NEW_SHORT.md` and
nothing else. The OpenAI key is read by `read/_oai.py` from `~/llmx-pilot/.openai-key`; never print, copy or log it. Voice calls
cost cents; no other spend. The lead posts; the builder never touches TikTok.

## Series shape
One short per walkthrough, 45–60 s, vertical, the same chrome as the Talks shorts. Ids `l00`–`l05`. Source of every fact on
screen: the walkthrough itself at the current main (`docs/learn/NN-*.md`) and its `.mmd` diagram; no number that the
walkthrough does not state. End card: eyebrow `READ THE WALKTHROUGH · 0N`, speaker line `LLMExpert, open source`, talk line =
the walkthrough title, conference line `github.com/randallgann/llmexpert-platform`. Voice ends "Links in the comments." The
first comment carries the walkthrough's GitHub URL and `llmexpert.io/talks`. Caption: no links, hashtags from the topic.

| id | walkthrough | the moment to draw | status |
|---|---|---|---|
| l01 | 01 A YouTube URL becomes a timestamped answer | the four hops: URL → queue → worker transcribes → chunks and vectors → question → answer with `&t=` | **first** |
| l02 | 02 An MCP tool call becomes a metered query | one tool call, three outcomes at the gateway: key, free unit, or a 402 with the price; the query runs only after | next |
| l04 | 04 Deploying to one VM with k3s | shipping an image with no registry: build → save → scp → import → rollout; rollback tags cut ten times, never needed | |
| l05 | 05 Running a solo project with an agent team | lead → planner → builder → reviewer; what the human keeps (push, deploy, money) | |
| l00 | 00 The architecture tour | the system in one screen: five services on one VM, what talks to what, $40 a month | |
| l03 | 03 Run it locally | Google Cloud replaced by two emulators on env vars alone | held until the owner-attended P3 run passes |

## Per short (builder seat, template v1.1)
Follow `NEW_SHORT.md` steps 1–8 with these substitutions: step 1 reads the walkthrough and its diagram instead of a transcript;
the storyboard's source line links the walkthrough on GitHub; `build()` gets `end_eyebrow='READ THE WALKTHROUGH · 0N'`.
Done = both gates recorded PASS in the storyboard status line, delivery mp4 in `renders/post/`, caption and comment files
written, row handed to the lead with film path, mp4 path, gate results and voice take name.

## Lead
Posts on the owner's word (per short, or once for the set if the owner says so), records in `renders/CAPTIONS.md`, replies to the
owner with the link.

## Record
- 2026-12-13: packet written; l01 routed to build-builder.
