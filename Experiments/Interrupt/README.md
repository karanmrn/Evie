# Synthetic spoken interruption experiment

This is an offline signal-processing experiment, not an Evie feature. It uses only generated numeric samples in memory. It does not use the microphone, play sound, load audio files, access the network, or change the app's half-duplex playback behavior.

From the repository root (Python standard library only):

```sh
python3 -B -m unittest discover -s Experiments/Interrupt
python3 -B Experiments/Interrupt/evaluate.py  # original fixtures, seeds 4–11
python3 -B Experiments/Interrupt/held_out.py   # independent fixtures, seeds 210–217
```

**Detectors.** Raw energy requires three consecutive 20 ms frames over an absolute floor. The frozen detector fits two echo taps from a known echo-only 320 ms prefix, then requires three consecutive residual frames over the larger of that floor and 16% of predicted echo RMS. The new detector rechecks only frames that pass the frozen residual threshold. It estimates up to four local delays using second differences (to reduce harmonic ambiguity), adjusts gains on the original samples, and applies the same residual threshold. A rejected frame resets persistence. The recheck uses no samples after the frame and does not update the frozen model.

**Scoring.** All detectors report only the first trigger. On overlap fixtures, a pre-onset trigger counts as a false stop, not a detection. Latency runs from the exact synthetic onset to the end of the trigger frame. The independent generator randomizes path taps, transition timing, and source pitch and modulation separately from the original fixture. Development/unit tests use independent-generator seeds 202–205 and original seeds 0–3; the reported independent results use disjoint seeds, not unseen generator families.

**Independent results (8 seeds per case).** The frozen detector falsely stopped on all 32 negatives; recheck stopped on 9/32: abrupt switch 0/8, crossfade 0/8, repeated switches plus clicks 8/8, and a reference gap plus background noise 1/8. On overlap, frozen detected 24/32, with eight premature stops on quiet overlap after a repeated switch. Recheck detected 31/32 with no premature stops:

- Before the abrupt switch: 8/8 detected, 87 ms max.
- At the abrupt switch: 8/8 detected, 58.75 ms max.
- Quiet overlap during the crossfade: 8/8 detected, 78.75 ms max.
- Quiet overlap after a repeated switch: 7/8 detected, 107.75 ms max.

Raw energy triggered prematurely or on a negative in all 64 independent runs. On the original fixtures, recheck cut path-change false stops from 8/8 to 0/8 and kept all fixed-path detections, but increased worst-case quiet-overlap latency from 50 ms to 210 ms.

**Do not enable this in the app.** A known echo-only prefix, bounded sparse linear paths, and generated signals are fixture assumptions, not device guarantees. Fitting and scoring a frame on the same samples can also subtract independent overlap that happens to correlate with the reference. Repeated clicks still explain most false stops; the test does not establish robustness to speech, clipping, clock skew, variable output latency, or other sustained independent sound. It does not identify a speaker, recognize words, or establish intent to interrupt.
