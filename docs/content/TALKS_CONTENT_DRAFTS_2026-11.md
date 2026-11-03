# Conference Talks: content drafts (2026-11-03)

Drafts for the owner to approve before anything is posted. Every claim below comes from a live `/v1/search/talks` answer or a
citation excerpt returned on 2026-11-03 (saved in `~/llmx-pilot/r1.json`, `~/llmx-pilot/content/c1–c4.json`). Paraphrases are marked
as such; the only quotes are words that appear in the returned excerpts. Each piece ends with a `/talks?q=…` link that opens the live
answer. Nothing has been posted.

Posting is outward publication: the owner posts, or says which account the lead may use.

---

## 1. Thread: what 9 conferences said about evaluating AI coding agents

**Post 1**
I asked 488 conference talks from 2026 one question: how should you evaluate AI coding agents?
Here's what the speakers actually said, with the exact moment in each video. 🧵

**Post 2**
Anirban Chatterjee (Sonar) cites a study: people followed the AI's advice 92.7% of the time when it was right, and nearly 80% of
the time when it was wrong. His point: that's happening in code review too, so verification has to be automated.
https://www.youtube.com/watch?v=03l29gJXpCE&t=421

**Post 3**
Tariq Shaukat (Sonar) benchmarks models on 4,000+ problems. Functional correctness is high across the board. Where they differ is
how complex, buggy and insecure the code is. "Pass rate" alone hides that.
https://www.youtube.com/watch?v=VrpEyglYgeU&t=305

**Post 4**
Laurie Voss (Arize) on an OpenAI experiment where agents wrote most of the code with agent-to-agent review: for a while the team
spent every Friday cleaning up "AI slop" by hand. Then they trained the loop instead of trying harder.
https://www.youtube.com/watch?v=_mi3alkqy4s&t=1082

**Post 5**
Same talk, earlier: the shift from prompting agents to designing the loops that prompt them.
https://www.youtube.com/watch?v=_mi3alkqy4s&t=295

**Post 6**
Angie Jones (Agentic AI Foundation): if you hand the model every part of the task, you'll be frustrated that the output differs
every day. "AI did not invent automation." Use plain code where plain code works, and use the model for the rest.
https://www.youtube.com/watch?v=ZD9-4fW2HhM&t=606

**Post 7**
Justin Reock (DX), data from 400+ orgs: 2024 was "everybody gets a coding assistant", 2025 was "build agents", 2026 is about whether
your platform is ready. Separate cohorts and measure them on the productivity metrics you already trust.
https://www.youtube.com/watch?v=Se8jHLliLXE&t=797

**Post 8**
A pattern from "Design Patterns for AI Trust": don't tell Claude to improve itself, you get micromanagement. Pull the evaluation
out into a separate judge.
https://www.youtube.com/watch?v=YZQsWVeN3rE&t=555

**Post 9**
Ask your own question across all 488 talks (free, no account):
https://llmexpert.io/talks?q=How+should+you+evaluate+AI+coding+agents%3F

---

## 2. Thread: why AI agent projects fail in production (5 talks, 3 conferences)

**Post 1**
Five speakers at AI Engineer World's Fair, AI Engineer Europe and Google Cloud Next gave the same warning in different words.
Why agent projects die in production, with timestamps. 🧵

**Post 2**
Sandipan Bhaumik (Databricks): no accountability or governance for when the AI is wrong, and data that was structured for forgiving
humans, not for agents that propagate every error. (paraphrase of the answer)
https://www.youtube.com/watch?v=ObTPqBGsEbA&t=1508

**Post 3**
Jess Grogan-Avignon and Jack Wang, "Most Enterprise Agentic Projects Are Doomed": nobody cross-checks their search results any more,
and most of us don't review every line the agent writes either. The comfort is the risk.
https://www.youtube.com/watch?v=AGkzpxMdPn8&t=799

**Post 4**
"Why Software Factories Fail": agents start to struggle in brownfield codebases after a few months of growth. The demo is greenfield;
production is not.
https://www.youtube.com/watch?v=Ib5GBkD555M&t=482

**Post 5**
Google Cloud's architects' guide: cost and behaviour are unbounded unless you architect for it. Nobody wants to be in the news for
an agent deleting the production database.
https://www.youtube.com/watch?v=Mq4ZY3eE5dI&t=2051

**Post 6**
Vasuman Moza (Varick Agents): a lot of teams are slapping AI onto broken processes, and that's why the ROI isn't showing up.
https://www.youtube.com/watch?v=l0FLhNqBOic&t=297

**Post 7**
The full answer, and your own questions:
https://llmexpert.io/talks?q=What+are+the+most+common+reasons+AI+agent+projects+fail+in+production%3F

---

## 3. Thread: MCP vs plain function calling

**Post 1**
Should your agent call tools through MCP or just call functions? 488 talks, one question, five answers with timestamps. 🧵

**Post 2**
The architects' case for MCP (Google Cloud Next): an abstraction layer between the agent and the tool, so an API or schema change
doesn't mean changing the agent. (paraphrase)
https://www.youtube.com/watch?v=Mq4ZY3eE5dI&t=320

