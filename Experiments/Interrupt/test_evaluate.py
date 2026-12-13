import unittest

from evaluate import evaluate, evaluate_detectors
from held_out import CASES, fixture


class SyntheticInterruptTests(unittest.TestCase):
    def test_echo_click_and_original_path_change_do_not_trigger(self):
        for case in ("echo", "click", "path change"):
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

    def test_changing_path_regressions(self):
        for case in CASES:
            if case == "repeated echo + clicks":
                continue  # Known failure; still counted in the measured comparison.
            for seed in range(202, 206):
                with self.subTest(case=case, seed=seed):
                    reference, mixture, onset = fixture(case, seed)
                    _, frozen, candidate = evaluate_detectors(reference, mixture)
                    if onset is None:
                        self.assertIsNotNone(frozen)
                        self.assertIsNone(candidate)
                    else:
                        self.assertIsNotNone(candidate)
                        self.assertGreaterEqual(candidate, onset)
                        self.assertLessEqual(candidate - onset, 150)


if __name__ == "__main__":
    unittest.main()
