# Hey Evie acoustic baseline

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
