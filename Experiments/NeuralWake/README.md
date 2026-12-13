# Hey Evie: offline neural clip experiment

## Held-out results: not ready to integrate

At the development cutoff (0.678581), **17/24** targets were accepted: **12/12 clean but only 5/12 at +10 dB**. Four of 70 negatives triggered: Eddy’s noisy “Hey Eva”, both versions of Eddy’s “Hey easy”, and Flo’s clean “Hey easy”. That is 4/40 hard negatives, 0/16 Siri controls, 0/8 unrelated speech and 0/6 nonspeech. Development itself had 4/12 hits and 0/38 false accepts by construction at this cutoff.

At 0.5 the model caught two more noisy targets (19/24 overall) but accepted 6/70 negatives. Neither setting handles near matches and noise reliably. These are not directly comparable with the sibling wake experiment: the voice splits, rates and negatives differ.

## Reproduce

From `Experiments/NeuralWake` on macOS with the listed voices already available:

```sh
/usr/bin/python3 -B -m unittest -v
/usr/bin/python3 -B evaluate.py
```

Uses system Python (3.9+), Accelerate via ctypes and `/usr/bin/say -o` only. Renders 132 WAV files sequentially under a temporary directory here and deletes them on exit. No downloads, recording, playback, persisted model or app integration. The recorded run used macOS 27.2.1 and Python 3.9.6. Voice availability, pronunciations and numerical scores can vary. See `results.txt` for counts and individual scores.

## Protocol

- Train: Samantha, Karen, Daniel, Tara, Aman, Kathy. Development: Moira, Fred. Test: Rishi, Tessa, Eddy (US), Flo (US). Split by requested voice before augmentation. Reject byte-identical WAVs across names. Voice names are not proof of independent synthesis engines.
- Per voice: “Hey Evie” at 145, 175 and 215 wpm; “Siri”, “Hey Siri”, “Hey Eva”, “Hey Stevie”, “Hey Ivy”, “Evie”, “Hey easy” and “What time is it” at 175. Each clean waveform has a paired version with seeded Gaussian white noise at +10 dB whole-clip SNR, added **before** endpoint estimation. Each split adds silence and five independent white-noise controls. Rates vary only for positives; target/175 reports the matched-rate subset.
- Input: peak-normalized 16 kHz mono. Find first/last 10 ms blocks above 3.5% of peak block energy. Sample 24 evenly spaced 25 ms pre-emphasized Hann windows across that span. Accelerate computes 512-point FFTs; average power in 16 widening frequency bands, log compress and center per clip. Only those 384 values enter the network.
- Train from scratch with seed 923: 16 tanh units, sigmoid output, 80 full-batch steps of class-balanced binary cross entropy. No pretrained weights. Scores are not calibrated probabilities. Report both 0.5 and the next representable float above the largest development negative score, frozen before scoring test clips. Counts are accepted clips, so a negative acceptance is an error.

## Interpretation

This is isolated phrase classification, not streaming detection. Paired noisy clips are correlated with clean originals, phrases repeat between splits and the four test voices are synthetic. No human speech, competing talkers, reverberation, real device latency or false wakes per hour were measured. Do not use these results to authorize commands or justify production wiring.
