# Matched English wake replay

[All 24 pairs](results.csv) scored. Apple detected 10/12 positives (6/6 clean, 4/6 noisy) versus Whisper 7/12 (4/6 clean, 3/6 noisy). The difference came from bare greetings: 6/6 versus 3/6. Both recovered 4/6 complete questions, but Apple got 3 clean and 1 noisy versus Whisper’s 2 and 2. Both rejected all 6 Siri controls. Apple falsely woke on 5/6 “Hey Eva” clips versus Whisper 0/6. Neither configuration won on both detection and false wakes.

A second run with the [Whisper initial prompt](hint.csv) “Hey Evie” scored all 24 pairs. Whisper caught all six standalone greetings but none of the six wake-plus-question clips, accepted 5/6 Eva controls and rejected all six Siri clips. Apple totals were unchanged. The prompt is decoder context, not an acoustic keyword detector. Do not enable either Whisper variant for ordinary listening based on these fixtures.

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
