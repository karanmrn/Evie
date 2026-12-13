# Emerging open voice projects — 2026-12-13

## Method and snapshot

At **2026-12-13 13:00 UTC**, queried the public GitHub repository search API via `gh-axi`, with `q=voice speech in:name,description created:2026-09-13..2026-12-13 fork:false`, `sort=stars`, `order=desc`, `per_page=10`. [Repeat the search](https://github.com/search?q=voice+speech+in%3Aname%2Cdescription+created%3A2026-09-13..2026-12-13+fork%3Afalse&type=repositories&s=stars&o=desc). This is a **recently created, currently star-ranked cohort**, not GitHub's trending feed or measured star growth. Search returned 6,222 matches; below are ranks 1–4 plus rank 10, chosen for Evie's local macOS voice relevance. Stars/forks are point-in-time, not pinned by commits; repeat the query to verify current numbers. Search indexing, keyword selection and popularity manipulation bias this sample. This is not a complete ranking of voice projects.

- **#1 [tiny-voca](https://github.com/n4ze3m/tiny-voca/blob/8ecb8f250ef9a7fea00a885662b80053e9de81ed/README.md)** — 1,032 stars / 121 forks; created Nov 14. Small English TTS; repository [Apache-2.0](https://github.com/n4ze3m/tiny-voca/blob/8ecb8f250ef9a7fea00a885662b80053e9de81ed/LICENSE).
- **#2 [speech.cpp](https://github.com/nyosegawa/speech.cpp/blob/88790e3c3e4b7879bbc090d9d524b5a499ddf9a3/README.md)** — 746 / 64; created Sep 29. C++ speech recognition, synthesis and voice activity detection; [MIT](https://github.com/nyosegawa/speech.cpp/blob/88790e3c3e4b7879bbc090d9d524b5a499ddf9a3/LICENSE).
- **#3 [Ming-3.0-tts](https://github.com/inclusionAI/Ming-3.0-tts/blob/c88c023ea6ccc08fd1e7a1d289cb6246c21deff1/README.md)** — 717 / 87; created Oct 19. Multilingual TTS and voice cloning; repository [MIT](https://github.com/inclusionAI/Ming-3.0-tts/blob/c88c023ea6ccc08fd1e7a1d289cb6246c21deff1/LICENSE).
- **#4 [voice-isolator](https://github.com/inworld-ai/voice-isolator/blob/c73b3fab81a870410cbac50d2f05f25edc4d10aa/README.md)** — 691 / 61; created Nov 16. Speech isolation; repository [Apache-2.0](https://github.com/inworld-ai/voice-isolator/blob/c73b3fab81a870410cbac50d2f05f25edc4d10aa/LICENSE).
- **#10 [Arion](https://github.com/AstraFoundry/Arion/blob/0a7d3295c94b99fef1014da780ad12ea249547a1/README.md)** — 220 / 21; created Oct 12. Local-first dictation on macOS and Windows; repository [AGPL-3.0](https://github.com/AstraFoundry/Arion/blob/0a7d3295c94b99fef1014da780ad12ea249547a1/LICENSE). Its README describes on-device Qwen3-ASR through speech.cpp and optional cloud polishing; local-first is not a blanket offline guarantee.

Repository license metadata is not necessarily the license for weights, data, dependencies or generated audio. Check each artifact's terms before any integration; no legal compatibility conclusion is implied.

## Source inspection: Arion

Inspected public source at commit `0a7d3295c94b99fef1014da780ad12ea249547a1`, not a running release. [Hold handling](https://github.com/AstraFoundry/Arion/blob/0a7d3295c94b99fef1014da780ad12ea249547a1/apps/desktop/bootstrap/hold.go) distinguishes a tap from a hold, cancels a provisional solo session when a chord takes over, and cancels capture if input-monitoring permission is revoked. [Deferred activation](https://github.com/AstraFoundry/Arion/blob/0a7d3295c94b99fef1014da780ad12ea249547a1/apps/desktop/bootstrap/hold_pending.go) checks both pending-gesture identity and a listener generation before a timer may activate capture. Its [tests](https://github.com/AstraFoundry/Arion/blob/0a7d3295c94b99fef1014da780ad12ea249547a1/apps/desktop/bootstrap/hold_pending_test.go) exercise chord takeover, stale timers and revocation. These establish intended source behavior, not actual latency, accuracy, or privacy on a user's device.

## Independent ideas for Evie

Evie already uses on-device Apple speech recognition, generation guards, a wake-check and an explicit `askNow()` path (`Voice.swift`). Do not transplant Arion's code. Consider:

1. **Explicit push-to-talk as an opt-in alternative to wake listening**, building on `askNow()`. Start with an in-app control so it needs no new global input-monitoring permission. Cancel rather than submit a turn when a press is aborted or microphone permission is revoked. Decide separately whether a global shortcut justifies its permissions.
2. **Session-owned timers and callbacks:** keep a unique turn identity through permission requests, listening and release, so a delayed event from a previous press cannot start or submit a newer one. Keep the current on-device requirement and make unavailable recognition a visible failure, not a cloud fallback.

### Concrete acceptance tests to implement later

- With fake permission and recognition callbacks: press, cancel, press again, then deliver the first press's callback and timer; assert neither affects the second session or calls `receive`.
- Release during authorization or before audio starts: assert capture is not started later and no empty command is submitted; revoke permission during capture and assert the engine stops and no later callback submits.
- For a valid press, feed partial revisions and a final result; assert exactly one final command. Verify a canceled press submits zero, and toggling the mic off during playback or recognition leaves it off.
- On a real supported Mac, with explicit consent and networking blocked, check microphone indicator, tap/hold/release behavior and command delivery; compare end-of-speech-to-response latency with wake mode over a stated sample. Do not infer offline behavior or accuracy from source alone.

No project was installed or executed; no binaries or private/account data were inspected. These are hypotheses and proposed tests, not measured results.
