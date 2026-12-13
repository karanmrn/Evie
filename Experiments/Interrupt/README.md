# Synthetic spoken interruption experiment

This is an offline signal-processing experiment, not an Evie feature. It uses only generated numeric samples in memory. It does not use the microphone, play sound, load audio files, access the network, or change the app's half-duplex playback behavior.

From the repository root (Python standard library only):

```sh
python3 -B -m unittest discover -s Experiments/Interrupt
python3 -B Experiments/Interrupt/evaluate.py
```

The fixture mixes delayed and scaled copies of an artificial harmonic playback reference with low noise and, depending on the case, a short impulse or independent harmonic overlap. The candidate fits two echo taps using a known echo-only 320 ms prefix, then freezes them. It subtracts predicted echo and requires three consecutive 20 ms frames above both an absolute residual floor and a fraction of predicted echo energy. The raw-energy baseline uses the same frame size, absolute floor and persistence, with no subtraction. Both report the first trigger only. Latency is measured from synthetic overlap onset to the end of the trigger frame; an early trigger is a false alarm, not a successful detection.

On evaluation seeds 4–11, raw energy triggered prematurely or on a negative fixture in every case. With a fixed echo path, the residual candidate had 0/8 false stops on echo alone and 0/8 with the click, and detected 8/8 overlaps at each tested level (50 ms maximum in both cases). When the echo path changed after calibration, the candidate falsely triggered in 8/8 cases. Unit tests use separate seeds 0–3 for the fixed-path cases.

**Do not enable this in the app.** A known echo-only calibration window and a fixed linear two-tap path are fixture assumptions, not device guarantees. The test says nothing about real speech, clipping, clock skew, variable output latency, or other independent sound that also produces residual energy. It does not identify a speaker, recognize words, or establish intent to interrupt. The path-change failure alone rules out using it to stop a reply or reopen capture automatically.
