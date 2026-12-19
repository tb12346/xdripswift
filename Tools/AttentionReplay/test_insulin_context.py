import datetime as dt
import unittest
from urllib.parse import parse_qs, urlsplit
from insulin_context import contexts, download_insulin, normalize, timestamp
from fetch_history import ImportFailure

START = 1700000000


def row(offset=0, identifier="a", kind="Bolus"):
    t = START + offset
    return {"created_at": dt.datetime.fromtimestamp(t, dt.timezone.utc).isoformat(),
            "srvCreated": (t + 60) * 1000, "srvModified": (t + 60) * 1000,
            "identifier": identifier, "eventType": kind, "insulin": 2}


class InsulinTests(unittest.TestCase):
    def test_timestamp_requires_timezone(self):
        with self.assertRaises(ImportFailure):
            timestamp("2026-01-01T12:00:00")
        self.assertEqual(timestamp("2026-01-01T13:00:00+01:00"), timestamp("2026-01-01T12:00:00Z"))

    def test_current_revision_not_backdated(self):
        raw = row(); raw["srvModified"] = (START + 3600) * 1000
        e = normalize(raw); e["id"] = "local"
        self.assertEqual(e["availableAt"], START + 3600)
        self.assertEqual(contexts([e], START + 1800), [])
        self.assertEqual(contexts([e], START + 1800, optimistic=True)[0]["recordedAt"], START)
        self.assertNotIn("insulin", e)
        self.assertNotIn("identifier", e)

    def test_unknown_availability_is_not_assumed_contemporaneous(self):
        raw = row(); del raw["srvCreated"]; del raw["srvModified"]
        e = normalize(raw); e["id"] = "local"
        self.assertIsNone(e["availableAt"])
        self.assertEqual(contexts([e], START + 3600), [])
        self.assertEqual(len(contexts([e], START + 3600, optimistic=True)), 1)

    def test_basal_long_acting_extended_and_unknown_not_bolus_context(self):
        for kind in ["Long Acting Insulin", "Temp Basal", "Combo Bolus", "unknown"]:
            e = normalize(row(kind=kind)); e["id"] = "local"
            self.assertEqual(contexts([e], START + 3600), [])

    def test_conflicting_timestamps_rejected(self):
        raw = row(); raw["date"] = (START + 20) * 1000
        with self.assertRaises(ImportFailure): normalize(raw)

    def test_bad_quantity_never_creates_context(self):
        for v in [True, 0, -1, float("nan"), "2"]:
            raw = row(); raw["insulin"] = v
            with self.assertRaises(ImportFailure): normalize(raw)

    def test_paging_duplicate_identity_and_cutoff(self):
        pages = iter([[row(), row()], [row(120, "b"), row(3600, "c")]])
        queries = []
        def get(url, bearer=None):
            if bearer is None: return {"token": "synthetic"}
            queries.append(parse_qs(urlsplit(url).query))
            return {"result": next(pages)}
        events = download_insulin("https://example.test", "synthetic", START, START + 3600, get)
        self.assertEqual(len(events), 2)
        self.assertEqual([e["id"] for e in events], ["insulin-0001", "insulin-0002"])
        self.assertEqual(queries[1]["skip"], ["2"])
        self.assertEqual(queries[0]["sort"], ["created_at"])
        self.assertNotIn("notes", queries[0]["fields"][0])

    def test_contradictory_duplicate_dose_fails_without_retaining_doses(self):
        first = row(); second = row(); second["insulin"] = 3
        def get(url, bearer=None):
            return {"token": "synthetic"} if bearer is None else {"result": [first, second]}
        with self.assertRaises(ImportFailure):
            download_insulin("https://example.test", "synthetic", START, START + 3600, get)

    def test_no_source_identity_fails_instead_of_guessing_deduplication(self):
        raw = row(); del raw["identifier"]
        def get(url, bearer=None):
            return {"token": "synthetic"} if bearer is None else {"result": [raw]}
        with self.assertRaises(ImportFailure):
            download_insulin("https://example.test", "synthetic", START, START + 3600, get)
