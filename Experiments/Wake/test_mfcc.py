import unittest

import mfcc
from wake import RATE, synth, PHRASE


class AcousticTests(unittest.TestCase):
    def test_fft_matches_direct_transform(self):
        import cmath
        import math
        frame = synth()[:mfcc.SIZE]
        spectrum = mfcc.power(frame)
        for k in (0, 7, 41, 128, 256):
            direct = sum(x * mfcc.WINDOW[i] * cmath.exp(-1j * math.tau * k * i / mfcc.FFT)
                         for i, x in enumerate(frame))
            self.assertAlmostEqual(spectrum[k], abs(direct)**2)

    def test_silence(self):
        with self.assertRaises(ValueError):
            mfcc.enroll([0.] * RATE)
        ref = mfcc.enroll(synth())
        for clip in ([], [0.] * RATE):
            self.assertEqual(mfcc.score(ref, mfcc.frames(clip)), 0.)

    def test_order_gain_and_free_start(self):
        ref = mfcc.enroll(synth())
        embedded = [0.] * (RATE // 2) + synth(gain=.35) + [0.] * RATE
        self.assertGreater(mfcc.score(ref, mfcc.frames(embedded)), .98)
        self.assertLess(mfcc.score(ref, mfcc.frames(synth(PHRASE[::-1]))), .9)
