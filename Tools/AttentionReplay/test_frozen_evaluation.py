import unittest
from frozen_evaluation import CANDIDATE, CONTROL, gate_results, partition_bounds


class FrozenEvaluationTests(unittest.TestCase):
    def result(self, before=0, after=0, close="below-band", falling_a=1, falling_c=0):
        a, c = "recorded-insulin/" + CONTROL, "recorded-insulin/" + CANDIDATE
        w = {"id": 1, "closedBy": close, "policies": {
            a: {"firstRelatedPromptMinutes": before}, c: {"firstRelatedPromptMinutes": after}}}
        return {"reference180": [w], "reference250": [w], "policyMetrics": {
            a: {"fallingAtPrompt": falling_a}, c: {"fallingAtPrompt": falling_c}}}

    def test_gate_has_no_prompt_minimization_objective(self):
        self.assertTrue(gate_results(self.result(), 10)["passed"])

    def test_missing_higher_band_match_fails(self):
        self.assertFalse(gate_results(self.result(after=None), 10)["passed"])

    def test_delay_budget_is_exact_and_not_tuned_afterwards(self):
        self.assertTrue(gate_results(self.result(after=10), 10)["passed"])
        self.assertFalse(gate_results(self.result(after=10.01), 10)["passed"])

    def test_increased_falling_prompt_count_fails(self):
        self.assertFalse(gate_results(self.result(falling_c=2), 10)["passed"])

    def test_new_quiet_censored_high_is_not_silent_recovery(self):
        r = self.result(after=None, close="gap"); r["reference250"] = []
        self.assertFalse(gate_results(r, 10)["passed"])
        r["reference180"][0]["closedBy"] = "below-band"
        self.assertTrue(gate_results(r, 10)["passed"])

    def test_original_split_is_used_without_inspecting_observations(self):
        m = {"status": "complete", "boundariesEpochSeconds": [0, 60, 80, 100]}
        self.assertEqual(partition_bounds(m, "validation"), (60, 80))
        self.assertEqual(partition_bounds(m, "holdout"), (80, 100))
        m["boundariesEpochSeconds"] = [0, 60, 50, 100]
        with self.assertRaises(Exception): partition_bounds(m, "validation")
