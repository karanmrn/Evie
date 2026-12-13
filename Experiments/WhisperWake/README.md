# Matched English wake replay

[All 24 pairs](results.csv) scored. Apple detected 10/12 positives (6/6 clean, 4/6 noisy) versus Whisper 7/12 (4/6 clean, 3/6 noisy). The difference came from bare greetings: 6/6 versus 3/6. Both recovered 4/6 complete questions, but Apple got 3 clean and 1 noisy versus Whisper’s 2 and 2. Both rejected all 6 Siri controls. Apple falsely woke on 5/6 “Hey Eva” clips versus Whisper 0/6. Neither configuration won on both detection and false wakes.

A second run with the [Whisper initial prompt](hint.csv) “Hey Evie” scored all 24 pairs. Whisper caught all six standalone greetings but none of the six wake-plus-question clips, accepted 5/6 Eva controls and rejected all six Siri clips. Apple totals were unchanged. The prompt is decoder context, not an acoustic keyword detector. Do not enable either Whisper variant for ordinary listening based on these fixtures.

## Extended challenge

[64 matched clips](challenge.csv), four synthetic voices including Moira. Each engine heard identical quantized audio. Positive cases: Hey Evie, Hello Evie, and Hey Evie what time is it. Negative cases: the existing Siri and Eva prompts plus Hey Ivy, I spoke to Evie yesterday, and Hey EV chargers are expensive. One clean and one +6 dB version per case. The deliberately confusable negatives are a stress test, **not** a room false-wake rate. Seeds depend on grid size, so the earlier 24 clips are not a matched baseline.

- Focused Apple: 12/12 clean and 8/12 noisy wakes, 6/8 full questions. 20/40 false opens (Eva 5, Ivy 7, EV 8). Not the broad-hint default.
- Unprompted Base English: 10/12 and 6/12, 4/8 full, 0/40 false opens.
- Unprompted Small English: 12/12 and 10/12, 8/8 full, 1/40 false opens (EV). Its two misses were noisy standalone Hey Evie greetings.
- Require Apple and Small, keep Apple text: 18/24 wakes and 1/40 false. Let Small rescue Apple rejections: 24/24 but 20/40 false. Neither combination fixes both problems. These offline combinations do not authorize any commands.

Median CPU-only CLI wall times including process launch, model loading and inference were 964 ms (Base) and 2,589 ms (Small). Apple ran first; the Whisper order alternated. Concurrent builds and other local work can affect timing. Not warm streaming performance. No production integration. Investigate resident inference and held-out noise and long-form negatives before considering a switch.

Use the same MIT repository and revision below for `ggml-small.en.bin` (487,614,201 bytes, SHA-256 `c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d`). No automatic downloads.

```sh
bash run.sh /path/to/ggml-base.en.bin --challenge /path/to/ggml-small.en.bin > /tmp/challenge.csv
python3 -B challenge.py /tmp/challenge.csv
python3 -B -m unittest test_challenge
```

The recorded comparison began on `ae17906` before the EV-alias guard in #62. The runner uses the checked-out matcher; to reproduce the historical matcher, copy the experiment directory into a disposable worktree at that revision. Never compare results from different matchers as if only the model changed. The scorer rejects incomplete grids and recognizer errors.

## Reproduce

From `Experiments/WhisperWake` on macOS with Swift, ffmpeg, the three local voices, on-device US English Speech and whisper-cli already available:

```sh
bash run.sh /path/to/ggml-base.en.bin > /tmp/evie-wake.csv
awk -f summary.awk /tmp/evie-wake.csv
bash run.sh /path/to/ggml-base.en.bin --hint > /tmp/evie-hint.csv
awk -f summary.awk /tmp/evie-hint.csv
```

`run.sh` verifies SHA-256 and runs scoring tests first. Model: ggerganov/whisper.cpp base.en (MIT), revision `5359861c739e955e79d9a303bcbc70fb988958b1`, SHA-256 `a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002`. Recorded on macOS 27.2.1 (26B131), whisper.cpp 1.9.6. No downloads, playback or capture.

## Protocol

WakeASR's `Replay.swift` renders Samantha, Daniel and Karen at 175 wpm via `say -o`: “Hey Evie”, “Hey Evie what time is it”, “Hey Siri what time is it” and “Hey Eva”, in that order. Each gets a clean and +6 dB whole-clip RMS version with seeded rumble plus broadband noise (seed 42 + zero-based prompt index across voices). Peak normalize to 95%, quantize once to mono 16 kHz PCM16; Apple gets those samples as floats and ffmpeg wraps the same bytes in WAV for Whisper.

Apple runs first, on-device en-US `.search` with the “Hey Evie” hint. Whisper runs CPU English without temperature fallback, unprompted by default or with an initial prompt when explicitly selected. This compares configurations, not equal contextual bias. Top final only: `Core.swift` `wakeCommand` and unarmed `voiceTurn` decide activation (`wake` or `full`); `full` also requires exactly the four question words ignoring case and punctuation. `reject` means no activation. Apple errors/timeouts exclude the pair (exit 2); process failures abort. The summary rejects incomplete grids.

Three synthetic voices and one noise draw per utterance cannot predict live partial triggers, human speech accuracy, latency or false wakes per hour. Local voice and ASR updates can change results.
