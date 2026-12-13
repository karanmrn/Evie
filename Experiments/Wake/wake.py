"""Offline, single-template Hey Evie acoustic matching baseline."""
import argparse
import math
import random
import struct
import wave

RATE = 16000
FRAME = RATE // 50
BANDS = (150, 250, 300, 400, 500, 600, 750, 900, 1100, 1400,
         1700, 2000, 2300, 2600, 2900, 3200, 3700, 4300, 5000, 6000)
COEFF = [2 * math.cos(math.tau * f / RATE) for f in BANDS]
WINDOW = [.5 - .5 * math.cos(math.tau * i / FRAME) for i in range(FRAME)]


def magnitude(frame, coefficient):
    # Goertzel recurrence for one spectral bin.
    a = b = 0.
    for sample in frame:
        a, b = sample + coefficient * a - b, a
    return math.sqrt(max(0., a*a + b*b - coefficient*a*b))


def features(samples):
    result = []
    for start in range(0, len(samples) - FRAME + 1, FRAME):
        frame = samples[start:start + FRAME]
        if sum(x*x for x in frame) < FRAME * .003**2:
            result.append(None)
            continue
        windowed = [x*w for x, w in zip(frame, WINDOW)]
        spectrum = [magnitude(windowed, c) for c in COEFF]
        norm = math.hypot(*spectrum)
        result.append(tuple(x / norm for x in spectrum) if norm else None)
    return result


def spot(template, samples):
    """Best subsequence DTW similarity and exclusive end in seconds."""
    if not any(template):
        raise ValueError('Reference needs audible frames')
    previous = [0.] + [math.inf] * len(template)
    best, end = math.inf, None
    for index, frame in enumerate(features(samples), 1):
        # Free start, but charge for every stretch or compression step.
        current = [0.]
        for j, target in enumerate(template, 1):
            similarity = 0.
            if frame and target:
                similarity = sum(x*y for x, y in zip(frame, target))
            cost = min(previous[j-1], .45 + previous[j], .45 + current[-1])
            current.append(cost + max(0., 1 - similarity))
        if current[-1] < best:
            best, end = current[-1], index * FRAME / RATE
        previous = current
    return max(0., 1 - best / len(template)), end


# Stylized spectral landmarks, not speech: aspiration, vowel glide, ee, v, ee.
PHRASE = ((3700, 5000), (600, 2000), (400, 2300), (300, 2600),
          (150, 4300), (300, 2600))


def synth(pattern=PHRASE, stretch=1., gain=1., noise=0.):
    rng = random.Random(42)
    samples = []
    for pair in pattern:
        for i in range(round(7 * FRAME * stretch)):
            signal = sum(math.sin(math.tau * f * i / RATE) for f in pair)
            samples.append(.4 * gain * signal + rng.uniform(-noise, noise))
    return samples


def wav(path):
    with wave.open(path, 'rb') as source:
        if source.getparams()[:3] != (1, 2, RATE):
            raise ValueError('Expected mono 16-bit PCM at 16000 Hz')
        data = source.readframes(source.getnframes())
        return [x / 32768 for (x,) in struct.iter_unpack('<h', data)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reference', help='Trimmed Hey Evie WAV')
    parser.add_argument('--positive', nargs='+', default=[])
    parser.add_argument('--negative', nargs='+', default=[])
    args = parser.parse_args()
    if args.reference or args.positive or args.negative:
        if not (args.reference and args.positive and args.negative):
            parser.error('Supply reference, positive and negative WAVs together')
        template = features(wav(args.reference))
        positives = map(wav, args.positive)
        negatives = map(wav, args.negative)
    else:
        print('Synthetic signals only; not speech accuracy')
        template = features(synth())
        positives = [synth(stretch=.88), synth(stretch=1.15, noise=.015, gain=.45)]
        negatives = [[0.] * RATE, synth(gain=0, noise=.1), synth(PHRASE[::-1]),
                     synth(PHRASE[2:]), synth(PHRASE[:-1])]
    hits = [spot(template, clip)[0] for clip in positives]
    background = [spot(template, clip)[0] for clip in negatives]
    for threshold in (.75, .85, .95):
        misses = sum(score < threshold for score in hits)
        false = sum(score >= threshold for score in background)
        print(f'{threshold:.2f}: misses {misses}/{len(hits)}, '
              f'false positive clips {false}/{len(background)}')


if __name__ == '__main__':
    main()
