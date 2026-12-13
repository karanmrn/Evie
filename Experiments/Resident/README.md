# Resident Whisper Small English replay

Developer experiment only. No app link, server, microphone, playback, downloads or personal data. Run on Apple Silicon with Swift, macOS voices, and trusted Homebrew whisper.cpp 1.9.6 + ggml 1.2.0 installed under /opt/homebrew. The runner checks the Small English digest from [the matched challenge](../WhisperWake/README.md).

```sh
cd Experiments/Resident
bash run.sh /path/to/ggml-small.en.bin > /tmp/resident.csv 2>/tmp/resident.log
grep -E 'using MTL|warmup ms|init ms' /tmp/resident.log
python3 -B score.py /tmp/resident.csv
```

Confirm the MTL backend line before attributing GPU results to Metal. One in-process context per backend; each loads weights once, uses four threads, greedy decoding with no temperature fallback and no previous transcript, and is freed after both windows. GPU first, CPU second. Each pass has one unscored warmup. The same 64 synthetic clips from the extended challenge are rendered once, quantized to PCM16 then converted to Float. No Apple recognition here. Zero means the default full window. Context 256 is for short clips only. The runner rejects clips beyond the short context.

## Observations

[256 scored decodes](results.csv) on M5 Max. Full window: CPU median 2148.9 ms, p95 2214.7; Metal median 53.0 ms, p95 60.9. Each got 12/12 clean, 11/12 noisy, 8/8 complete questions and zero false wakes on 40 deliberately confusable controls. Metal initialization was 332 ms and its first full-window warmup was 143 ms, excluding initial ggml device discovery. Short window: CPU median 242.4 ms, Metal 28.4 ms, but both fell to 17/24 positives and 6/8 complete questions. Reject the shorter window.

These are elapsed complete-buffer inference times including segment extraction, **not** live endpoint, always-on power or audible latency. A single run with concurrent local development, no randomized order, same fixtures as earlier experiments. The CLI comparison used a different matcher and decoder; do not attribute its accuracy differences to residency. No human or long-form negatives, echo, overlapping speech, seamless streaming or sustained memory tests. Do not enable an always-on trigger from this evidence.
