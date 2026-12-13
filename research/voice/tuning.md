# Wake hint replay

**Integration decision:** The narrow hint helped some speakers but cost bare-name accuracy. On a separate synthetic test of three voices (Daniel, Karen, Samantha), the focused hint accepted 6/6 “Hey Evie” samples with and without a question, but only 1/3 bare “Evie” samples. Three greeting hints accepted 5/6 and 3/3 respectively. Both accepted 6/6 “Hello Evie” samples, 3/3 previous pink-noise greetings, and rejected five negative controls. Do not extrapolate to live speech. Evie uses the three-hint set initially and focuses subsequent wake requests only after an explicit Check wake hears Siri. Mute clears focus. Follow-ups do not use greeting bias. Replay either with Tests/WakeReplay.swift (set FOCUS_HEY=1 for focused mode).

**Initial research recommendation:** trial `request.contextualStrings = ["Hey Evie"]` only in the `!armed` search branch of `Voice.swift` (keep the existing list for armed follow-ups). Keep `Core.swift` unchanged. Before shipping, check bare “Evie”, “Okay Evie”, command fidelity and noisy replay for regressions. This experiment changes no production behavior.

On macOS 27.2.1 (arm64, Swift 6.4.2), Samantha at 175 wpm saying “Hey Evie” produced a matching partial but **final “Hey Siri” only without hints**, twice. The current list and phrase-only hint both matched that sample. This reproduces the substitution in Apple Speech, not under the current app settings. A matching partial is not evidence that a later Siri result should be accepted.

With identical files replayed per variant, final `wakeCommand` hits out of 12 positives were **5 phrase-only**, 2 current, 0 name-only, 1 no hints. Phrase-only added both Samantha 150 cases and the isolated greeting at 200, losing no baseline hits. Eddy missed all six positives under every variant. Each variant had **0/24 negative files with any match**, including partials. A separate Samantha-only pass gave identical flags for all 72 requests; repeats aren't counted as independent samples. This is clean, unpaced file replay, not live accuracy or a guarantee about other voices. A hit measures wake acceptance, not correct command text.

## Reproduce from repo root (bash, installed voices and offline en-US Speech required)

```bash
set -eu
d=$(mktemp -d)
swiftc Core.swift Tests/WakeTuning.swift -o "$d/tune"
files=()
for voice in 'Eddy (English (US))' Samantha; do
  for rate in 150 175 200; do
    for phrase in 'Hey Evie' 'Hey Evie, how are you?' 'Hey Siri' 'Hey Siri, how are you?' 'I spoke to Evie yesterday' 'Hey Alexa'; do
      f="$d/${#files[@]}.wav"
      say -v "$voice" -r "$rate" -o "$f" --data-format=LEI16@16000 -- "$phrase"
      files+=("$f")
    done
  done
done
"$d/tune" "${files[@]}"
```

Each six-file group starts with two positives then four negatives. Sample numbers start at 1. `anyMatch` includes final and partial results; `finalHeySiri` checks only the top final's case-folded words, ignoring punctuation. The probe uses public `SFSpeechAudioBufferRecognitionRequest` with `.search`, on-device recognition and 1024-frame buffers. Exit 2 means incomplete, not a miss. No microphone, custom model, transcript logging or matcher changes.
