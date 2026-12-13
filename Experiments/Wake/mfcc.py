"""Offline keyword scoring from normalized mono 16 kHz samples. Standard library only."""
import cmath
import math

from wake import RATE

SIZE, HOP, FFT = 400, 160, 512
WINDOW = [.54 - .46 * math.cos(math.tau * i / (SIZE - 1)) for i in range(SIZE)]
REVERSE = [int(f'{i:09b}'[::-1], 2) for i in range(FFT)]
STAGES = [[cmath.exp(-1j * math.pi * k / half) for k in range(half)]
          for half in (1, 2, 4, 8, 16, 32, 64, 128, 256)]
BANDS = 26
# Equal spacing in log(1 + frequency / 700), up to Nyquist.
EDGES = [700 * ((1 + RATE / 1400) ** (i / (BANDS + 1)) - 1) * FFT / RATE
         for i in range(BANDS + 2)]
FILTERS = [[(k, min((k-a)/(b-a), (c-k)/(c-b)))
            for k in range(1, FFT // 2) if a < k < c]
           for a, b, c in zip(EDGES, EDGES[1:], EDGES[2:])]
DCT = [[math.cos(math.pi * n * (k + .5) / BANDS) for k in range(BANDS)]
       for n in range(1, 14)]


def power(frame):
    """Zero-padded radix-2 FFT, retaining only nonnegative frequencies."""
    data = [0j] * FFT
    for i, x in enumerate(frame):
        data[REVERSE[i]] = x * WINDOW[i]
    for roots in STAGES:
        half = len(roots)
        for base in range(0, FFT, 2 * half):
            for i, root in enumerate(roots, base):
                a, b = data[i], root * data[i + half]
                data[i], data[i + half] = a + b, a - b
    return [abs(x)**2 for x in data[:FFT // 2 + 1]]


def frames(samples):
    result = []
    for start in range(0, len(samples) - SIZE + 1, HOP):
        frame = samples[start:start + SIZE]
        if math.hypot(*frame) < .002 * math.sqrt(SIZE):
            result.append(None)
            continue
        spectrum = power([frame[0] * .03] + [b - .97*a for a, b in zip(frame, frame[1:])])
        logs = [math.log(max(1e-12, sum(spectrum[k] * w for k, w in band)))
                for band in FILTERS]
        # Drop overall energy (C0); mild liftering to emphasize finer structure.
        coeff = [math.sqrt(n) * sum(x*y for x, y in zip(row, logs))
                 for n, row in enumerate(DCT, 1)]
        norm = math.hypot(*coeff)
        result.append(tuple(x/norm for x in coeff) if norm else None)
    return result


def enroll(samples):
    template = frames(samples)
    if not any(template):
        raise ValueError('Silent template')
    return template


def score(template, query):
    """Subsequence DTW: free query boundaries, cosine distance and warp cost."""
    previous = [0.] + [math.inf] * len(template)
    best = math.inf
    for frame in query:
        current = [0.]
        for j, target in enumerate(template, 1):
            similarity = sum(x*y for x, y in zip(frame, target)) if frame and target else 0.
            cost = min(previous[j-1], .35 + min(previous[j], current[-1]))
            current.append(cost + max(0., 1 - similarity))
        best = min(best, current[-1])
        previous = current
    return max(0., 1 - best / len(template))
