# Silent speech prewarm

Run from the repository root on macOS with Swift 6 and the installed Samantha compact voice:

```sh
bash Experiments/SpeechWarm/run.sh
```

The runner builds in a temporary directory, checks the PCM classifier with synthetic buffers, then runs six cold/warm pairs, reversing order every other pair. Each row comes from a new process with its own synthesizer. The probe only uses `AVSpeechSynthesizer.write(_:toBufferCallback:)`; it does not use an audio output, capture any input, or save audio. All phrases are fixed neutral text. [`results.csv`](results.csv) is one run on Apple M5 Max, macOS 27.2.1, Swift 6.4.2.

## Protocol

- **Cold vs. prewarm:** both arms select compact `en-US` Samantha before timing. The warm arm renders “Ready.” to discarded buffers and waits for the end before requesting the same first-turn phrase as cold. There is no intentional delay after prewarm.
- **Mid-conversation reuse:** after the first turn drains, wait 500 ms and render a different phrase on the same synthesizer in both arms.
- **Cancellation:** request `stopSpeaking(at: .immediate)` once meaningful PCM has arrived for a long synthetic phrase and before its first terminal callback. Immediately submit a recovery turn on the same synthesizer. Snapshot the cancelled request's own callback counters when recovery completes. Compare against an uncancelled render of the same long phrase on that synthesizer.
- **Latency:** monotonic time from just before `write` to entry of the first callback with at least eight samples on one channel above 0.001 full scale in absolute value. Zero- and one-frame end markers never qualify, nor does a quiet/zero-filled data buffer. `*_quiet` counts nonterminal buffers before first meaningful PCM. All 12 first turns skipped one quiet callback. This measures buffer delivery, not audible onset, voice lookup, or process startup. Fresh client processes do not flush OS speech-service caches.

## Findings

- **First turn:** cold median **586.65 ms** (537.57–674.90); prewarmed **106.13 ms** (86.65–128.27). The median within-pair savings was **466.56 ms**.
- **Prewarm cost:** median **461.53 ms** to drain. If done serially at reply time rather than ahead of it, median warmup plus first-turn latency was **572.72 ms** (sum within each warm trial, excluding the small handoff between requests). The main benefit is moving work off the first-turn path.
- **Reuse:** after 500 ms, median **24.30 ms** in the cold-start arm and **21.47 ms** in the prewarmed arm. This tests one short gap, not warm retention across longer idle periods.
- **Cancellation was unreliable:** `stopSpeaking` returned `false` in **12/12** trials. In **10/12**, the cancelled callback still received 1,206–1,207 more data buffers by the time recovery completed (uncancelled control: 1,204 total). The other two received three more each. Five trials received two end markers; one received none by the snapshot. Recovery produced meaningful PCM in every trial, but took **154.13–222.46 ms** in the ten long-tail cases versus **7.93–8.18 ms** in the other two. The stop-call duration and first end-marker timestamp do not prove that rendering stopped.

**Takeaway:** prewarm helped when it finished before the first turn. Do not rely on `stopSpeaking` or a terminal callback alone to fence late buffer delivery. No production code changed.
