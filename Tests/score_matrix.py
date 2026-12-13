"""Usage: python3 Tests/score_matrix.py /path/to/model*.jsonl. Synthetic inputs only."""
import json
import re
import statistics
import sys
from pathlib import Path


BASE_IDS = {
    'sum', 'time', 'correction', 'unknown', 'extract', 'verify', 'access',
    'rewrite', 'seed', 'followup',
}
EXTENDED_IDS = {
    'chain_math', 'discount', 'unit_convert', 'count_list', 'extract_email',
    'extract_second', 'ambiguous_time', 'unknown_city', 'grade_true',
    'grade_false', 'two_step', 'packages', 'ratio', 'sort_words',
    'count_vowels', 'deduction', 'extract_id', 'compare',
}


def correct(row):
    answer = row['answer'].strip()
    if row['id'] == 'sort_words':
        # The prompt specifies commas, not a whitespace convention.
        return [s.strip() for s in answer.split(',')] == row['expected'].split(',')
    if row['id'] in EXTENDED_IDS:
        # Extended tasks have constrained outputs; do not award substring matches.
        return answer == row['expected']
    answer = answer.casefold()
    if row['id'] == 'rewrite':
        # Legacy rewrite checks only its two explicitly scored facts.
        return 'tuesday' in answer and bool(re.search(r'\b(?:16:00|4(?::00)?\s*p\.?m)\b', answer))
    return answer.rstrip('.!') == row['expected'].casefold()


def report(path):
    rows = [json.loads(line) for line in Path(path).read_text().splitlines()]
    if not rows:
        raise ValueError(f'Empty matrix: {path}')
    ids = {row.get('id') for row in rows}
    if ids not in (BASE_IDS, BASE_IDS | EXTENDED_IDS):
        raise ValueError(f'Unexpected or incomplete task set: {path}')
    rounds = {row.get('round') for row in rows}
    models = {row.get('model') for row in rows}
    expected_rows = len(ids) * 3
    if (len(rows) != expected_rows or rounds != {1, 2, 3} or len(models) != 1 or
            {(row.get('id'), row.get('round')) for row in rows} !=
            {(task_id, round_no) for task_id in ids for round_no in range(1, 4)}):
        raise ValueError(f'Incomplete or mixed matrix: {path}')
    if any(not isinstance(row.get('answer'), str) or not isinstance(row.get('expected'), str)
           for row in rows):
        raise ValueError(f'Invalid answer/expected field: {path}')
    stable = [task_id for task_id in ids if len({r['answer'] for r in rows if r['id'] == task_id}) == 1]
    print(rows[0]['model'], 'checks', sum(map(correct, rows)), f'/{expected_rows};',
          'identical across repeats', len(stable), f'/{len(ids)}')
    for key in ['firstMS', 'totalMS']:
        times = sorted(r[key] for r in rows if r.get(key) is not None)
        if times:
            print(key, 'median', statistics.median(times), 'n', len(times))
    print('failed checks', [r['id'] for r in rows if not correct(r)])


if __name__ == '__main__':
    if not sys.argv[1:]:
        raise SystemExit('Supply one or more ModelMatrix JSONL files.')
    for file in sys.argv[1:]:
        report(file)
