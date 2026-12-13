"""File-only macOS synthesis and paired keyword evaluation. No audio playback."""
import math
import random
import subprocess
import tempfile

import mfcc
import wake

KEY = 'Hey Evie'
DEV = ('Daniel', 'Karen')
TEST = ('Moira', 'Rishi', 'Tessa', 'Fred')
CONTROLS = ('Hey Siri', 'Siri', 'Evie', 'Hey Ivy', 'Hey Stevie', 'Hey Eva', 'What time is it')


def speech(voice, phrase, rate=175):
    with tempfile.TemporaryDirectory(dir='.') as directory:
        path = directory + '/fixture.wav'
        subprocess.run(['say', '-v', voice, '-r', str(rate), '-o', path,
                        '--data-format=LEI16@16000', phrase], check=True)
        samples = wake.wav(path)
    peak = max(map(abs, samples))
    if peak < .01:
        raise ValueError(f'Silent synthesis: {voice} {phrase}')
    active = [i for i, x in enumerate(samples) if abs(x) > peak * .02]
    return [x * .8 / peak for x in samples[active[0]:active[-1]+1]]


def fixtures(voices, seed):
    rng = random.Random(seed)
    pad = [0.] * (wake.RATE // 5)
    for voice in voices:
        clean = speech(voice, KEY)
        yield voice, 'clean', True, pad + clean + pad
        yield voice, 'fast', True, pad + speech(voice, KEY, 215) + pad
        sigma = math.hypot(*clean) / math.sqrt(len(clean) * 10)
        yield voice, '10dB', True, [x + rng.gauss(0., sigma) for x in pad + clean + pad]
        for phrase in CONTROLS:
            yield voice, phrase, False, pad + speech(voice, phrase) + pad
    yield '-', 'silence', False, [0.] * wake.RATE
    yield '-', 'white', False, [rng.gauss(0., .04) for _ in range(wake.RATE)]


def evaluate(voices, seed, reference):
    old, new = wake.features(reference), mfcc.enroll(reference)
    rows = []
    for voice, case, positive, clip in fixtures(voices, seed):
        scores = wake.spot(old, clip)[0], mfcc.score(new, mfcc.frames(clip))
        print(f'{voice:8} {case:16} {scores[0]:.5f} {scores[1]:.5f}')
        rows.append((voice, case, positive, scores))
    return rows


def calibrate(rows, index):
    # Lowest hundredth strictly above every development negative.
    worst = max(scores[index] for _, _, positive, scores in rows if not positive)
    return (math.floor(100 * worst) + 1) / 100


def report(rows, index, threshold):
    positives = sum(row[2] for row in rows)
    misses, false = [], []
    for voice, case, positive, scores in rows:
        if (scores[index] >= threshold) != positive:
            (misses if positive else false).append(f'{voice}:{case}')
    print(f'{("baseline", "MFCC")[index]} @ {threshold:.2f}: '
          f'misses {len(misses)}/{positives} {misses}; '
          f'false positives {len(false)}/{len(rows)-positives} {false}')


if __name__ == '__main__':
    reference = speech('Samantha', KEY)
    print('Development: voice, case, baseline, MFCC')
    dev = evaluate(DEV, 42, reference)
    settings = list(dict.fromkeys([(0, .85), (0, calibrate(dev, 0)), (1, calibrate(dev, 1))]))
    for setting in settings:
        report(dev, *setting)
    print('Held out: voice, case, baseline, MFCC')
    test = evaluate(TEST, 43, reference)
    for setting in settings:
        report(test, *setting)
