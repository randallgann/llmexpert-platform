# Talks refresh: candidate YouTube sources (lead, 2026-12-17)

Owner's word (Slack 2026-12-17 16:36Z): "we need to add to our talks ... come up with some other conferences or popular youtube
channels related to AI engineering and lets come up with a good list to ingest into the project." No talk count is stated
publicly any more (NO_COUNT.md). Earlier deferred sources: TALKS_COLLECTION_PLAN.md §3 (AWS re:Invent, KubeCon NA, AI Engineer
NYC, GitHub Universe, AGNTCon + MCPCon Europe); the ten MCP-registry deployment talks and the Agentic AI Foundation channel are
in the pilot repo (mine/research/mcp-registries-youtube.md); the AI Career educator list is AI_CAREER_COLLECTION_PLAN.md §1.1.

Research below by a background agent: counts and minutes are exact sums of listed durations via yt-dlp --flat-playlist on
2026-12-17; licenses sampled one video per playlist. Nothing ingested. Ingest runs through the TC2 pipeline on a new packet,
after the owner picks batches; cost = proxy GB against the 5 GB/period cap (≈2.25 MB per talk + 0.03 MB/min captions, 0.45 MB/min
for the ~5% that need Whisper), Replicate Whisper ≈$0.0009/min on that 5%, OpenAI embeddings a few dollars; the internal
$0.10/min list price is an admin grant for house collections.

# YouTube sources for the Conference Talks collection â research report (2026-12-17)

**Method.** Web search did not surface playlist IDs reliably, so I enumerated each organizer's YouTube *Playlists* tab and read every candidate playlist's metadata with `yt-dlp --flat-playlist` (exact video count, per-video duration, channel). Totals below are **exact sums of listed durations as of today**, not estimates, unless marked "est." License was read from the `license` field of a sample video per playlist. Subscriber counts come from the channel page's `subscriberCountText`. Note: several 2026 playlists carry 13âcharacter IDs (e.g. `PLVE0XvC14ML8`); these are real and resolve.

Legend for "fit": **A** = mostly LLM-systems practitioner talks; **B** = mixed, needs filtering by title; **C** = low.

## Table 1 â Conferences / event playlists (ranked by fit)

