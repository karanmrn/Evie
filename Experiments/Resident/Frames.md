# Where does a voice turn end?

Manual, synthetic replay on Apple Silicon. Same dependencies and pinned model as [the complete-clip comparison](README.md). No listening, playback, app integration or commands. From this directory:

```sh
swiftc ../../SpeechActivity.swift FrameGate.swift FrameTests.swift -o /tmp/frame-tests && /tmp/frame-tests
bash run.sh /path/to/ggml-small.en.bin frames > /tmp/frames.csv
python3 frames.py /tmp/frames.csv
```

Confirm MTL0 in stderr. The detector consumes 20 ms frames. A single warm Small English context decodes accumulated buffers, not individual frames. Eight synthetic streams (four voices, clean and nominal +6 dB rumble/broadband noise relative to aggregate rendered phrase RMS). Noise continues through gaps. Each stream starts with one second of ambient sound. The first 500 ms seed the noise floor, a favorable assumption. Then ten phrases separated by at least 1.2 s. The first two join separately generated “Hey Evie” and “what time is it” with 200 or 450 ms between trimmed edges. The other eight reuse the original text prompts. No reset at phrase boundaries; the labels just group emissions by time. Pre-roll covers up to 400 ms including onset. Discard overlong turns after ten seconds until quiet.

Every policy sees the same frames. Raw waits 400 ms; filtered applies two DC blockers to the detector only, never Whisper's input. Fast waits 260 ms, patient 600 ms. Adaptive runs both timers. A fast transcript addressed to Evie with at least four whitespace-separated command words commits early; otherwise wait for the patient result. An early commitment consumes the rest of the patient window. This heuristic was developed on these fixtures: it can truncate a longer question after four words, miss another turn, and cost a second decode. It does not establish general language understanding.

Delay is simulated audio time from last clean sample above 0.005 absolute amplitude to the emitting endpoint, plus measured inference time for the emitted result. It excludes discarded speculative work, scheduling, capture, gate overhead, queueing, model response and playback. Replay is not paced in real time. Negative endpoint offsets can signal clipping. Inspect missing/split counts alongside latency. A hit is any accepted address in the label interval; full means the normalized tail matches all four question words. Paused success requires a single complete emission. Not a false-wake rate per hour.

## Observations (M5 Max, [400 phrase-policy rows](frames.csv))

All policies got all eight seamless questions. Patient kept 15/16 paused questions whole, fast only 4/16, raw 7/16 and filtered 8/16. Adaptive kept 15/16 while reducing seamless-question median delay from 678 to 336 ms clean and 536 to 189 ms noisy (four per condition). Early endpoints in noise can indicate under-detection rather than better performance. Bare greetings still wait. Adaptive and patient each got 21/24 ordinary positive wakes; every policy falsely opened on the same noisy Karen vehicle phrase. Do not ship as a trigger. Next tests need held-out, longer questions with mid-sentence pauses and back-to-back speech, time-paced inference and independent acoustic evidence.
