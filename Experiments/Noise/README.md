# Apple wake replay: FFmpeg noise suppression

**Recommendation: keep bypass.** The tested denoiser reduced waveform error on these pink-noise mixes, but recovered no wake in the scored pairs, lost one clean wake, and did not produce final decisions on either high-noise positive. This is an optional file experiment; it changes no app code or wake policy.

## Reproduce

From the repository root on macOS with Python 3.8+, the installed Samantha voice and local FFmpeg with `afftdn`:

```sh
python3 -B Experiments/Noise/compare.py         # DSP metrics only
python3 -B Experiments/Noise/compare.py --apple # also requires Swift and US English on-device Speech
```

Run `--apple` only when the host has headroom and no other Apple Speech tests are running. It compiles the existing `Tests/WakeReplay.swift` probe and runs one request at a time, bypass first in each pair, with broad wake hints (`FOCUS_HEY=0`). It reports only match status, never recognized text. Exit 0 means the requested run produced all results, not that wake accuracy passed; exit 2 means at least one requested replay was unscored. `incomplete` includes timeouts and non-final/error outcomes; `unavailable` stops further Apple requests but leaves the DSP sweep running. WAVs and build products are temporary. No downloads, playback, microphone or real recordings are needed.

## Method and evidence

The fixtures match `Tests/noisy-wake.sh`: Samantha at 175 wpm, 16 kHz mono PCM16, speech gain 0.4, and pink noise seed 42 at gains 0.10 and 0.55 (mix gains, not SNR). The four utterances are a bare wake, a wake plus question, **Hey Siri**, and a non-address mention of Evie. Each noisy WAV is generated once and forked into bypass and `afftdn=nr=12:nf=-32:gs=5`, one fixed, model-free preset for all clips. A synthetic impulse measured 400 samples (25 ms) of filter delay on this build. The experiment flushes and trims that delay offline to preserve sample count; that does not remove latency in a live stream.

Captured on macOS 27.2.1 / FFmpeg 9.1 against Evie `0571787`:

- [DSP-only output](dsp-evidence.txt), reproduced byte-for-byte on this host. RMS error against the aligned clean waveform improved by 1.20–1.59 dB at low noise and 0.76–0.79 dB at high noise. Clean filtering introduced error (−44.26 to −42.32 dBFS); bypass is identical to the reference (`-inf`). This metric combines residual noise and speech distortion, not intelligibility or wake accuracy.
- [Serial Apple replay output](apple-evidence.txt), one run, exit 2 (20 of 24 final decisions). Bypass: 3 hits, 3 misses, 5 correct rejects, 0 false wakes, 1 unscored. Denoised: 2 hits, 2 misses, 5 correct rejects, 0 false wakes, 3 unscored. All six Siri decisions were correct rejects. The clean bare wake changed from match to no match. Both high-noise positives were bypass misses and unscored after denoising; the high-noise mention was unscored in both arms. Unscored cases are neither misses nor correct rejects.

One synthesized voice, one noise seed, one filter preset and one Apple pass do not establish live wake accuracy, false wakes per hour, or why recognition did not complete. Before revisiting, repeat on an idle host with counterbalanced arm order and held-out synthetic voices, seeds and confusable phrases. Judge wake decisions and controls, not waveform error alone.
