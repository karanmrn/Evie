# Does removing rumble help Apple Speech hear “Hey Evie”?

**Keep bypass.** The filter removed two false wakes but rescued no positives. It still accepted Karen saying “Hey Eva”. This is an isolated experiment, not a production change.

## Measurements

macOS 27.2.1 (26B131), Apple silicon, Swift 6.4.2. [Standard order](results.csv) and [reversed order](reverse.csv) produced identical decisions by arm on all 30 clips. The reversal checks repeatability, not 30 new observations. Each arm returned 26 finals out of 30 attempts per pass.

- **Bare:** both detected all three +6 dB greetings. At −3 dB both rejected Daniel; Samantha and Karen returned error 1110 in both arms.
- **Seamless question:** both recovered the wake and complete question only for Daniel at +6 dB (1/6). The other five were final rejects, not just damaged question tails.
- **Siri:** both rejected all 6/6. **Near negatives:** raw falsely activated on 3/10 scored clips versus 1/10 filtered. All false wakes were “Hey Eva” at +6 dB; filtering fixed Samantha and Daniel only. At −3 dB Daniel and Karen's “Hey Eva” returned error 1110 in both arms. All six “Hey Stevie” clips were rejected.

Overall, each arm detected **4/10 scored positives** (4 activations in 12 attempts), with no activation at −3 dB. The two improved negatives share one phrase and noise level. These short synthetic replays cover only one noise spectrum, one question and one seed per clip. They do not measure real environments, partial-result triggers, continuous false wakes per hour or latency.

## Frozen comparison

Only the input filter changes. Each raw mix is paired with two cascaded one-pole high-pass stages (coefficient 0.057, about 150 Hz per stage, reset per file). This cheap causal filter targets low-frequency noise but also removes some voice energy. Both arms share a gain chosen from the larger peak to leave 5% headroom. The gain calculation is offline, not a proposed streaming implementation.

- `main.swift` fixes three voices (Samantha, Daniel, Karen), five prompts in ID order (0 “Hey Evie”, 1 “Hey Evie what time is it”, 2 “Hey Siri what time is it”, 3 “Hey Stevie”, 4 “Hey Eva”) and +6 and −3 dB SNR. Each question is a single synthesis call without a punctuation break or splice.
- `say -o` renders 175 wpm mono PCM16 at 16 kHz. `Replay.swift` adds seeded noise (one-pole low-pass of uniform noise plus 3.5% of the same broadband source). Seed = 42 + zero-based row number; SNR uses whole-file RMS including any synthesis padding. Different rows use different noise. No speech synthesis during recognition.
- Serial en-US `SFSpeechRecognizer`, on-device required, `.search`, only the canonical hint `Hey Evie`, 1,024-frame buffers, no partials. `first` is the first arm (0 raw, 1 filtered); each goes first 15 times. `--reverse` swaps order without changing inputs. No model preparation or installation, network fallback, capture, playback or app dependencies.
- Score only the top final transcript. Lowercase and split on non-alphanumeric characters. Require the first two tokens to be exactly `hey evie`; no aliases or fuzzy matching. `full` also has exactly `what time is it` remaining. Both `wake` and `full` count as activation; only `full` establishes intact question recovery. `reject` is a scored non-activation. Errors, unavailability and five-second timeouts are unscored, never correct rejections. CSVs omit transcripts.

## Reproduce

Use macOS with the listed voices, local US English recognition and Swift 6 already available. Run from `Experiments/WakeASR` without competing Speech jobs:

```sh
xcrun swift-format lint --strict *.swift
swiftc -swift-version 6 -warnings-as-errors *.swift -o probe
./probe --test
./probe > local.csv
./probe --reverse > local-reverse.csv
```

Run the replay commands separately: exit 2 means unavailable or incomplete recognition (inspect the CSV); 1 indicates a run failure. Temporary WAVs are removed on return. Exit 0 means every decision completed, not that accuracy passed. OS, voice and recognizer versions can change results.