| # | Conference / playlist (channel) | Playlist URL | Videos | Avg min | â¥20 min | Total min | License | Fit / verdict |
|---|---|---|---|---|---|---|---|---|
| 1 | AWS re:Invent 2025 â Artificial Intelligence (AWS Events, 187K) | https://www.youtube.com/playlist?list=PL2yQDdvlhXf-UqnINCmXu-dDZJm_B3bbJ | 67 | 48 | 62 | 3,238 | Standard | **A** â Bedrock AgentCore, Nova, RFT, agents; full 45â60 min breakouts |
| 2 | Ray Summit 2025 â Breakout Sessions (Anyscale, 15.9K) | https://www.youtube.com/playlist?list=PLzTswPQNepXllnU0C36WtkC0dqkAoDulh | 65 | 30 | 64 | 1,969 | Standard | **A** â Ray/vLLM/K8s inference & post-training at BMW, Google, Coinbase |
| 3 | Ray Summit 2026 â Breakout Sessions (Anyscale) | https://www.youtube.com/playlist?list=PLZNaJyYZRPdo | 72 | 25 | 48 | 1,786 | Standard | **A** |
| 4 | Ray Summit 2026 â vLLM Sessions (Anyscale) | https://www.youtube.com/playlist?list=PLXMguE8Nc9o4 | 14 | 29 | 13 | 403 | Standard | **A** â inference deep dives |
| 5 | Microsoft Build 2025 â AI, Copilot & Agents (Microsoft Developer, 704K) | https://www.youtube.com/playlist?list=PLlrxD0HtieHg4OIwuQGsVgpQhTKl4fFdE | 97 | 36.5 | 59 | 3,504 | Standard | **A/B** â agents, Foundry, MCP; some demo-theatre shorts (10â16 min) |
| 6 | MCP at Build 2025 (Microsoft Developer) | https://www.youtube.com/playlist?list=PLlrxD0HtieHgmDWDYPh5YmsnQAX9AihJv | 11 | 29 | 5 | 314 | Standard | **A** â MCP-specific; overlaps #5 |
| 7 | Microsoft Build 2026 â Agents & apps | https://www.youtube.com/playlist?list=PLlrxD0HtieHhHpEm1SIWysoxtJFl4oWUB | 47 | 25 | 24 | 1,118 | Standard | **A/B** |
| 8 | Microsoft Build 2026 â Working with models | https://www.youtube.com/playlist?list=PLlrxD0HtieHgwt-jI78xdmT3Q3aacECaJ | 13 | 32 | 11 | 411 | Standard | **A** â local models, runtimes |
| 9 | Microsoft Build 2026 â Developer tools & frameworks | https://www.youtube.com/playlist?list=PLlrxD0HtieHjDA0qULh5_bQsmZ0Fdo4AJ | 47 | 28 | 33 | 1,307 | Standard | **B** â coding agents (CLIâPR), on-device AI; some non-AI |
| 10 | LangChain Interrupt 2025 (LangChain, 213K) | https://www.youtube.com/playlist?list=PLfaIDFEXuae3LIv3FbwVmqxw-s_WqP8iy | 18 | 18 | 7 | 325 | Standard | **A** â Uber, JPMorgan, Andrew Ng; short-form (14â26 min) |
| 11 | LangChain Interrupt 2026 (incl. London) | https://www.youtube.com/playlist?list=PLfaIDFEXuae2uJrYpdMZz_HbFfCfYIlVR | 33 | 21 | 15 | 695 | Standard | **A** |
| 12 | LangChain Interrupt 2026 NYC | https://www.youtube.com/playlist?list=PLWBWoNIVpuhA | 6 | 24 | 4 | 145 | Standard | **A** (small) |
| 13 | OpenAI DevDay [2025] (OpenAI, 2.2M) | https://www.youtube.com/playlist?list=PLOXw6I10VTv8-mTZk0v7oy1Bxfo3D2K5o | 18 | 27.5 | 14 | 494 | Standard | **A** â keynote, Dev State of Union, context engineering w/ Cursor |
| 14 | OpenAI DevDay 2026 | https://www.youtube.com/playlist?list=PLVE0XvC14ML8 | 15 | 22 | 10 | 331 | Standard | **A** â Codex, ClawLabs |
| 15 | Anthropic â Code w/ Claude Developer Conference (Anthropic, 885K) | https://www.youtube.com/playlist?list=PLf2m23nhTg1P5BsOHUOXyQz5RhfUSSVUi | 20 | 30 | 20 | 592 | Standard | **A** â Claude Code, agents on Bedrock/Vertex; all â¥20 min |
| 16 | Anthropic â Developers playlist | https://www.youtube.com/playlist?list=PLf2m23nhTg1PBzCb-nOGFH6NFYSkkVuZ5 | 15 | 28 | 9 | 396 | Standard | **A/B** â MCP origin talk, agent talks; a few product updates |
| 17 | PyTorch Foundation â Open Agent Summit 2025 (PyTorch, 68.5K) | https://youtube.com/playlist?list=PL_lsbAsL_o2DOrjInFJM13UlgR1yaMVdc | 17 | 24.5 | 12 | 416 | Standard | **A** â Dawn Song, Pydantic, AutoGen |
| 18 | PyTorch â AI Infra Summit 2025 | https://youtube.com/playlist?list=PL_lsbAsL_o2AxTov75-rA39hcZEYWOMH_ | 9 | 24 | 7 | 216 | Standard | **A** â inference/infra |
| 19 | PyTorch â Measuring Intelligence Summit 2025 | https://youtube.com/playlist?list=PL_lsbAsL_o2BzTJK8AMHjpgXQmqmTis2Y | 8 | 26 | 7 | 205 | Standard | **A** â evals (Noam Brown, Weaver) |
| 20 | PyTorch Conference 2025 (main) | https://youtube.com/playlist?list=PL_lsbAsL_o2BUUxo6coMBFwQE31U4Eb2q | 117 | 20 | 65 | 2,364 | Standard | **B** â vLLM, Monarch, torchforge, kernels; many 3â16 min keynotes |
| 21 | CNCF â Cloud Native & Kubernetes AI Day NA 2025 (CNCF, 142K) | https://www.youtube.com/playlist?list=PLj6h78yzYM2P6ncTsfp61Chwg5wjqKgcJ | 19 | 17 | 10 | 325 | **CC-BY** | **A** â agents on K8s, scheduling |
| 22 | CNCF â Cloud Native & Kubernetes AI Day Europe 2025 | https://www.youtube.com/playlist?list=PLj6h78yzYM2PRMe1c34bs0sdXo2mlsUov | 16 | 21.5 | 10 | 345 | **CC-BY** | **A** |
| 23 | CNCF â Cloud Native AI + Inference Day 2026 (NA) | https://www.youtube.com/playlist?list=PLY3atWMmCSOg | 29 | 19 | 16 | 543 | **CC-BY** | **A** â Kueue/DRA, inference next to data |
| 24 | CNCF â Agentics Day: MCP + Agents 2026 (NA) | https://www.youtube.com/playlist?list=PLF-4Nd-5sEaE | 28 | 18 | 15 | 507 | **CC-BY** | **A** â MCP data plane, agentic governance |
| 25 | Linux Foundation â AI_dev Europe 2025 (LF, 217K) | https://www.youtube.com/playlist?list=PLbzoR-pLrL6oAsF17rJsdZ0NiKnb2-xD1 | 75 | 27.5 | 60 | 2,061 | **CC-BY** | **A** â open-source GenAI: training, inference, agents |
| 26 | InfoQ â QCon San Francisco (multi-year; 2025+2026 uploads only) (InfoQ, 234K) | https://www.youtube.com/playlist?list=PLndbWGuLoHebPALb_0uzK463ndJSwIfO0 | 64 of 198 | ~38 | 54 | 2,438 | Standard | **B** â 42 vids/1,766 min uploaded 2025, 22/672 in 2026; AI agents, platform; also non-AI arch talks; filter by date/title; ~11 Shorts |
| 27 | InfoQ â QCon AI New York (2025 event, uploaded 2026) | https://www.youtube.com/playlist?list=PLndbWGuLoHeao0c03TM_v_XNwV7rPgkRV | 9 | 36 | 7 | 327 | Standard | **A** â RAG/agents at enterprise, Meta, Shopify |
| 28 | InfoQ â QCon AI Boston | https://www.youtube.com/playlist?list=PLAbpqky-bKtc | 5 | 49 | 5 | 246 | Standard | **A** â context engineering across 1,000 repos, AI cost economics |
| 29 | Google for Developers â AI at Google I/O 2025 | https://www.youtube.com/playlist?list=PLOU2XLYxmsIIGds4tPR-9Q56xVTxPpYW2 | 22 | 27.6 | 15 | 606 | Standard | **A/B** â Gemini API, Gemma; product-heavy |
| 30 | Google â AI at Google I/O 2026 | https://www.youtube.com/playlist?list=PLOU2XLYxmsIKXxWLU3aAgOeRqTuY6s-YF | 18 | 36 | 14 | 642 | Standard | **A/B** |
| 31 | Google I/O 2025 â All Sessions / 2026 â All sessions | https://www.youtube.com/playlist?list=PLOU2XLYxmsIL4mCDJICu2vLPNw-zdcGAt ; https://www.youtube.com/playlist?list=PLOU2XLYxmsIJ6IFQouiKfM169TVOKx6Ej | 82 / 68 | 26 / 29 | 45 / 42 | 2,141 / 2,000 | Standard | **C/B** â superset incl. Android/Web; take the AI playlists instead |
| 32 | GitHub Universe 2025 (GitHub, 724K) | https://www.youtube.com/playlist?list=PL0lo9MOBetEFKNlPHNouEmVeYeyoyGTXC | 17 | 25 | 9 | 423 | Standard | **B** â GitHub MCP server, Copilot agents; only a subset of the 100+ talks is on YouTube (rest on githubuniverse.com) |
| 33 | GitHub Universe 2026 | https://www.youtube.com/playlist?list=PLENrlACZ7mnU | 35 | 16 | 12 | 555 | Standard | **B** â 12 clips <5 min; keynote 42 min |
| 34 | Vercel â Ship AI 2025 (Vercel, 116K) | https://www.youtube.com/playlist?list=PLBnKlKpPeagkHwZomDqVglbXJB7ciScL_ | 13 | 29 | 12 | 376 | Standard | **A/B** â AI SDK, agents on web |
| 35 | Vercel â Ship SF 2026 | https://www.youtube.com/playlist?list=PLYFw-5QW84Ks | 18 | 25 | 12 | 456 | Standard | **B** |
| 36 | NVIDIA Developer â GTC 2025 (231K) | https://www.youtube.com/playlist?list=PL5B692fm6--tCLg1NBPpsFGsIXOGbpVUa | 35 | 38 | 19 | 1,345 | Standard | **B** â 2 keynotes (131+103 min) + 15 clips <5 min; full sessions are on NVIDIA On-Demand, not YouTube |
| 37 | NVIDIA â GTC 2026 | https://www.youtube.com/playlist?list=PL5B692fm6--tiaBq8Gc0ZenDDcvk_8vEL | 27 | 38 | 19 | 1,022 | Standard | **B** |
| 38 | NVIDIA at SGLang Summit 2026 | https://www.youtube.com/playlist?list=PLJWA_IjTE8z4 | 13 | 35 | 7 | 451 | Standard | **A/B** â inference engine talks |
| 39 | AWS re:Invent 2025 â Developer Tools | https://www.youtube.com/playlist?list=PL2yQDdvlhXf8HawFRm2kL9935mQmLyGy1 | 26 | 46 | 23 | 1,203 | Standard | **B** â Kiro, GenAI modernization |
| 40 | AWS re:Invent 2025 â Open Source | https://www.youtube.com/playlist?list=PL2yQDdvlhXf-a5wgEXBveQkE0MpHprsQt | 8 | 46.5 | 7 | 372 | Standard | **A/B** â vLLM on AWS |
| 41 | AWS re:Invent 2025 â Code Talks | https://www.youtube.com/playlist?list=PL2yQDdvlhXf9Ypc5vLyhoJObwzMc98K8R | 84 | 54 | 84 | 4,556 | Standard | **B** â deep code sessions across all tracks; filter AI ones |
| 42 | AWS re:Invent 2025 â Serverless & Containers | https://www.youtube.com/playlist?list=PL2yQDdvlhXf-Gzj7psv0r9d1u9_yYAGus | 38 | 48 | 31 | 1,828 | Standard | **B/C** |
| 43 | AWS re:Invent 2025 â full set | https://www.youtube.com/playlist?list=PL2yQDdvlhXf_NqSnDKx7Hbb9FrNQKmxg7 | 1,011 | 42 | 784 | 42,491 | Standard | **C** as a whole â use track playlists |
| 44 | KubeCon + CloudNativeCon NA 2025 (CNCF) | https://www.youtube.com/playlist?list=PLj6h78yzYM2MLSW4tUDO2gs2pR5UpiD0C | 349 | 25 | 261 | 8,728 | **CC-BY** | **B** â AI/inference track is a minority (~15â20% by title); 31 clips <5 min |
| 45 | KubeCon + CloudNativeCon NA 2026 (CNCF) | https://www.youtube.com/playlist?list=PLTr_Dw92PnXU | 389 | 23 | 265 | 8,958 | **CC-BY** | **B** â same caveat |
| 46 | KubeCon + CloudNativeCon Europe 2025 â London (CNCF) | https://www.youtube.com/playlist?list=PLj6h78yzYM2MP0QhYFK8HOb8UqgbIkLMc | 379 | 24 | 274 | 9,243 | **CC-BY** | **B** â same caveat (EU 2026 already in collection) |
| 47 | Linux Foundation â Open Source Summit NA 2025 / Europe 2025 | https://www.youtube.com/playlist?list=PLbzoR-pLrL6oVKdG6lLVXeCYVbt_NnS4c ; https://www.youtube.com/playlist?list=PLbzoR-pLrL6qKwLt8A787ggMLHNivOHve | 248 / 287 | 34 / 37 | 206 / 250 | 8,446 / 10,561 | **CC-BY** | **C/B** â has an "Open AI + Data" track but mostly Linux/OSS governance |
| 48 | PyData Global 2025 (PyData, 173K) | https://www.youtube.com/playlist?list=PLGVZCDnMOq0qmerwB1eITnr5AfYRGm0DF | 84 | 36 | 84 | 3,022 | Standard | **B** â agents, red-teaming, docs automation mixed with general data science; all â¥20 min |
| 49 | PyData London / Berlin / Amsterdam / Seattle / Boston 2025; PyCon DE & PyData 2025 | London https://www.youtube.com/playlist?list=PLGVZCDnMOq0qi19dNwAO6KxWmMqXppGpz ; Berlin â¦PLGVZCDnMOq0qKhzuzHGHiSAJRwKnlCIeS ; Amsterdam â¦PLGVZCDnMOq0qFokF2chnzTq4VtIcFXG5P ; Seattle â¦PLGVZCDnMOq0pUJzNQ51etiymPQHemYRch ; Boston â¦PLGVZCDnMOq0rhHGZp727T3aRoUYwXXxQJ ; PyCon DE â¦PLGVZCDnMOq0pUROSY87riTyk5sH8JIk3W | 50 / 51 / 42 / 35 / 45 / 101 | 45 / 39 / 35 / 39 / 49 / 38 | ~all | 2,272 / 1,978 / 1,362 / 1,373 / 2,224 / 3,838 | Standard | **B/C** â title-filter for LLM/agents (e.g. Docling, NLâSQL agents, MCP server, context engineering) |
| 50 | PyCon US 2025 (PyCon US, 34.5K) | https://www.youtube.com/playlist?list=PL2Uw4_HvXqvb98mQjN0-rYQjdDxJ_hcrs | 119 | 32 | 107 | 3,728 | Standard | **C** â general Python |
| 51 | Databricks â Data + AI Summit 2025 Keynotes / 2026 (Databricks, 171K) | https://www.youtube.com/playlist?list=PLTPXxbhUt-YX2FtEjfzzuPDDXxqRI6rLm ; https://www.youtube.com/playlist?list=PLTPXxbhUt-YV2itez3KGq_6FY1xgl8NKd | 32 / 35 | 16 / 19.5 | 5 / 9 | 507 / 684 | Standard | **C** â keynotes and clips only; the 700+ breakouts are on databricks.com, not YouTube |
| 52 | Hugging Face â Post-training Agents workshops (156K) | https://www.youtube.com/playlist?list=PLo2EIpI_JMQvQZm-kVlz4wY1vWF0LBcf5 | 7 | 89 | 7 | 620 | Standard | **A/B** â agent evals + RL workshops (long); HF has no conference playlists |
| 53 | Ray Summit 2025 â Keynotes / Lightning; Ray + AI Infra Summit NYC 2025 | â¦PLzTswPQNepXnD-PksryocyeOPdK6CyZw6 ; â¦PLzTswPQNepXlYOwfRKUGyg4tcAxebaBWm ; â¦PLzTswPQNepXlWVHzNpyWxyvyzeOV-5-uA | 11 / 25 / 9 | 36 / 16 / 30 | 4 / 3 / 9 | 365 / 400 / 268 | Standard | **A/B** â add-ons to #2 |

