"""Synthetic-only echo cancellation and interruption scoring; no audio I/O."""

import math
import random
import statistics

RATE = 4_000
FRAME = RATE // 50  # 20 ms
CALIBRATION = 16 * FRAME
ONSET = 31 * FRAME + FRAME // 2
LENGTH = 60 * FRAME
CASES = ("echo", "click", "overlap", "quiet overlap", "path change")


def proxy_voice(rng, pitch):
    """A modulated harmonic carrier with independent breath-like noise, not speech."""
    phase = 0.0
    result = []
    for i in range(LENGTH):
        t = i / RATE
        phase += math.tau * (pitch + 19 * math.sin(math.tau * 2.3 * t)) / RATE
        envelope = 0.55 + 0.37 * math.sin(math.tau * 6.1 * t)
        result.append(envelope * (0.5 * math.sin(phase) + 0.21 * math.sin(2 * phase)
                                  + 0.09 * math.sin(3 * phase) + rng.uniform(-0.18, 0.18)))
    return result


def delayed(reference, i, lag):
    return reference[i - lag] if i >= lag else 0.0


def fixture(case, seed):
    rng = random.Random(seed)
    reference = proxy_voice(rng, 123 + 7 * seed)
    user = proxy_voice(rng, 219 - 3 * seed)
    near_gain = {"overlap": 0.58, "quiet overlap": 0.26}.get(case, 0.0)
    path = ((rng.randrange(15, 56), rng.uniform(0.55, 0.8)),
            (rng.randrange(71, 141), rng.uniform(-0.27, -0.15)))
    mixture = []
    for i in range(LENGTH):
        taps = ((151, 0.77), (34, 0.29)) if case == "path change" and i >= ONSET else path
        echo = sum(gain * delayed(reference, i, lag) for lag, gain in taps)
        near = near_gain * user[i - ONSET] if ONSET <= i < ONSET + 12 * FRAME else 0.0
        click = 0.8 if case == "click" and ONSET <= i < ONSET + 8 else 0.0
        mixture.append(echo + near + click + rng.uniform(-0.01, 0.01))
    return reference, mixture


def fit_echo(reference, calibration):
    """Find two sparse echo taps in the known echo-only prefix; then freeze them."""
    end = len(calibration)
    columns = [[delayed(reference, i, lag) for i in range(end)] for lag in range(161)]
    energies = [sum(x * x for x in column) for column in columns]
    residual = list(calibration)
    fitted = {}
    # Refit twice so the taps can correct for correlation between shifted references.
    for step in range(6):
        candidates = range(len(columns)) if step < 2 else fitted.keys()
        scored = ((sum(x * y for x, y in zip(columns[lag], residual)), lag)
                  for lag in candidates if energies[lag] > 1e-9)
        best = max(scored, key=lambda pair: pair[0] ** 2 / energies[pair[1]], default=None)
        if best is None:
            break
        dot, lag = best
        gain = dot / energies[lag]
        fitted[lag] = fitted.get(lag, 0.0) + gain
        residual = [y - gain * x for x, y in zip(columns[lag], residual)]
    return fitted


def rms(samples):
    return math.sqrt(sum(x * x for x in samples) / len(samples))


def first_trigger(signal, echo=None):
    consecutive = 0
    for start in range(CALIBRATION, len(signal) - FRAME + 1, FRAME):
        end = start + FRAME
        threshold = 0.033 if echo is None else max(0.033, 0.16 * rms(echo[start:end]))
        consecutive = consecutive + 1 if rms(signal[start:end]) > threshold else 0
        if consecutive == 3:
            return end * 1_000 // RATE
    return None


def evaluate(case, seed):
    reference, mixture = fixture(case, seed)
    taps = fit_echo(reference, mixture[:CALIBRATION])
    echo = [sum(gain * delayed(reference, i, lag) for lag, gain in taps.items())
            for i in range(len(mixture))]
    residual = [sample - predicted for sample, predicted in zip(mixture, echo)]
    onset_ms = ONSET * 1_000 // RATE if "overlap" in case else None
    return first_trigger(mixture), first_trigger(residual, echo), onset_ms


def main():
    seeds = range(4, 12)
    for case in CASES:
        results = [evaluate(case, seed) for seed in seeds]
        for index, detector in enumerate(("raw energy", "echo residual")):
            false = sum(row[index] is not None and (row[2] is None or row[index] < row[2])
                        for row in results)
            latencies = [row[index] - row[2] for row in results
                         if row[2] is not None and row[index] is not None and row[index] >= row[2]]
            print(f"{case:13} {detector:13} false triggers {false}/{len(results)}", end="")
            if "overlap" in case:
                print(f", detected {len(latencies)}/{len(results)}", end="")
                if latencies:
                    print(f", latency median {statistics.median(latencies):g} ms, "
                          f"max {max(latencies)} ms", end="")
            print()


if __name__ == "__main__":
    main()
