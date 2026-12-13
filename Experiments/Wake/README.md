# Hey Evie acoustic experiments

## Spoken fixture comparison — not reliable enough to integrate

Run `python3 -B evaluate.py` here on macOS with the listed voices already installed. The harness uses `say -o` only, deletes temporary WAVs, and prints paired scores. See [results.txt](results.txt) for the run on macOS 27.2.1, Python 3.15.3. Voice versions and pronunciations can vary. Neither detector sees text or voice labels.

`mfcc.score(mfcc.enroll(reference), mfcc.frames(clip))` accepts normalized 16 kHz mono samples. It uses 25 ms windows every 10 ms, pre-emphasis, a 512-point FFT, 26 log mel bands, 13 liftered unit-normalized cepstral coefficients and cosine subsequence DTW. Higher scores indicate closer matches, not probabilities.

Both detectors enrolled one Samantha “Hey Evie”. Speech was trimmed at 2% of peak and peak-normalized; queries had 200 ms padding on each side. Each voice supplied normal (175 wpm), fast (215 wpm) and noisy (normal reused with seeded Gaussian noise at nominal +10 dB SNR) positives, plus seven spoken negatives. Each split also included silence and white noise. Using Daniel and Karen only, each threshold was set to the lowest hundredth above all negative scores. This gave 0.85 for `wake.py` (also its existing test cutoff) and 0.69 for MFCC. Development misses were 6/6 and 4/6 respectively.

Held out: Moira, Rishi, Tessa and Fred. Both missed **8/12** positives. The baseline falsely accepted **3/30** negatives (Tessa and Fred saying “Hey Eva”, Tessa saying “What time is it”). MFCC falsely accepted **2/30** (Moira saying “Hey Stevie”, Tessa saying “Hey Eva”). Both rejected all eight Siri / Hey Siri controls and both nonspeech clips. MFCC detected only clean and fast Moira and Tessa, missing **all four noisy positives** versus three noisy misses for the baseline.

One fewer false acceptance on this small, correlated synthetic set does not establish improvement. The near misses overlap: Moira's “Hey Stevie” scored 0.69007, above Fred's clean target at 0.57314. Lowering the threshold cannot separate these. No human speakers, room acoustics, continuous listening or false-wakes-per-hour measurement.

## Original sparse-spectrum baseline

Standalone Python 3.10+ experiment. No app integration, microphone, transcription, network, model or package installation. From this directory:

```sh
python3 -B -m unittest -v
python3 -B wake.py
```

The default sweep uses deterministic pairs of tones as a proxy for an ordered sequence of sounds. It tests timing, gain, noise and confusable subsequences, **not recognition of spoken words**. The reference defines the keyword; there is no built-in speech model.

For an offline evaluation with separate, licensed, non-private fixtures, use mono 16 kHz signed 16-bit PCM WAVs:

```sh
python3 -B wake.py --reference hey-evie.wav \
  --positive wake-fast.wav wake-quiet.wav \
  --negative evie-only.wav similar-name.wav noise.wav
```

Trim the reference tightly. Use one intended wake per positive clip and none per negative. Keep clips short (loaded in memory) and durations comparable. Each 20 ms frame becomes a unit-length vector of Hann-windowed spectral magnitudes. Quiet frames score zero similarity. Subsequence dynamic time warping aligns the full reference anywhere in the clip, penalizing timing changes. The best similarity is a score, not a probability. At or above each threshold the clip counts as positive.

A match anywhere can mask a miss elsewhere in a positive clip. Counts are per clip, not false wakes per hour or streaming latency. Sparse frequency bins may be sensitive to pitch and speaker changes. Pick thresholds on development clips only; evaluate separately on held-out speech and hard negatives before drawing conclusions. Never use a match to authorize a command.
