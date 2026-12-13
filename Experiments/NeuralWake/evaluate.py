"""Protocol fixed before scoring held-out voices."""
from collections import Counter
import hashlib
import random

from pathlib import Path
from tempfile import TemporaryDirectory

from fixtures import TRAIN, DEV, TEST, corpus, render
from detector import INPUT, STEPS, cutoff, features, fit, noisy, read

BANDS = INPUT // STEPS


def centered(row):
    # Remove stationary spectral coloration independently in each clip.
    means = [sum(row[j::BANDS]) / STEPS for j in range(BANDS)]
    return [v - means[i % BANDS] for i, v in enumerate(row)]


def shifted(row):
    # Shift by one band in either direction, replicating frame edges.
    yield row
    for offset in (-1, 1):
        yield [row[i+offset] if 0 <= i % BANDS + offset < BANDS else v
               for i, v in enumerate(row)]


def variants(x, voice, i, augmented=True):
    yield 'clean', x
    yield '10dB', noisy(x, 10, 100+i)
    if augmented and voice in TRAIN:
        for db in (6, 15):
            yield f'{db}dB', noisy(x, db, 1000*db+i)


def examples(root, voices, seen, augmented=True):
    for i, (voice, group, phrase, rate, path) in enumerate(corpus(root)):
        if voice not in voices:
            continue
        if not augmented and group == 'hard' and rate != 175:
            continue
        digest = hashlib.sha256(path.read_bytes()).digest()
        if digest in seen and seen[digest] != voice:
            raise ValueError(f'Duplicate across voices: {path} and {seen[digest]}')
        seen[digest] = voice
        for condition, clip in variants(read(path), voice, i, augmented):
            yield voice, group, condition, phrase, rate, features(clip)
    rng = random.Random(500 + len(voices))
    yield '-', 'silence', 'clean', '-', 0, features([0.] * 16000)
    for i in range(5):
        yield '-', 'noise', 'white', str(i), 0, features([rng.gauss(0, .1) for _ in range(16000)])


def report(rows, threshold):
    print(f'cutoff >= {threshold!r}; accepted / total')
    total, accepted = Counter(), Counter()
    for voice, group, condition, phrase, rate, score in rows:
        label = 'positive' if group == 'target' else 'negative'
        keys = [group + '/' + condition, label]
        if voice != '-':
            keys.append(voice + '/' + label)
        if group == 'target':
            keys.append(f'target/{rate}')
        for key in keys:
            total[key] += 1
            accepted[key] += score >= threshold
    for key in sorted(total):
        print(f'{key:16} {accepted[key]}/{total[key]}')


def evaluate(root, augmented=False):
    seen = {}
    print('Augmented' if augmented else 'Baseline')
    train = [(sample, group == 'target')
             for _, group, _, _, _, row in examples(root, TRAIN, seen, augmented)
             for sample in (shifted(centered(row)) if augmented else [row])]
    print('Train:', TRAIN, 'examples:', len(train))
    model = fit(train)
    threshold = None
    for split, voices in [('Dev', DEV), ('Test', TEST)]:
        print(split, voices)
        rows = [(*meta, model(centered(row) if augmented else row))
                for *meta, row in examples(root, voices, seen)]
        if split == 'Dev':
            threshold = cutoff([r[-1] for r in rows if r[1] != 'target'])
        report(rows, .5)
        report(rows, threshold)
        print('voice | group | condition | phrase | wpm | score | accepted at dev cutoff')
        for *meta, score in rows:
            print(*meta, score, int(score >= threshold), sep=' | ')


if __name__ == '__main__':
    with TemporaryDirectory(dir='.') as tmp:
        root = Path(tmp)
        render(root)
        evaluate(root)
        evaluate(root, augmented=True)
