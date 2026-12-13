"""Offline ModelMatrix regression gate. Never prints prompts, answers, or model names.

Usage: python3 Tests/compare_matrix.py baseline.jsonl candidate.jsonl
Accuracy/stability gates default to zero lost checks/tasks. Timing gates are
opt-in percentages; p50 is the median and p95 is the nearest-rank percentile.
Raw-provider and Evie-routed runs must not be compared to each other. Actual
local/provider route changes are reported separately, including route timings.
Exit codes: 0 pass, 1 regression, 2 invalid input/configuration.
"""
import argparse
import json
import math
import statistics
import sys
from pathlib import Path

from score_matrix import BASE_IDS, EXTENDED_IDS, correct


class InvalidMatrix(ValueError):
    """Input is unsafe or not a complete comparable matrix."""


def _object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise InvalidMatrix('Duplicate JSON field')
        result[key] = value
    return result


def _reject_constant(value):
    raise InvalidMatrix('Non-finite JSON constant')


def _number(value):
    return type(value) in (int, float) and math.isfinite(value) and value >= 0


def load_matrix(path):
    """Validate the entire matrix before scoring or reporting anything."""
    try:
        rows = [json.loads(line, object_pairs_hook=_object,
                           parse_constant=_reject_constant)
                for line in Path(path).read_text(encoding='utf-8').splitlines()]
        if not rows or any(not isinstance(row, dict) for row in rows):
            raise InvalidMatrix('Invalid rows')
        for row in rows:
            if any(not isinstance(row.get(key), str) for key in
                   ('id', 'model', 'prompt', 'expected', 'answer', 'route')):
                raise InvalidMatrix('Invalid text field')
            if not row['model'].strip() or not row['prompt'].strip():
                raise InvalidMatrix('Empty metadata')
            if type(row.get('round')) is not int or row['round'] not in (1, 2, 3):
                raise InvalidMatrix('Invalid round')
            if row['route'] not in ('local', 'provider'):
                raise InvalidMatrix('Invalid route')
            if not _number(row.get('totalMS')) or 'firstMS' not in row:
                raise InvalidMatrix('Invalid timing')
            first = row['firstMS']
            if first is not None and (not _number(first) or first > row['totalMS']):
                raise InvalidMatrix('Invalid first timing')
        ids = {row['id'] for row in rows}
        if ids not in (BASE_IDS, BASE_IDS | EXTENDED_IDS):
            raise InvalidMatrix('Incomplete task set')
        keys = {(row['id'], row['round']) for row in rows}
        if len(rows) != len(ids) * 3 or len(keys) != len(rows):
            raise InvalidMatrix('Incomplete or duplicate rounds')
        if len({row['model'] for row in rows}) != 1:
            raise InvalidMatrix('Mixed models')
        for task in ids:
            trials = [row for row in rows if row['id'] == task]
            if len({(row['prompt'], row['expected']) for row in trials}) != 1:
                raise InvalidMatrix('Inconsistent task definition')
        return rows
    except (OSError, UnicodeError, ValueError, TypeError, OverflowError) as error:
        raise InvalidMatrix('Invalid matrix input') from error


def _mode(rows):
    return 'routed' if rows[0]['model'].startswith('Evie + ') else 'raw'


def _timings(rows, key):
    values = sorted(row[key] for row in rows if row[key] is not None)
    return {'n': len(values), 'missing': len(rows) - len(values),
            'p50': statistics.median(values) if values else None,
            'p95': values[math.ceil(len(values) * .95) - 1] if values else None}


def _summary(rows):
    tasks = sorted({row['id'] for row in rows})
    return {
        'checks': sum(correct(row) for row in rows),
        'trials': len(rows),
        'stable': sum(len({row['answer'] for row in rows if row['id'] == task}) == 1
                      for task in tasks),
        'timings': {key: _timings(rows, key) for key in ('firstMS', 'totalMS')},
        'routes': {route: {'trials': len(group), 'checks': sum(map(correct, group)),
                           'timings': {key: _timings(group, key)
                                       for key in ('firstMS', 'totalMS')}}
                   for route in ('local', 'provider')
                   if (group := [row for row in rows if row['route'] == route])},
    }


def compare(baseline, candidate, max_accuracy_loss=0, max_stability_loss=0,
            max_p50_regression_pct=None, max_p95_regression_pct=None):
    """Compare validated rows; lost checks cannot be offset by other gains."""
    limits = (max_accuracy_loss, max_stability_loss,
              max_p50_regression_pct, max_p95_regression_pct)
    if any(value is not None and not _number(value) for value in limits):
        raise InvalidMatrix('Invalid threshold')
    before = {(row['id'], row['round']): row for row in baseline}
    after = {(row['id'], row['round']): row for row in candidate}
    if before.keys() != after.keys() or _mode(baseline) != _mode(candidate):
        raise InvalidMatrix('Incompatible matrices')
    if any((row['prompt'], row['expected']) !=
           (after[key]['prompt'], after[key]['expected']) for key, row in before.items()):
        raise InvalidMatrix('Changed task definition')
    tasks = sorted({key[0] for key in before})
    losses = {task: sum(correct(row) and not correct(after[key])
                        for key, row in before.items() if key[0] == task) for task in tasks}
    stability_losses = [task for task in tasks
                        if len({row['answer'] for row in baseline if row['id'] == task}) == 1
                        and len({row['answer'] for row in candidate if row['id'] == task}) > 1]
    a, b = _summary(baseline), _summary(candidate)
    failures = []
    if sum(losses.values()) > max_accuracy_loss:
        failures.append('accuracy')
    if len(stability_losses) > max_stability_loss:
        failures.append('stability')
    for percentile, limit in (('p50', max_p50_regression_pct),
                              ('p95', max_p95_regression_pct)):
        if limit is None:
            continue
        for key in ('firstMS', 'totalMS'):
            old, new = a['timings'][key], b['timings'][key]
            if (old['missing'] or new['missing'] or old[percentile] is None
                    or new[percentile] > old[percentile] * (1 + limit / 100)):
                failures.append(f'{key}.{percentile}')
    return {'mode': _mode(baseline), 'baseline': a, 'candidate': b,
            'accuracy_losses_by_task': {key: value for key, value in losses.items() if value},
            'stability_losses': stability_losses,
            'route_changes': sum(row['route'] != after[key]['route']
                                 for key, row in before.items()),
            'failures': failures, 'passed': not failures}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('baseline')
    parser.add_argument('candidate')
    for name, default in (('max-accuracy-loss', 0), ('max-stability-loss', 0),
                          ('max-p50-regression-pct', None), ('max-p95-regression-pct', None)):
        parser.add_argument('--' + name, type=float, default=default)
    args = parser.parse_args(argv)
    try:
        result = compare(load_matrix(args.baseline), load_matrix(args.candidate),
                         args.max_accuracy_loss, args.max_stability_loss,
                         args.max_p50_regression_pct, args.max_p95_regression_pct)
    except InvalidMatrix:
        print('Invalid or incompatible matrix data or thresholds.', file=sys.stderr)
        return 2
    print(json.dumps(result, sort_keys=True, allow_nan=False))
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    sys.exit(main())
