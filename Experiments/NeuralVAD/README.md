# Offline neural VAD experiment

This standalone macOS experiment tests whether the `speech` label from Apple's built-in SoundAnalysis classifier can serve as a voice activity signal. It does not build or modify Evie. It uses only Swift and Apple frameworks; it does not record, play audio, download models, or load user audio. It needs an installed `en-US` system voice for rendering the two fixed test sentences.

## Run

From the repo root, with the existing macOS Swift toolchain:

```sh
work=$(mktemp -d)
swiftc -swift-version 6 -warnings-as-errors -O \
  Experiments/NeuralVAD/{Evaluate,Fixtures,Scoring}.swift -o "$work/neural-vad"
"$work/neural-vad"

swiftc -swift-version 6 -warnings-as-errors \
  Experiments/NeuralVAD/{Scoring,Tests}.swift -o "$work/tests"
"$work/tests"
rm -r "$work"
```

The runner generates eight mono PCM WAVs in a unique temp directory and removes them on exit. Pass `--keep-fixtures` to preserve them and print their directory. There are four negative files (digital silence, seeded white noise, a two-tone signal, and a synthesized melody) and four positives (two locally rendered utterances, each with and without the same seeded noise). Utterance audio is trimmed at an absolute sample amplitude of 0.005 and inserted with leading and trailing padding; internal pauses stay inside the labeled utterance span. The two utterances start at different offsets from the analysis grid.

## How to read the results

- `SNAudioFileAnalyzer` runs `SNClassifySoundRequest(classifierIdentifier: .version1)` with 500 ms and 1,000 ms windows, 50% overlap, and a fixed speech confidence threshold of 0.50. No smoothing or threshold tuning is applied.
- Accuracy, recall, and specificity are computed across emitted windows. Windows entirely inside the inserted utterance are positive; windows entirely outside are negative. Windows crossing a speech boundary or extending beyond the file are excluded from accuracy and counted in `excluded`. The two configurations therefore score different sets of windows.
- `onset_audio` is the end of the first threshold-crossing window that overlaps the utterance, minus the labeled onset. Mixed windows are eligible here. `miss` means no such window. This estimates the audio needed for that prediction, not live detection latency; capture, buffering, scheduling, and streaming inference aren't measured.
- `setup` covers file-analyzer creation, request creation, and registration; `first_result` and `analysis` are elapsed wall time from calling the synchronous file analyzer to its first result and to return, respectively. These numbers exclude fixture generation and are not per-window inference times. The first clip in a process may pay model initialization costs.

## Sample run

Apple Silicon, macOS 27.2.1, Swift 6.4.2; eight WAVs totaling 45.50 audio seconds. One run, timing ranges are across eight files per configuration:

- **500 ms:** 41 TP, 1 FN, 0 FP, 112 TN; 14 excluded. **99.35% accuracy, 97.62% recall, 100% specificity.** Positive onsets took 250–330 ms of audio. First result 16–44 ms; whole-file analysis 61–101 ms.
- **1,000 ms:** 16 TP, 0 FN, 0 FP, 48 TN; 16 excluded. **100% accuracy, recall, and specificity.** Positive onsets took 250–580 ms of audio. First result 18–27 ms; whole-file analysis 47–66 ms.

The 500 ms configuration missed one noisy speech window but detected the onset in every positive clip. The shorter window detected the second utterance about 250 ms sooner on this grid. These overlapping windows are not independent samples, the speech is synthesized, and the negatives are simple; this is a smoke test, not a production VAD accuracy or latency estimate. Voice rendering and classifier behavior can vary by OS and installed voice.
