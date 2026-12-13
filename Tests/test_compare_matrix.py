"""Synthetic-only offline tests: python3 -m unittest discover -s Tests -p 'test_compare_matrix.py'."""
import contextlib
import copy
import io
import json
import tempfile
import unittest
from pathlib import Path

from compare_matrix import InvalidMatrix, compare, load_matrix, main
from score_matrix import BASE_IDS, EXTENDED_IDS


def matrix(extended=False):
    return [dict(model='synthetic', round=round_no, id=task,
                 prompt='SYNTHETIC PROMPT SECRET', expected='yes', answer='yes',
                 route='provider', firstMS=10, totalMS=20)
            for task in sorted(BASE_IDS | (EXTENDED_IDS if extended else set()))
            for round_no in (1, 2, 3)]


class CompareTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)

    def save(self, rows, name='matrix.jsonl'):
        path = Path(self.temp.name) / name
        path.write_text(''.join(json.dumps(row) + '\n' for row in rows))
        return path

    def test_identical_and_extended(self):
        for extended in (False, True):
            rows = load_matrix(self.save(matrix(extended)))
            result = compare(rows, list(reversed(rows)))
            self.assertTrue(result['passed'])
            self.assertEqual(result['baseline']['timings']['firstMS']['p95'], 10)

    def test_reuses_scorer(self):
        rows = matrix()
        for row in rows:
            if row['id'] == 'rewrite':
                row.update(expected='Tuesday 16:00', answer='Tuesday at 4 pm')
        self.assertEqual(compare(rows, rows)['baseline']['checks'], len(rows))

    def test_accuracy_losses_not_offset_by_gains(self):
        before = matrix()
        before[3]['answer'] = 'wrong'
        after = copy.deepcopy(before)
        after[3]['answer'] = 'yes'
        after[0]['answer'] = 'wrong'
        result = compare(before, after)
        self.assertIn('accuracy', result['failures'])
        self.assertEqual(result['accuracy_losses_by_task'], {before[0]['id']: 1})
        self.assertIn('stability', result['failures'])
        self.assertTrue(compare(before, after, 1, 1)['passed'])

    def test_routes_and_mode(self):
        before = matrix()
        after = copy.deepcopy(before)
        after[0]['route'] = 'local'
        result = compare(before, after)
        self.assertEqual(result['route_changes'], 1)
        self.assertEqual(result['candidate']['routes']['local']['trials'], 1)
        for row in after:
            row['model'] = 'Evie + synthetic'
        with self.assertRaises(InvalidMatrix):
            compare(before, after)

    def test_changed_definitions(self):
        for key in ('prompt', 'expected'):
            before = matrix()
            after = copy.deepcopy(before)
            after[0][key] = 'changed'
            with self.assertRaises(InvalidMatrix):
                compare(before, after)

    def test_timings_percentiles_and_thresholds(self):
        before = matrix()
        after = copy.deepcopy(before)
        for index, row in enumerate(after):
            row['totalMS'] = index + 20
        result = compare(before, after, max_p50_regression_pct=0,
                         max_p95_regression_pct=0)
        self.assertEqual(result['candidate']['timings']['totalMS']['p50'], 34.5)
        self.assertEqual(result['candidate']['timings']['totalMS']['p95'], 48)
        self.assertIn('totalMS.p50', result['failures'])
        self.assertIn('totalMS.p95', result['failures'])
        self.assertTrue(compare(before, after, max_p95_regression_pct=140)['passed'])

    def test_missing_and_zero_timings(self):
        before = matrix()
        for row in before:
            row['firstMS'] = None
        before = load_matrix(self.save(before))
        self.assertTrue(compare(before, before)['passed'])
        self.assertIn('firstMS.p95', compare(
            before, before, max_p95_regression_pct=5)['failures'])
        for row in before:
            row.update(firstMS=0, totalMS=0)
        self.assertTrue(compare(before, before, max_p95_regression_pct=0)['passed'])
        after = copy.deepcopy(before)
        for row in after:
            row['totalMS'] = 1
        self.assertIn('totalMS.p95', compare(
            before, after, max_p95_regression_pct=100)['failures'])

    def test_invalid_fields(self):
        mutations = [('round', True), ('round', 4), ('route', 'other'),
                     ('model', ''), ('answer', None), ('expected', 1),
                     ('prompt', ''), ('totalMS', -1), ('totalMS', True),
                     ('totalMS', float('nan')), ('firstMS', float('inf')),
                     ('firstMS', 21), ('id', 'unknown-task')]
        for key, value in mutations:
            with self.subTest(key=key, value=value):
                rows = matrix()
                rows[0][key] = value
                with self.assertRaises(InvalidMatrix):
                    load_matrix(self.save(rows))
        for rows in ([], matrix()[:-1], matrix() + [matrix()[0]],
                     matrix()[:-1] + [matrix()[0]], [None]):
            with self.assertRaises(InvalidMatrix):
                load_matrix(self.save(rows))
        for key in ('model', 'prompt', 'expected'):
            rows = matrix()
            rows[0][key] = 'different'
            with self.assertRaises(InvalidMatrix):
                load_matrix(self.save(rows))

    def test_bad_json_and_missing_fields(self):
        for content in ('{', '{}\n\n', '{"id":"sum","id":"sum"}', '[]'):
            path = Path(self.temp.name) / 'bad'
            path.write_text(content)
            with self.assertRaises(InvalidMatrix):
                load_matrix(path)
        for key in matrix()[0]:
            rows = matrix()
            del rows[0][key]
            with self.assertRaises(InvalidMatrix):
                load_matrix(self.save(rows))

    def test_cli_privacy_and_exit_codes(self):
        before = matrix()
        after = copy.deepcopy(before)
        after[0]['answer'] = 'SYNTHETIC ANSWER SECRET'
        a, b = self.save(before, 'a'), self.save(after, 'b')
        for args, code in (([str(a), str(a)], 0), ([str(a), str(b)], 1),
                           ([str(a), str(b), '--max-accuracy-loss', 'nan'], 2),
                           ([str(a), str(b), '--max-stability-loss', '-1'], 2),
                           ([str(a), str(b) + '-missing'], 2)):
            output, errors = io.StringIO(), io.StringIO()
            with contextlib.redirect_stdout(output), contextlib.redirect_stderr(errors):
                self.assertEqual(main(args), code)
            self.assertNotIn('SECRET', output.getvalue() + errors.getvalue())
            self.assertNotIn('synthetic', output.getvalue() + errors.getvalue())


if __name__ == '__main__':
    unittest.main()