Not on YouTube as full sessions (verified): **MLSys 2025** (134 recordings on mlsys.org via SlidesLive, https://mlsys.org/virtual/2025/recorded-events); **Snowflake Summit 2025** (snowflake.com/summit/on-demand only); **Databricks DAIS 2025 breakouts** (databricks.com); **NVIDIA GTC full sessions** (nvidia.com/on-demand); **Microsoft Ignite 2025 breakouts** (ignite.microsoft.com; YouTube has only the MVP theatre playlist https://www.youtube.com/playlist?list=PLlrxD0HtieHi5KXOFyeMkZbq226jkxRzh); **Vercel Ship 2025 (June NYC)** sessions are on vercel.com/ship (only "Ship AI 2025" is on YouTube); **Strange Loop** ended in 2023 (no successor playlists).

## Table 2 â Individual channels (ranked by fit)

2025â26 volume is **estimated** from upload-date sampling (videos/yr Ã avg length of the latest 60) unless marked exact.

| # | Channel | URL | Subs | Cadence | Typical length | Est. 2025â26 minutes | Fit / verdict |
|---|---|---|---|---|---|---|---|
| 1 | Latent Space | https://www.youtube.com/@LatentSpacePod | 562K | ~130â150/yr (item 250 dated 2025â02â28 â ~255 videos in 2025â26) | 55â70 min; 59/60 â¥20 min | ~13,800 | **A** â practitioner interviews + AIE talk reposts; dedupe against AI Engineer channel |
| 2 | AAIF Live (formerly the MLOps Community channel; already known â sizing only) | https://www.youtube.com/channel/UCG6qpjVnBTTT8wLGBygANOQ | 41.6K | ~330 videos in 2025â26 (1,345 total) | 32 min avg; 812/1,345 â¥20 min | ~10,500 | **A** â hosts the AI in Production 2025 talks (evals, guardrails, MLflow) |
| 3 | Hamel Husain | https://www.youtube.com/channel/UC__dUuqF5w4OnbW221JxmKg | 22.4K | ~65/yr | 22 min avg; half â¥20 min (eval office hours 50â90 min) | ~2,900 | **A** â evals, agent retrieval, OCR pipelines |
| 4 | Jason Liu | https://www.youtube.com/@jxnlco | 9.2K | ~30/yr (last upload 2026â07) | 45 min; 56/60 â¥20 min | ~2,000 | **A** â RAG/evals interviews (Reducto, production logs) |
| 5 | Sebastian Raschka | https://www.youtube.com/@SebastianRaschka | 104K | 23 videos in 2025â26 (exact) | 70â150 min lectures | 1,701 (exact) | **A** â build LLM / reasoning model from scratch series |
| 6 | IndyDevDan | https://www.youtube.com/@indydevdan | 157K | ~53/yr | 32 min; 56/60 â¥20 min | ~3,300 | **A/B** â agentic coding workflows; opinionated, some hardware/off-topic |
| 7 | Umar Jamil | https://www.youtube.com/@umarjamilai | 94.3K | 1 video in 2025â26 (exact) | 19.6 h single video | 1,175 (exact) | **B** â distributed training from first principles; low cadence |
| 8 | Andrej Karpathy | https://www.youtube.com/@AndrejKarpathy | 1.81M | 2 videos in 2025â26 (exact), none since 2025â02 | 2â3.5 h | 343 (exact) | **A** content, tiny volume |
| 9 | Trelis Research | https://www.youtube.com/@TrelisResearch | 26.4K | ~110/yr, many <5 min product clips | 18 min avg; 19/60 â¥20 min | ~4,000 (â1,300 if â¥20 min only) | **B** â fine-tuning, tool guards, transcription models |
| 10 | Sam Witteveen | https://www.youtube.com/@samwitteveenai | 148K | ~125/yr | 17 min; 16/60 â¥20 min | ~4,150 | **B** â model/agent walkthroughs, mostly <20 min |
| 11 | Yannic Kilcher | https://www.youtube.com/@YannicKilcher | 334K | ~15 in 2025â26 (last 2026â03) | 37 min paper analyses | ~550 | **B** â research papers, not systems |
| 12 | Nate B Jones (AI News & Strategy Daily) | https://www.youtube.com/@NateBJones | 332K | ~200/yr | 24 min; 37/60 â¥20 min | ~9,800 | **C/B** â strategy/news commentary, not engineering |
| 13 | ThePrimeTime (ThePrimeagen) | https://www.youtube.com/@ThePrimeTimeagen | 1.17M | ~145/yr | 20 min | ~5,900 (coding-agent subset maybe 15â20%) | **C/B** â reaction content; cherry-pick agent episodes |
| 14 | Matt Pocock | https://www.youtube.com/@mattpocockuk | 477K | ~30/yr | 11.5 min; 3/60 â¥20 min | ~670 | **C/B** â skills/agent setup videos, mostly short |
| 15 | AI Jason | https://www.youtube.com/@AIJasonZ | 236K | ~26/yr | 15 min | ~780 | **C** â consumer/product-oriented |
| 16 | CoreWeave (the former Weights & Biases channel, rebranded) | https://www.youtube.com/channel/UCBp3w4DCEC64FZr4k9ROxig | 70.1K | high, mostly 2âmin clips | 22 min avg; 32/60 â¥20 min | n/a | **C** â marketing clips now; W&B Fully Connected 2025 keynote exists but no talk playlist |
| 17 | Chip Huyen | https://www.youtube.com/@chiphuyen | 5.2K | inactive (2 videos, last 2021) | â | 0 | Not a fit |

## Recommended first batch (~10 units, â16,000 min â 267 h)

| Unit | Playlist(s) | Min |
|---|---|---|
| 1 | AWS re:Invent 2025 â Artificial Intelligence | 3,238 |
| 2 | Ray Summit 2025 Breakouts + 2026 Breakouts + 2026 vLLM | 4,158 |
| 3 | Microsoft Build 2025 AI/Copilot/Agents + MCP at Build 2025 (dedupe overlap) | ~3,600 |
| 4 | LangChain Interrupt 2025 + 2026 + 2026 NYC | 1,165 |
| 5 | OpenAI DevDay 2025 + 2026 | 825 |
| 6 | Anthropic Code w/ Claude + Developers playlist | 988 |
| 7 | PyTorch Open Agent Summit + AI Infra Summit + Measuring Intelligence Summit 2025 | 837 |
| 8 | CNCF AI Day NA 2025 + EU 2025 + AI+Inference Day 2026 + Agentics Day MCP 2026 (CCâBY) | 1,720 |
| 9 | Linux Foundation AI_dev Europe 2025 (CCâBY) | 2,061 |
| 10 | InfoQ QCon AI New York + QCon AI Boston + QCon SF 2025/2026 uploads (title-filter) | ~3,000 |
| | **Total** | **â21,600** (â16,000 if QCon SF and Build 2025 are title-filtered to AI) |

Second wave if budget allows: Latent Space channel (~13,800 min, highest-value single channel but dedupe vs AI Engineer), Hamel Husain + Jason Liu + Raschka (~6,600), Microsoft Build 2026 agent/model/dev-tool playlists (~2,800), Google "AI at I/O" 2025+2026 (1,248), Vercel Ship AI 2025 (376), NVIDIA SGLang Summit 2026 (451).

## What I could not verify

- **Cursor, Devin (Cognition), Replit developer events**: no event playlists found; the `@cursor_ai` playlists tab failed to load. Not verified.
- **MLOps World / GenAI Summit 2025 (Austin)**: no official recordings playlist found; only an AI Makerspace livestream. Not verified.
- **Microsoft Ignite 2025 breakouts on YouTube**: only MVP theatre sessions found on the Microsoft Developer channel; the ~478 breakouts appear to live on ignite.microsoft.com.
- **KubeCon 2025/2026 AI-track share**: the "~15â20%" is a title-based impression, not a count.
- **InfoQ QCon London 2025**: no InfoQ playlist exists for it; talks are on infoq.com and may be scattered on the channel.
- **Hugging Face events**: no conference playlists on the channel; only workshop/course playlists.
- **Creator-channel 2025â26 totals** are cadence extrapolations (Latent Space, Hamel, Jason Liu, IndyDevDan, Trelis, Witteveen, Nate B Jones, PrimeTime, Pocock, AI Jason); Raschka, Karpathy, Umar Jamil are exact.
- **Licenses**: CCâBY confirmed by sample on CNCF and Linux Foundation playlists; every other playlist sampled showed standard YouTube license. I sampled one video per playlist, not every video.
- Google for Developers subscriber count did not scrape (page variant); all other counts are from the channel's `subscriberCountText`.
