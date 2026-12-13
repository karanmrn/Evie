import unittest

from evaluate import evaluate


class SyntheticInterruptTests(unittest.TestCase):
    def test_echo_and_click_do_not_trigger(self):
        for case in ("echo", "click"):
            for seed in range(4):
                with self.subTest(case=case, seed=seed):
                    baseline, candidate, _ = evaluate(case, seed)
                    self.assertIsNotNone(baseline)
                    self.assertIsNone(candidate)

    def test_sustained_independent_overlap_triggers(self):
        for case in ("overlap", "quiet overlap"):
            for seed in range(4):
                with self.subTest(case=case, seed=seed):
                    _, candidate, onset = evaluate(case, seed)
                    self.assertIsNotNone(candidate)
                    self.assertGreaterEqual(candidate, onset)
                    self.assertLessEqual(candidate - onset, 100)


if __name__ == "__main__":
    unittest.main()
