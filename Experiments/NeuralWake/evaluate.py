"""Protocol fixed before scoring held-out voices."""
from collections import Counter
import hashlib
import random

from pathlib import Path
from tempfile import TemporaryDirectory

from fixtures import TRAIN, DEV, TEST, corpus, render
from detector import cutoff, features, fit, noisy, read


def examples(root, voices, seen):
    for i, (voice, group, phrase, rate, path) in enumerate(corpus(root)):
        if voice not in voices:
            continue
        digest = hashlib.sha256(path.read_bytes()).digest()
        if digest in seen and seen[digest] != voice:
            raise ValueError(f'Duplicate across voices: {path} and {seen[digest]}')
        seen[digest] = voice
        x = read(path)
        for condition, clip in [('clean', x), ('10dB', noisy(x, 10, 100+i))]:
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


def evaluate(root):
    seen = {}
    train = [(row, group == 'target') for _, group, _, _, _, row in examples(root, TRAIN, seen)]
    print('Train:', TRAIN, 'examples:', len(train))
    model = fit(train)
    threshold = None
    for split, voices in [('Dev', DEV), ('Test', TEST)]:
        print(split, voices)
        rows = [(*meta, model(row)) for *meta, row in examples(root, voices, seen)]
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
