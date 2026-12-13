"""Independent synthetic paths and sources for the interrupt comparison."""

import math
import random

from evaluate import FRAME, LENGTH, RATE, delayed, evaluate_detectors, report_case

SEEDS = range(210, 218)
# Each row specifies path transition, independent-source timing and gain, and distractor.
CASES = {
    "abrupt echo": ("step", None, 0.0, ""),
    "crossfade echo": ("fade", None, 0.0, ""),
    "repeated echo + clicks": ("repeat", None, 0.0, "clicks"),
    "gap + background": ("gap", None, 0.0, "noise"),
    "overlap before step": ("step", -2 * FRAME, 0.54, ""),
    "overlap at step": ("step", 0, 0.54, ""),
    "quiet overlap in fade": ("fade", FRAME, 0.29, ""),
    "quiet overlap after switch": ("repeat", 8 * FRAME, 0.29, ""),
}


def source(seed, low, high):
    rng = random.Random(seed)
    pitch = rng.uniform(low, high)
    phase = rng.uniform(0, math.tau)
    wobble = rng.uniform(1, 6)
    modulation = rng.uniform(3, 9)
    return [(0.59 + 0.27 * math.sin(math.tau * modulation * i / RATE + wobble))
            * (0.49 * math.sin(phase + math.tau * pitch * i / RATE
                               + 0.65 * math.sin(math.tau * wobble * i / RATE))
               + 0.13 * math.sin(2 * phase + math.tau * 2 * pitch * i / RATE)
               + rng.uniform(-0.19, 0.19)) for i in range(LENGTH)]


def fixture(case, seed):
    shape, offset, near_gain, distractor = CASES[case]
    rng = random.Random(seed)
    reference = source(seed * 5 + 1, 105, 220)
    near = source(seed * 5 + 2, 145, 315)
    switch = rng.randrange(25 * FRAME, 34 * FRAME)
    fade_length = rng.randrange(4 * FRAME, 7 * FRAME)
    onset = None if offset is None else switch + offset
    paths = [((rng.randrange(lo, hi), rng.uniform(0.62, 0.82) * sign),
              (rng.randrange(lo2, hi2), rng.uniform(-0.32, 0.32)))
             for lo, hi, sign, lo2, hi2 in ((10, 47, 1, 53, 88),
                                           (91, 131, 1, 135, 161),
                                           (48, 74, -1, 7, 20))]
    if shape == "gap":
        reference[switch - FRAME:switch + 4 * FRAME] = [0.0] * (5 * FRAME)
    def echo(path, i):
        return sum(gain * delayed(reference, i, lag) for lag, gain in path)

    mixture = []
    for i in range(LENGTH):
        if i < switch:
            sample = echo(paths[0], i)
        elif shape == "fade" and i < switch + fade_length:
            weight = (i - switch) / fade_length
            sample = (1 - weight) * echo(paths[0], i) + weight * echo(paths[1], i)
        else:
            path_index = 2 if shape == "repeat" and i >= switch + 6 * FRAME else 1
            sample = echo(paths[path_index], i)
        if onset is not None and onset <= i < onset + 12 * FRAME:
            sample += near_gain * near[i - onset]
        if distractor == "clicks" and 0 <= (i - switch) < 3 * FRAME and (i - switch) % FRAME < 5:
            sample += 0.28
        noise = 0.035 if distractor == "noise" else 0.012
        mixture.append(sample + rng.uniform(-noise, noise))
    return reference, mixture, None if onset is None else onset * 1_000 / RATE


def report(seeds):
    for case in CASES:
        rows = []
        for seed in seeds:
            reference, mixture, onset = fixture(case, seed)
            rows.append((evaluate_detectors(reference, mixture), onset))
        report_case(case, rows)


if __name__ == "__main__":
    report(SEEDS)