**Post 3**
The case against: Matt Carey's talk is literally titled "MCP = Mega Context Problem". Every tool definition you load is context
you no longer have for the task.
https://www.youtube.com/watch?v=YBYUvGOuotE&t=1206

**Post 4**
Code with Claude: when an agent outgrows its prompt, decide what becomes a tool, a skill, or a subagent.
https://www.youtube.com/watch?v=mWvtOHlZM-I&t=1922

**Post 5**
Security agents built on MCP servers (Google Cloud Next), and the "ABCs of agent building" from Google I/O for the basics.
https://www.youtube.com/watch?v=oi_oEdT95G8&t=502
https://www.youtube.com/watch?v=rjoMZyxncUI&t=191

**Post 6**
https://llmexpert.io/talks?q=What+are+the+trade-offs+of+MCP+versus+plain+function+calling+for+agents%3F

---

## 4. Digest #1: "This week in conference talks" (email or post, ~350 words)

**Subject:** What 488 talks say about agents that actually ship

Every week I ask the same 488 talks from 9 conferences of 2026 a few questions and share the best moments, with the exact
timestamp. This week: evaluation, failure, and context.

**Evaluating coding agents.** Sonar's Anirban Chatterjee cites a study where people followed the AI's advice nearly 80% of the time
even when it was wrong ([03l29gJXpCE @ 7:01](https://www.youtube.com/watch?v=03l29gJXpCE&t=421)); his colleague Tariq Shaukat shows
that functional correctness is high across models while complexity, bugs and security are where they differ
([VrpEyglYgeU @ 5:05](https://www.youtube.com/watch?v=VrpEyglYgeU&t=305)). Laurie Voss (Arize) tells the story of a team that spent
every Friday cleaning up AI slop by hand until they redesigned the loop ([_mi3alkqy4s @ 18:02](https://www.youtube.com/watch?v=_mi3alkqy4s&t=1082)).

**Why agent projects fail.** Governance and data quality (Bhaumik, Databricks), nobody reviewing every output (Grogan-Avignon and
Wang), brownfield codebases ("Why Software Factories Fail"), unbounded cost ("nobody wants to be in the news for an agent deleting
the production database", Google Cloud), and AI slapped onto broken processes (Moza, Varick). Links in the thread above, or ask the
question yourself: [the live answer](https://llmexpert.io/talks?q=What+are+the+most+common+reasons+AI+agent+projects+fail+in+production%3F).

**Context engineering.** Sally-Ann Delucia (AI Engineer Europe) on why context engineering is what decides what the model sees, and
why naive summarisation fails on long contexts ([esY99nYXxR4 @ 2:07](https://www.youtube.com/watch?v=esY99nYXxR4&t=127)).

**Try it.** Free searches, no account: https://llmexpert.io/talks. Filters by conference, year and speaker.

---

## 5. Show HN / Reddit post

**Title:** Show HN: Ask 488 talks from 9 AI/dev conferences of 2026, answers link to the exact second

**Body:**
I transcribed 488 talks from AI Engineer World's Fair and Europe, KubeCon EU, Google Cloud Next, Microsoft Build, PyCon US, Google
I/O, Code with Claude and OpenAI DevDay (2026), and put a search over them: https://llmexpert.io/talks

Ask a question in plain English, filter by conference, year or speaker, and you get a short answer plus citations. Each citation
opens the YouTube video at the second it was said, so you can check the claim instead of trusting the summary.

How it works: captions where YouTube has them (about 90% of talks), Whisper for the rest, chunked and indexed; retrieval is
restricted by the filters before the answer is generated. Speakers are known for about half the talks (title parsing), which is why
the speaker filter misses some.

Free: 10 searches a day without an account, 20 with a free account, then $0.02 a search. There's also an API and an MCP server
(`search_talks`) for agents. I'd love to hear which questions it gets wrong.

---

## 6. Video outline (#46 pilot): "What 9 conferences said about AI coding agents in 2026" (8–10 min, faceless)

1. **Cold open (0:00–0:30):** "People followed the AI's advice 80% of the time when it was wrong." Title card.
2. **Setup (0:30–1:15):** 488 talks, 9 conferences, one question. How the search works, in one sentence. On-screen: the conference list.
3. **Part 1: measure the right thing (1:15–3:30):** Shaukat's 4,000-problem benchmark (correctness vs complexity/bugs/security);
   Reock's cohorts and "platform readiness". Visual: a two-axis chart, pass rate vs defect density.
4. **Part 2: humans in the loop, where (3:30–5:30):** Chatterjee's over-trust numbers; Voss's "every Friday cleaning up slop" and
   "design the loops"; the "don't tell Claude to improve itself" pattern.
5. **Part 3: use code where code works (5:30–7:00):** Angie Jones, "AI did not invent automation."
6. **Why projects still fail (7:00–8:30):** three fast cuts from thread 2 (governance, brownfield, unbounded cost).
7. **Close (8:30–9:30):** every source on screen with timestamps; "ask your own question" with the /talks URL.

Guardrails (per #46): no re-uploaded footage; our own narration and visuals; speaker names on screen; every source linked in the
description with its timestamp.
