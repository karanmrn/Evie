import io
import itertools
import unittest
from contextlib import redirect_stdout

from challenge import HEADER, VOICES, POSITIVE, NEGATIVE, parse, report


class ChallengeTests(unittest.TestCase):
    def setUp(self):
        self.lines = [",".join(HEADER)]
        for key in itertools.product(VOICES, POSITIVE + NEGATIVE, ("clean", "6")):
            self.lines.append(",".join((*key, "reject", "reject", "full", "200", "300")))

    def test_complete(self):
        data = parse(self.lines)
        self.assertEqual(len(data), 64)
        out = io.StringIO()
        with redirect_stdout(out):
            report(data)
        self.assertIn("both\nclean wake 0/12, full 0/4, false 0/20", out.getvalue())
        self.assertIn("either\nclean wake 12/12, full 4/4, false 20/20", out.getvalue())

    def test_invalid(self):
        for rows in (self.lines[:-1], self.lines[:-1] + [self.lines[1]],
                     self.lines[:1] + [self.lines[1].replace("reject", "timeout")] + self.lines[2:],
                     self.lines[:-1] + [self.lines[-1].replace("300", "-1")]):
            with self.assertRaises(ValueError):
                parse(rows)
