# Evie: local dictation latency and noise handling

## Scope and conclusion

Source/documentation-only review of public GitHub snapshots via the installed `gh-axi`; followed the supplied escaped REA skill's source-analysis route. No installation, target execution, binary analysis, account-data access, delegation, or copied implementation code. Repository HEAD snapshots below are not verified release builds. **No end-to-end latency or noise-accuracy measurements were performed.**

Most transferable lesson: separate microphone readiness, model cold start, first hypothesis, stable text, and stop-to-delivery latency. VAD removes/selects audio; it is not acoustic denoising or speaker isolation. Fast previews can coexist with slow or conservative finalization.

## Observed evidence (not runtime claims)

### Handy — streaming plus explicit boundary protection

Snapshot `cjpais/Handy@da0efb5e43273ce8bd5901362079726b9843d62d`.

- [Capture setup, thresholds and smoothing](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/src-tauri/src/managers/audio.rs#L426-L494): selected Silero threshold 0.3 or Earshot 0.5; time-based smoothing converted to each detector's frame size (32 ms versus 16 ms). These probabilities are backend-specific, not comparable measures of noise robustness.
- [Timing definitions and rounding tests](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/src-tauri/src/audio_toolkit/vad/mod.rs): nominal prefill 450 ms, offline hangover 450 ms, streaming hangover 1,650 ms, onset 60 ms. Silero conversion yields 15/15/52/2 frames respectively (480/480/1,664/64 ms). These are audio-selection settings, **not measured response times**.
- [Smoothing implementation and tests](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/src-tauri/src/audio_toolkit/vad/smoothed.rs): consecutive voiced frames confirm onset; buffered pre-roll recovers beginnings; hangover retains post-speech frames. Tail diagnostics count withheld voiced frames, including a test where stopping during unconfirmed onset withholds speech. Inference: transient rejection trades against short/quiet-word retention; pre-roll mitigates, but cannot guarantee recovery.
- [Live decoding](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/src-tauri/src/managers/transcription/live.rs): supports streamed or chunked decode during capture, committed/tentative previews, and batch fallback for unavailable/empty live results. Inference: overlapping compute with recording can reduce post-stop work; fallback can create a long latency tail. This does not establish which models/settings select each mode.
- [Stop handling](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/src-tauri/src/managers/audio.rs#L1337-L1370) explicitly distinguishes user-configured extra recording buffer from streaming hangover; do not equate a 1.65 s audio tail with mandatory 1.65 s capture after key release.

### VoiceInk — reusable local context, optional VAD, conservative stable text

Snapshot `Beingpax/VoiceInk@baf4556c6d62d70d2f85d4526f39bca26d362c0f`.

- [Whisper service](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/VoiceInk/Infrastructure/Providers/Transcription/Whisper/WhisperTranscriptionService.swift) reuses the provider's matching loaded model, otherwise loads a context; unshared contexts are released. [Warmup coordinator](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/VoiceInk/Features/ModelLibrary/State/WhisperModelWarmupCoordinator.swift) schedules sample transcription for models with a CoreML encoder. This shows mechanisms/intended routing, not that warmup always runs or saves a measured duration.
- [Whisper invocation](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/VoiceInk/Infrastructure/Providers/Transcription/Whisper/LibWhisper.swift#L77-L126): optional VAD requires both a user setting and available model; threshold 0.50, minimum speech 250 ms, minimum silence 100 ms, speech padding 30 ms, overlap parameter 0.1. It also disables decoded-text carryover and sets temperature 0.2. Inference: VAD can avoid decoding non-speech, but minimum-duration decisions need short-utterance tests; context suppression may limit repetition while losing useful context. The 100 ms parameter is not an end-to-end endpoint guarantee.
- [FluidAudio word agreement](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/VoiceInk/Infrastructure/Providers/Transcription/FluidAudio/Streaming/WordAgreementEngine.swift#L40-L158) defaults to three confirmations, five words, pass confidence 0.15 and boundary-word confidence 0.6. [Sentence rule](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/VoiceInk/Infrastructure/Providers/Transcription/FluidAudio/Streaming/WordAgreementEngine.swift#L245-L266) retains the last two sentences as hypothesis. Inference: stable insertion can lag previews substantially. These defaults are not proof of effective scheduling or universal VoiceInk behavior.
- [Output filtering](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/VoiceInk/Features/Recording/Processing/TranscriptionOutputFilter.swift#L3-L43) removes tag blocks and bracketed/parenthesized/braced text before filler cleanup. This is text cleanup, not noise cancellation; legitimate literal notation can be deleted. Call-site coverage was not traced across every provider.

### Buzz — useful counterexample: batching and overload matter

Snapshot `chidiwilliams/buzz@36daad850572452fcee078f5f016ce5167964795`; live transcription comparator rather than proof of system-wide dictation integration.

- [Recording worker](https://github.com/chidiwilliams/buzz/blob/36daad850572452fcee078f5f016ce5167964795/buzz/transcriber/recording_transcriber.py#L57-L154): base batch is five seconds; append-and-correct uses configurable step and retains 1.5 s overlap (versus 0.15 s configured otherwise). Processing waits for a full batch, checks RMS against user silence threshold, and polls with 0.5 s sleeps. Inference: a fast recognizer alone cannot remove batching/polling delay.
- [Callback and silence cut](https://github.com/chidiwilliams/buzz/blob/36daad850572452fcee078f5f016ce5167964795/buzz/transcriber/recording_transcriber.py#L463-L508): drops incoming blocks once the queue reaches its cap (configured as three batches); finds a quiet cut in the final 1.5 s using 20 ms RMS windows below half the region mean. This is energy gating, not semantic speech detection; a fan, keyboard, or quiet voice can defeat it. Overflow can lose audio, not merely postpone results.
- [Public usage documentation](https://github.com/chidiwilliams/buzz/blob/36daad850572452fcee078f5f016ce5167964795/docs/docs/usage/2_live_recording.md#L21-L28) explicitly describes shorter steps increasing compute load and hiding unconfirmed text increasing latency. Its claim of “only correct transcripts” is documentation wording, not an accuracy guarantee established here.

### whisper.cpp — lower-level baseline, not a complete dictation product

Snapshot `ggml-org/whisper.cpp@c331e9ca30b539cb5104150cabd654b6d6cd011c`.

[Stream example documentation](https://github.com/ggml-org/whisper.cpp/blob/c331e9ca30b539cb5104150cabd654b6d6cd011c/examples/stream/README.md) calls itself naive: half-second updates; step-zero mode uses basic VAD and transcribes the last configured window after silence. Its example 500 ms step is cadence, not measured first-token latency. Distinguish this basic stream-example VAD from VoiceInk's whisper VAD integration and Handy's Silero/Earshot capture paths.

## License boundary

- Handy: [MIT](https://github.com/cjpais/Handy/blob/da0efb5e43273ce8bd5901362079726b9843d62d/LICENSE).
- VoiceInk: repository [LICENSE declares GNU GPL version 3](https://github.com/Beingpax/VoiceInk/blob/baf4556c6d62d70d2f85d4526f39bca26d362c0f/LICENSE); this file is abbreviated and links to the full terms. Do not infer an “or later” grant from this alone. Avoid copying/translating its implementation into Evie without a separate compatibility review.
- Buzz: [MIT](https://github.com/chidiwilliams/buzz/blob/36daad850572452fcee078f5f016ce5167964795/LICENSE).
- whisper.cpp: [MIT](https://github.com/ggml-org/whisper.cpp/blob/c331e9ca30b539cb5104150cabd654b6d6cd011c/LICENSE).

Repository licenses do not establish licenses for every dependency, model weight, bundled asset, trademark, or downloadable model. No code or model files are proposed for incorporation here. Independent ideas below are fresh design proposals, not a legal clean-room certification.

## Independent implementation proposals for Evie

1. Instrument monotonic timestamps for key-down, first captured frame, model-ready, first hypothesis, stable hypothesis, key-up, final decode, and successful insertion. Report each stage, cold/warm state, model and hardware rather than a single “latency” number; never log transcript/audio by default.
2. Own a bounded PCM ring buffer and a small explicit capture state machine. Evaluate semantic VAD with independently chosen pre-roll/onset/tail settings; keep raw audio available until finalization so VAD-discarded tails can be retried. No automatic persistent recordings.
3. Separate mutable preview from committed insertion. Give every recording a generation ID; cancellation/focus change invalidates late callbacks. Treat empty speech as empty, not an instruction to manufacture text. Bound fallback time and expose overload rather than silently dropping frames.
4. Reuse a model within a memory budget; warm only after explicit model selection/availability. Compare cold/warm savings against idle memory and energy. Do not keep the microphone open merely to warm the recognizer.
5. Preserve literal text in a verbatim mode. Prefer evidence-based non-speech rejection before ASR to blanket bracket deletion; display uncertainty rather than silently removing potentially meaningful words.

## Concrete future tests (not run; thresholds are proposed acceptance targets)

- **Latency:** same consented/non-private 1/5/20 s utterances, 30 cold and 100 warm trials per model/hardware; report p50/p95/max first-preview, stable-text and key-up-to-insertion separately. Initial warm target: p95 first preview <1 s and post-release insertion <700 ms; record misses, not just successful trials.
- **Noise matrix:** clean plus fan, keyboard, music and competing speech at 20/10/0 dB SNR; include noise-only clips. Measure WER, omitted first/last words, false insertions per minute, and VAD speech-frame recall. Compare VAD off/on and raw/filtered output. Provisional gate: no false insertions in 30 min noise-only, and no more than 2 absolute WER points regression on clean speech.
- **Boundary sweep:** “yes”, “no”, names and soft final consonants; start speech within 0/20/60/150 ms of activation and release within 0/20/60 ms of final word. Include a 200 ms mid-sentence pause and immediate stop during onset. Inspect sample coverage and word retention, not only transcript length; target zero boundary-word omissions in the fixed regression set.
- **State/load:** throttle decode below real time; cancel/restart 100 times; change focus/device mid-recording; simulate worker failure, empty result and memory eviction. Require bounded queues, explicit overflow, no stale/duplicate insertion, and exactly one terminal outcome per generation. Check final partial batches are drained rather than lost.
- **Literal text:** dictated parentheses, Markdown links, code identifiers, quoted fillers, multilingual punctuation and acronyms. Require verbatim mode to preserve intended content; quantify each cleanup-induced deletion separately from ASR error.

## Limitations / question status

Latency mechanisms: answered at selected-source level; actual product timing unresolved. Noise-handling mechanisms: partially answered; no measured robustness, denoiser quality, far-field/echo performance or speaker separation established. Licenses: top-level declarations verified, transitive/model licensing unresolved. No app builds, benchmarks, binaries, private recordings, authenticated application sessions or cloud-provider tests were used. Public API requests were limited to repository source/docs metadata and content; no account endpoints. Snapshot source may differ from shipped versions, and unreviewed settings/call sites can change effective behavior. A product ranking would be unsupported by this evidence.
