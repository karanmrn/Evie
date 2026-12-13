# Hey Evie: offline neural clip experiment

## Held-out results: not ready to integrate

**No noisy recall gain. Keep the baseline.** Both models scored the same 94 held-out clips. Each used its own development-only cutoff (same rule), plus the original fixed 0.5 comparison. The previous model reproduced the historical counts, though its cutoff moved from 0.678581 to 0.675341.

- **Development cutoff:** baseline accepted 17/24 targets (12/12 clean, 5/12 noisy) and 4/70 negatives, all confusables (4/40). Augmented (0.830624) accepted 12/24 targets (12/12 clean, **0/12 noisy**) and 0/70 negatives, including 0/40 confusables. Both rejected all 16 Siri controls, eight unrelated clips and six nonspeech clips.
- **Fixed 0.5:** baseline caught 7/12 noisy targets and augmented caught 6/12; both caught 12/12 clean. False accepts fell from 6/70 to 3/70. Confusables fell from 6/40 to 2/40 (both versions of Eddy’s “Hey easy”), but Tessa’s clean “What time is it” also triggered. Neither accepted Siri or nonspeech.
- **Selection:** compared centering, scaling, smoothing, time/frequency shifts and extra negative weighting on development voices only. Chose the most total development hits at zero false accepts: 6/12 vs baseline 4/12, but noisy hits fell from 2/6 to 1/6. At 0.5 the candidate also accepted 2/8 development Siri clips. Test voices are unseen in training, not a new independent benchmark. No post-test tuning.

## Reproduce

From `Experiments/NeuralWake` on macOS with the listed voices already available:

```sh
/usr/bin/python3 -B -m unittest -v
VECLIB_MAXIMUM_THREADS=1 /usr/bin/python3 -B evaluate.py
```

Uses system Python (3.9+), Accelerate via ctypes and `/usr/bin/say -o` only. Renders 192 WAV files sequentially under a temporary directory here and deletes them on exit. No downloads, recording, playback, persisted model or app integration. The recorded run used macOS 27.2.1 and Python 3.9.6. Voice availability, pronunciations and numerical scores can vary. See `results.txt` for counts and individual scores.

## Protocol

- Train: Samantha, Karen, Daniel, Tara, Aman, Kathy. Development: Moira, Fred. Test: Rishi, Tessa, Eddy (US), Flo (US). Split by requested voice before augmentation. Reject byte-identical WAVs across names. Voice names are not proof of independent synthesis engines.
- Per voice: “Hey Evie” at 145, 175 and 215 wpm; “Siri”, “Hey Siri”, “Hey Eva”, “Hey Stevie”, “Hey Ivy”, “Evie”, “Hey easy” and “What time is it” at 175. Each clean waveform has a paired version with seeded Gaussian white noise at +10 dB whole-clip SNR, added **before** endpoint estimation. Each split adds silence and five independent white-noise controls. Rates vary only for positives; target/175 reports the matched-rate subset.
- Training only: append the same five hard negatives at both 145 and 215 wpm for all six train voices (60 new WAVs). This removes the shortcut where a nonstandard rate always meant a target. Add independent +6 and +15 dB white-noise variants of every training waveform, bracketing +10 dB. Train on 126 × 4 speech clips plus six nonspeech controls (510 examples before feature shifts). No new test phrases or rates. The original 132 renders keep their zero-based indices `i` and +10 dB seeds `100+i`; additional noise uses `1000*db+i`.
- Input: peak-normalized 16 kHz mono. Find first/last 10 ms blocks above 3.5% of peak block energy. Sample 24 evenly spaced 25 ms pre-emphasized Hann windows across that span. Accelerate computes 512-point FFTs; average power in 16 widening frequency bands, log compress and center per clip. The baseline uses those 384 values directly. The candidate additionally subtracts each band’s temporal mean per clip. Training only, add two copies shifted one frequency band up/down with edge replication (1,530 rows total). This approximates spectral variation, not a physical pitch change.
- Train from scratch with seed 923: 16 tanh units, sigmoid output, 80 full-batch steps of class-balanced binary cross entropy. No pretrained weights. Scores are not calibrated probabilities. Report both 0.5 and the next representable float above the largest development negative score, frozen before scoring test clips. Counts are accepted clips, so a negative acceptance is an error.

## Interpretation

This is isolated phrase classification, not streaming detection. Paired noisy clips are correlated with clean originals, phrases repeat between splits and the four test voices are synthetic. No human speech, competing talkers, reverberation, real device latency or false wakes per hour were measured. Do not use these results to authorize commands or justify production wiring.
