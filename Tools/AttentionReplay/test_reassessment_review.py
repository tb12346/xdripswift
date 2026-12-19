import copy
import unittest
from reassessment_review import compare, markdown


class ReassessmentReviewTests(unittest.TestCase):
    def fixture(self):
        data = {"readings": [{"observedAt": t, "receivedAt": t, "glucose": 200} for t in range(0, 1801, 300)]}
        rows = [{"at": r["observedAt"], "decision": "quiet", "reason": "synthetic", "slopePerMinute": 0} for r in data["readings"]]
        old = {name: {"policy": {"name": name}, "rows": rows} for name in ["A-shorter-wait", "B-longer-wait", "fixed-baseline"]}
        new = copy.deepcopy(old)
        new["C-bounded-reassessment"] = {"policy": {"name": "C-bounded-reassessment"}, "rows": copy.deepcopy(rows)}
        return data, {"events": []}, new, old

    def test_quiet_censored_window_renders_without_false_recovery(self):
        data, insulin, new, old = self.fixture()
        result = compare(data, insulin, new, new, old, old)
        text = markdown(result)
        self.assertIn("end-of-data", text)
        self.assertIn("not proven misses", text)
        self.assertTrue(result["originalTimelinesPreserved"])
        self.assertNotIn("configurations unchanged", text.lower())

    def test_changed_control_timeline_rejected(self):
        data, insulin, new, old = self.fixture()
        new["A-shorter-wait"]["rows"][0]["decision"] = "notify"
        with self.assertRaises(ValueError): compare(data, insulin, new, new, old, old)

    def test_revised_rules_remain_distinct_from_controls(self):
        data, insulin, new, old = self.fixture()
        new["C-bounded-reassessment"]["rows"][0]["decision"] = "notify"
        result = compare(data, insulin, new, new, old, old)
        self.assertEqual(result["policyMetrics"]["recorded-insulin/C-bounded-reassessment"]["prompts"], 1)
        self.assertEqual(result["policyMetrics"]["recorded-insulin/A-shorter-wait"]["prompts"], 0)
