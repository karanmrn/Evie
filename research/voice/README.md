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

## Reproduce client timing

The [macOS and tracing index](https://github.com/morluto/awesome-reverse-engineering/tree/56d68984de8cea8c94595bee66c99775a08ce380) is a tool directory, not evidence about voice engines. For Evie's own code we can time the publishing boundary directly without instrumenting third-party processes. Start a local LM Studio server with an installed model, then run:

```sh
mkdir -p .build
swiftc Ollama.swift LMStudio.swift Tests/FirstText.swift -o .build/first-text
.build/first-text google/gemma-4-e4b
```

This sends a fixed synthetic prompt. The probe reports client callback timing, not pixels or audio. Compare like-for-like warm and cold samples separately.

## Learning from corrections (proposal only)

[Reef](https://github.com/Human-Agent-Society/reef/tree/db3c6924941c6aaa6d436a0e250e7d21fdf635eb) separates serving, feedback, candidate updates and evaluation. Its [ReasoningBank recipe](https://github.com/Human-Agent-Society/reef/blob/db3c6924941c6aaa6d436a0e250e7d21fdf635eb/recipes/reasoning_bank/README.md#L37-L50) turns lessons into reusable skills. The [example policy](https://github.com/Human-Agent-Society/reef/blob/db3c6924941c6aaa6d436a0e250e7d21fdf635eb/recipes/reasoning_bank/README.md#L77) accepts every valid tree. Do not use that default for personal behavior.

For example, after an explicit “you cut me off”, offer a reversible longer pause preference. Replay candidate timing over synthetic pause patterns and held-out false wakes. Reject any new unintended dispatch, clipped turn or stale response after Stop. Compare response latency and ask before activation. Keep the previous setting for undo. A learned preference must never enable a permission, run code or modify safety rules. Do not collect calls, ambient audio or personal notes for training. No Reef runtime added.

## Evidence and limits

On one warm local Gemma 4 E4B run with the prompt “Explain how rain forms in eight numbered steps of about 15 words each.”, the old client returned after 2.17 s. A SwiftUI companion observer on the new build saw four characters at 0.20 s, 41 text updates and completion at 2.06 s. Native offscreen panels captured at 500 ms illustrate the change. Stop during generation did not overwrite the paused state. Apple returned multiple snapshots. Ollama has parser coverage only. These measurements exclude microphone input, cold start and display scanout.

Next: measure real room speech, end-of-turn cuts, cancellation, cold loads and p50/p95 across many trials. Do not shorten silence thresholds further based on model-only timing.
