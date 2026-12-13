import math
import unittest
from pathlib import Path
from unittest.mock import patch

import detector as d
from fixtures import TRAIN, DEV, TEST, corpus, render
from evaluate import variants, shifted, centered


class Tests(unittest.TestCase):
    def test_partition(self):
        voices = TRAIN + DEV + TEST
        self.assertEqual(len(voices), len(set(voices)))

    @patch('fixtures.subprocess.run')
    def test_file_only(self, run):
        root = Path('fixtures')
        render(root)
        self.assertEqual(TEST, ['Rishi', 'Tessa', 'Eddy (English (US))', 'Flo (English (US))'])
        calls = run.call_args_list
        self.assertEqual(len(calls), 132 + 6 * 10)
        self.assertEqual(calls[88].args[0][2], 'Rishi')
        for call in calls[132:]:
            self.assertIn(call.args[0][2], TRAIN)
            self.assertIn(call.args[0][4], ['145', '215'])
        for call in run.call_args_list:
            args = call.args[0]
            self.assertEqual(args[0], '/usr/bin/say')
            path = Path(args[args.index('-o') + 1])
            self.assertEqual(path.parent, root)
            self.assertEqual(path.suffix, '.wav')

    def test_frozen_evaluation(self):
        # Indices also fix the +10 dB seeds. No training variants on dev/test.
        rows = list(corpus(Path('.')))
        phrases = ['Hey Evie', 'Hey Evie', 'Hey Evie', 'Siri', 'Hey Siri',
                   'Hey Eva', 'Hey Stevie', 'Hey Ivy', 'Evie', 'Hey easy', 'What time is it']
        expected = [(v, p, r) for v in DEV + TEST
                    for p, r in zip(phrases, [145, 175, 215] + [175]*8)]
        self.assertEqual([(v, p, r) for v, _, p, r, _ in rows if v not in TRAIN], expected)
        self.assertEqual(rows[66][0], DEV[0])

    def test_augmentation_is_train_only(self):
        x = [.1] * 320
        for i, (voice, _, _, _, _) in enumerate(corpus(Path('.'))):
            clips = dict(variants(x, voice, i))
            self.assertEqual(clips['clean'], x)
            self.assertEqual(clips['10dB'], d.noisy(x, 10, 100+i))
            if voice in TRAIN:
                self.assertEqual(clips['6dB'], d.noisy(x, 6, 6000+i))
                self.assertEqual(clips['15dB'], d.noisy(x, 15, 15000+i))
            else:
                self.assertEqual(set(clips), {'clean', '10dB'})

    def test_spectral_augmentation(self):
        row = list(range(d.INPUT))
        self.assertEqual(centered(list(range(16))*24), [0.] * d.INPUT)
        original, lower, upper = shifted(row)
        self.assertEqual(original, row)
        self.assertEqual(lower[15:18], [14, 16, 16])
        self.assertEqual(upper[14:17], [15, 15, 17])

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
