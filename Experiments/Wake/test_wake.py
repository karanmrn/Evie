import io
import struct
import unittest
import wave

from wake import RATE, features, spot, synth, PHRASE, wav


class WakeTests(unittest.TestCase):
    def setUp(self):
        self.template = features(synth())

    def test_embedded_noisy_slower_and_quieter(self):
        phrase = synth(stretch=1.15, noise=.015, gain=.45)
        clip = [0.] * (RATE // 2) + phrase + synth(PHRASE[::-1])
        score, end = spot(self.template, clip)
        self.assertGreaterEqual(score, .85)
        self.assertAlmostEqual(end, .5 + len(phrase) / RATE, delta=.12)

    def test_rejects_non_keywords(self):
        for clip in ([], [0.] * RATE, synth(gain=0, noise=.1),
                     synth(PHRASE[::-1]), synth(PHRASE[2:])):
            with self.subTest(length=len(clip)):
                self.assertLess(spot(self.template, clip)[0], .85)

    def test_pcm_input(self):
        for rate in (RATE, 8000):
            data = io.BytesIO()
            with wave.open(data, 'wb') as out:
                out.setparams((1, 2, rate, 0, 'NONE', 'not compressed'))
                out.writeframes(b''.join(struct.pack('<h', int(x * 32768)) for x in synth()))
            data.seek(0)
            if rate == RATE:
                self.assertGreater(spot(self.template, wav(data))[0], .99)
            else:
                with self.assertRaises(ValueError):
                    wav(data)

    def test_invalid_reference(self):
        with self.assertRaises(ValueError):
            spot(features([0.] * RATE), synth())
