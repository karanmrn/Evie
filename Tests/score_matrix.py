"""Usage: python3 Tests/score_matrix.py /path/to/model*.jsonl. Synthetic inputs only."""
import json
import re
import statistics
import sys
from pathlib import Path


def correct(row):
    answer = row['answer'].strip().casefold()
    if row['id'] == 'rewrite':
        # Check the two explicit facts, not tone, eloquence, or all semantics.
        return 'tuesday' in answer and bool(re.search(r'\b(?:16:00|4(?::00)?\s*p\.?m)\b', answer))
    return answer.rstrip('.!') == row['expected'].casefold()


def report(path):
    rows = [json.loads(line) for line in Path(path).read_text().splitlines()]
    ids = {'sum', 'time', 'correction', 'unknown', 'extract', 'verify', 'access', 'rewrite', 'seed', 'followup'}
    if (len(rows) != 30 or len({r['model'] for r in rows}) != 1 or
            {(r['id'], r['round']) for r in rows} != {(i, n) for i in ids for n in range(1, 4)}):
        raise ValueError(f'Incomplete or mixed matrix: {path}')
    stable = [i for i in ids if len({r['answer'] for r in rows if r['id'] == i}) == 1]
    print(rows[0]['model'], 'checks', sum(map(correct, rows)), '/30; identical across repeats', len(stable), '/10')
    for key in ['firstMS', 'totalMS']:
        times = sorted(r[key] for r in rows if r[key] is not None)
        if times:
            print(key, 'median', statistics.median(times), 'n', len(times))
    print('failed checks', [r['id'] for r in rows if not correct(r)])


if __name__ == '__main__':
    if not sys.argv[1:]:
        raise SystemExit('Supply one or more ModelMatrix JSONL files.')
    for file in sys.argv[1:]:
        report(file)
