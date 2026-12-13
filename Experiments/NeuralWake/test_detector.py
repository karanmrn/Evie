import math
import unittest
from pathlib import Path
from unittest.mock import patch

import detector as d
from fixtures import TRAIN, DEV, TEST, render


class Tests(unittest.TestCase):
    def test_partition(self):
        voices = TRAIN + DEV + TEST
        self.assertEqual(len(voices), len(set(voices)))

    @patch('fixtures.subprocess.run')
    def test_file_only(self, run):
        root = Path('fixtures')
        render(root)
        self.assertEqual(run.call_count, 132)
        for call in run.call_args_list:
            args = call.args[0]
            self.assertEqual(args[0], '/usr/bin/say')
            path = Path(args[args.index('-o') + 1])
            self.assertEqual(path.parent, root)
            self.assertEqual(path.suffix, '.wav')

    def test_silence(self):
        self.assertEqual(d.features([0.] * 16000), [0.] * d.INPUT)

    def test_frequency_and_gain(self):
        def tone(hz, gain):
            return d.features([gain * math.sin(2*math.pi*hz*i/16000) for i in range(16000)])
        low = tone(500, 1)
        high = tone(2000, 1)
        self.assertGreater(max(abs(a-b) for a,b in zip(low, high)), 1.)
        self.assertLess(max(abs(a-b) for a,b in zip(low, tone(500, .5))), .001)

    def test_snr(self):
        x = [.1] * 16000
        y = d.noisy(x, 10, 42)
        self.assertAlmostEqual(sum((a-b)**2 for a,b in zip(x,y)), 16., places=5)

    def test_learns(self):
        a = [1.] * d.INPUT
        b = [-1.] * d.INPUT
        model = d.fit([(a, True), (b, False)] * 4)
        self.assertGreater(model(a), .9)
        self.assertLess(model(b), .1)

    def test_cutoff(self):
        self.assertGreater(d.cutoff([.3, .71]), .71)
