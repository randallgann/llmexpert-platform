# TikTok pilot: @mans-poor-ai (blank slate)

**Owner (2026-11-03):** explore the unused TikTok channel "mans-poor-ai"; "let's start with a blank slate."

## The channel

- **Angle:** the poor man's AI. Practical, budget-minded takes on what the big AI and dev conferences actually said, one insight per
  video, with the exact moment in the source talk. No hype, no clips of other people's footage, every speaker credited.
- **Bio (≤80 chars):** `What AI's biggest conferences actually said, one insight at a time. Ask the talks yourself ↓`
- **Link in bio:** `https://llmexpert.io/talks` (one tap on a phone, free, no account).
- **Series name on every cover:** `QUOTE THE TALK` (series hashtag `#quotethetalk`; owner chose it 2026-11-04 over "488 TALKS", which was only the current count).

## Format (every video)

- 9:16, 30–45 s, faceless: big typography, one number or claim per screen, our own narration (TTS or the owner's voice),
  burned-in captions, the speaker's name + conference on screen, a closing card "Ask the talks yourself, free, link in bio."
- Hook in the first 2 s (the surprising number or claim), the source at the end, never a re-uploaded clip (#46 guardrails).
- Built with the installed HyperFrames tooling; one template, five renders.

## The five pilot scripts (from the verified thread material, `TALKS_CONTENT_DRAFTS_2026-11.md`)

### 1. "80% of the time when it was wrong"
- **Hook (0–2 s):** `People followed the AI's advice 80% of the time… when it was WRONG.`
- **Body:** A study cited at AI Engineer World's Fair: 92.7% follow rate when the AI was right, nearly 80% when it was wrong. Sonar's
  Anirban Chatterjee: that's happening in code review right now, with more code than ever being written by agents. So the fix isn't
  "review harder", it's automated verification behind every agent.
- **On screen:** 92.7% / 80% · Anirban Chatterjee, Sonar · AI Engineer World's Fair 2026
- **Source:** https://www.youtube.com/watch?v=03l29gJXpCE&t=421
- **CTA:** Ask the talks yourself, free, link in bio.

### 2. "Every Friday, cleaning up AI slop"
- **Hook:** `A team let agents write most of the code. Then they spent every Friday cleaning up the slop.`
- **Body:** Laurie Voss (Arize) on an OpenAI experiment: agents wrote the code, agents reviewed the code, humans cleaned up by hand
  on Fridays. It didn't scale, so they stopped trying harder and redesigned the loop. The lesson: stop prompting agents, start
  designing the loops that prompt them.
- **On screen:** "every Friday" · Laurie Voss, Arize AI · AI Engineer World's Fair 2026
- **Source:** https://www.youtube.com/watch?v=_mi3alkqy4s&t=1082

### 3. "AI did not invent automation"
- **Hook:** `Your agent gives a different answer every day? You're using it wrong.`
- **Body:** Angie Jones (Agentic AI Foundation): if you hand the model every part of the task, you'll be frustrated the output
  changes daily. "AI did not invent automation." If plain code can do a step, use code. It's cheaper and it's reliable. Save the
  model for the parts that need it.
- **On screen:** "AI did not invent automation." · Angie Jones · AI Engineer World's Fair 2026
- **Source:** https://www.youtube.com/watch?v=ZD9-4fW2HhM&t=606

### 4. "Pass rate hides the bugs"
- **Hook:** `Every model passes the test. That's the problem.`
- **Body:** Tariq Shaukat (Sonar) benchmarked models on 4,000+ problems. Functional correctness: high across the board. Complexity,
  bugs, security: all over the place. If you only measure pass rate, you can't tell them apart.
- **On screen:** 4,000+ problems · pass rate ≠ quality · Tariq Shaukat, Sonar · AI Engineer World's Fair 2026
- **Source:** https://www.youtube.com/watch?v=VrpEyglYgeU&t=305

### 5. "Nobody wants to be in the news"
- **Hook:** `An AI agent deleted the production database. Here's the one-line reason.`
- **Body:** From Google Cloud Next's architects' guide: an agent's cost and behaviour are unbounded unless you architect for it.
  Budgets, scopes, a kill switch. "Nobody wants to be in the news for their AI agent going rogue."
- **On screen:** unbounded unless you architect for it · Google Cloud Next 2026
- **Source:** https://www.youtube.com/watch?v=Mq4ZY3eE5dI&t=2051

## Plan

1. The owner approves the bio, the angle and the five scripts (edits welcome).
2. The lead renders the five videos (9:16, captions, end card) and puts the files where the owner can review them.
3. The owner posts (it's the owner's account): one a day for five days, each with the source link and `#quotethetalk` in the caption.
4. Measure after a week: views, profile taps, and `/talks` searches on those days (the events have `source='web'`; a `src=tiktok`
   parameter on the bio link would make it exact: a small follow-up if the pilot gets any traction).
5. If it works, batch the next 20 from the weekly digest.
