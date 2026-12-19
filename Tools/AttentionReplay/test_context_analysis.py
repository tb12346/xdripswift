import unittest
from context_analysis import GAP, Trace, outcome_bucket, recent_insulin, reference_windows, window_comparison


def reading(minutes, glucose=200):
    return {"observedAt": minutes * 60, "receivedAt": minutes * 60, "glucose": glucose}


class ContextAnalysisTests(unittest.TestCase):
    def test_windows_need_persistence_and_do_not_bridge_gaps(self):
        rows = [reading(t) for t in [0, 5, 10, 15, 40, 45]]
        w = reference_windows(rows, 180)
        self.assertEqual(len(w), 1)
        self.assertEqual(w[0]["end"], 15 * 60)
        self.assertEqual(w[0]["closedBy"], "gap")

    def test_below_band_breaks_window_and_end_is_censored(self):
        rows = [reading(0), reading(5, 170)] + [reading(t) for t in [10, 15, 20, 25]]
        w = reference_windows(rows, 180)
        self.assertEqual(w[0]["start"], 10 * 60)
        self.assertEqual(w[0]["closedBy"], "end-of-data")

    def test_future_insulin_knowledge_cannot_classify_prior_prompt(self):
        events = [{"category": "bolus", "occurredAt": 0, "availableAt": 600}]
        self.assertIsNone(recent_insulin(events, 300))
        self.assertIsNotNone(recent_insulin(events, 600))
        self.assertIsNotNone(recent_insulin(events, 300, use_event_time=True))

    def test_followup_rejects_gaps_and_incomplete_horizon(self):
        self.assertIsNone(Trace([reading(t) for t in [0, 5, 10, 60]]).subsequent_change(0))
        self.assertIsNone(Trace([reading(t) for t in [0, 5, 10]]).subsequent_change(0))
        trace = Trace([reading(t, 200 - t) for t in range(0, 66, 5)])
        self.assertEqual(trace.subsequent_change(0), -60)
        self.assertEqual(outcome_bucket(trace.subsequent_change(0)), "lower-by-at-least-30")

    def test_future_reading_not_used_as_baseline_at_event(self):
        t = Trace([reading(0, 100), reading(5, 200)])
        self.assertEqual(t.before(4 * 60)["glucose"], 100)
        self.assertIsNone(t.before(-1))

    def test_related_prompt_lookback_is_explicit_and_bounded(self):
        window = [{"start": 60 * 60, "end": 90 * 60, "peak": 200, "closedBy": "end-of-data"}]
        runs = {"early": {"rows": [{"at": 30 * 60, "decision": "notify"}]},
                "tooEarly": {"rows": [{"at": 29 * 60, "decision": "notify"}]},
                "late": {"rows": [{"at": 70 * 60, "decision": "notify"}]}}
        policies = window_comparison(window, runs, [])[0]["policies"]
        self.assertTrue(policies["early"]["promptInPrior30m"])
        self.assertIsNone(policies["tooEarly"]["firstRelatedPromptMinutes"])
        self.assertEqual(policies["late"]["firstRelatedPromptMinutes"], 10)
