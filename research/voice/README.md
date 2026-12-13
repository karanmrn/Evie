# Voice latency field notes

The [REA skill](https://github.com/morluto/rea/blob/22f3292724fdc3f0011ceadfdda230f961cbdb59/.agents/skills/reverse-engineer-anything/SKILL.md) directs ordinary public source analysis to repository tools. Five parallel reviews used that route. No proprietary executable inspection or upstream code import.

- [Clicky](clicky.md) — distinguish partial recognition from committed dictation; the public project is not today's proprietary HeyClicky.
- [Always-on agents](always.md) — conserve attention and distinguish detecting a wake from authorizing an action.
- [Local dictation](local.md) — avoid waiting for an entire clip before showing provisional text.
- [Realtime frameworks](realtime.md) — separate endpointing, generation, playback and cancellation.
- [Discovery snapshot](trending.md) — recent projects by stars under a specific query, not a live trending leaderboard.

## Implemented experiment

Recognized, addressed speech can appear before the turn is committed. No ordinary ambient text is displayed outside explicit diagnostic mode. A false wake can still show a caption; shared screens are not private. Partial captions never trigger model requests themselves. Wake-only and addressed partials wait 700 ms and 800 ms respectively after revisions; final results can arrive sooner. These are provisional thresholds, not a VAD model.

LM Studio SSE and Ollama NDJSON expose only message content. Publish the first available text, coalesce subsequent local server UI updates to about 25 Hz, and use Apple's cumulative snapshots as replacements. Speech still starts only on completion. Avoid redraws of unchanged wave geometry.

## Evidence and limits

On one warm local Gemma 4 E4B run with the prompt “Explain how rain forms in eight numbered steps of about 15 words each.”, the old client returned after 2.17 s. A SwiftUI companion observer on the new build saw four characters at 0.20 s, 41 text updates and completion at 2.06 s. Native offscreen panels captured at 500 ms illustrate the change. Stop during generation did not overwrite the paused state. Apple returned multiple snapshots. Ollama has parser coverage only. These measurements exclude microphone input, cold start and display scanout.

Next: measure real room speech, end-of-turn cuts, cancellation, cold loads and p50/p95 across many trials. Do not shorten silence thresholds further based on model-only timing.
