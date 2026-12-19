import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch
import ssl
import socket
import subprocess
import urllib.error
import urllib.request
from urllib.parse import parse_qs, urlsplit

from fetch_history import (IMPORTER_USER_AGENT, ImportFailure, NoRedirect, download,
                           make_get, save_private, site_url, split_history, write_status)


class FakeServer:
    def __init__(self, pages):
        self.pages = iter(pages)
        self.calls = []

    def __call__(self, url, bearer=None):
        self.calls.append((url, bearer))
        if "/authorization/request/" in url:
            return {"token": "synthetic-jwt"}
        return {"result": next(self.pages)}


def row(t, glucose=200):
    return {"date": t, "sgv": glucose, "type": "sgv"}


class ImportTests(unittest.TestCase):
    def test_transport_identifies_importer_and_uses_get(self):
        response = Mock(status=200)
        response.read.return_value = b'{"token":"synthetic-jwt"}'
        opened = Mock()
        opened.__enter__ = Mock(return_value=response)
        opened.__exit__ = Mock(return_value=False)
        opener = Mock()
        opener.open.return_value = opened
        result = make_get(opener)("https://example.test/api/v2/authorization/request/synthetic-token")
        self.assertEqual(result, {"token": "synthetic-jwt"})
        request = opener.open.call_args.args[0]
        self.assertEqual(request.get_method(), "GET")
        self.assertEqual(request.get_header("User-agent"), IMPORTER_USER_AGENT)
        self.assertEqual(request.get_header("Cache-control"), "no-store")
        self.assertFalse(request.has_header("Authorization"))

    def test_http_error_reports_stage_and_code_without_leaking_secrets(self):
        for code in [400, 401, 403, 404, 429, 500]:
            for bearer, stage in [(None, "Connection/authentication"), ("secret-jwt", "Glucose download")]:
                opener = Mock()
                opener.open.side_effect = urllib.error.HTTPError(
                    "https://example.test/secret-token", code, "secret-server-reason", {}, None)
                with self.assertRaises(ImportFailure) as result:
                    make_get(opener)("https://example.test/secret-token", bearer)
                message = str(result.exception)
                self.assertIn(stage, message)
                self.assertIn(str(code), message)
                self.assertNotIn("secret", message)
                self.assertNotIn("example.test", message)

    def test_network_errors_are_classified_without_raw_details(self):
        for reason, expected in [
            (ssl.SSLCertVerificationError(1, "secret-token"), "certificate verification"),
            (ssl.SSLError(1, "secret-token"), "TLS connection"),
            (socket.gaierror(8, "secret-token"), "could not be resolved"),
            (TimeoutError("secret-token"), "timed out"),
            (ConnectionRefusedError("secret-token"), "network connection"),
        ]:
            opener = Mock()
            opener.open.side_effect = urllib.error.URLError(reason)
            with self.assertRaises(ImportFailure) as result:
                make_get(opener)("https://example.test/secret-token")
            self.assertIn(expected, str(result.exception))
            self.assertNotIn("secret-token", str(result.exception))

    def test_invalid_json_is_redacted(self):
        response = Mock(status=200)
        response.read.return_value = b'private-health-secret: not JSON'
        opened = Mock()
        opened.__enter__ = Mock(return_value=response)
        opened.__exit__ = Mock(return_value=False)
        opener = Mock()
        opener.open.return_value = opened
        with self.assertRaises(ImportFailure) as result:
            make_get(opener)("https://example.test/secret-token", "private-jwt")
        self.assertIn("Glucose download", str(result.exception))
        self.assertIn("not valid JSON", str(result.exception))
        self.assertNotIn("private", str(result.exception))
        self.assertNotIn("secret", str(result.exception))

    def test_default_transport_keeps_certificate_verification_and_redirect_refusal(self):
        with patch("fetch_history.urllib.request.build_opener") as build:
            make_get()
        handlers = build.call_args.args
        self.assertTrue(any(isinstance(handler, NoRedirect) for handler in handlers))
        tls = next(handler for handler in handlers if isinstance(handler, urllib.request.HTTPSHandler))
        self.assertEqual(tls._context.verify_mode, ssl.CERT_REQUIRED)
        self.assertTrue(tls._context.check_hostname)

    def test_status_is_private_and_does_not_overwrite(self):
        with tempfile.TemporaryDirectory() as temp:
            dest = Path(temp) / "PrivateHealthData" / "attempt"
            write_status(dest, "failed", "Connection/authentication failed (HTTP 403).")
            file = dest.parent / "attempt.status.json"
            self.assertEqual(file.stat().st_mode & 0o777, 0o600)
            self.assertEqual(set(json.loads(file.read_text())), {"status", "message"})
            self.assertFalse(dest.exists())
            with self.assertRaises(FileExistsError):
                write_status(dest, "download_complete", "Do not overwrite")

    def test_launcher_clearly_stops_on_import_failure(self):
        source = Path(__file__).resolve().parent / "Import Nightscout.command"
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp) / "Tools" / "AttentionReplay"
            directory.mkdir(parents=True)
            script = directory / source.name
            script.write_text(source.read_text())
            (directory / "fetch_history.py").write_text("print('Synthetic failure')\nraise SystemExit(1)\n")
            result = subprocess.run(["/bin/zsh", str(script)], input="\n", text=True, capture_output=True)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("did NOT finish", result.stdout)
            self.assertNotIn("Preparing the offline comparison tool", result.stdout)

    def test_short_pages_continue_until_empty(self):
        server = FakeServer([[row(1000)], [row(2000)], []])
        rows, duplicates = download("https://example.test", "synthetic-token", 0, 3000, server)
        self.assertEqual(len(rows), 2)
        self.assertEqual(duplicates, 0)
        self.assertEqual(len(server.calls), 4)
        second_page = parse_qs(urlsplit(server.calls[2][0]).query)
        self.assertEqual(second_page["skip"], ["1"])
        self.assertEqual(second_page["date$gte"], ["0"])
        self.assertNotIn("date$lt", second_page)
        self.assertEqual(second_page["type"], ["sgv"])
        self.assertEqual(server.calls[1][1], "synthetic-jwt")
        self.assertTrue(all("/entries?" in url for url, _ in server.calls[1:]))

    def test_duplicate_identical_kept_once(self):
        rows, count = download("https://example.test", "fake", 0, 3000,
                               FakeServer([[row(1000), row(1000)], []]))
        self.assertEqual((len(rows), count), (1, 1))

    def test_frozen_end_excludes_new_arrivals_and_stops_paging(self):
        server = FakeServer([[row(1000), row(2000)], [row(2999), row(3000), row(4000)]])
        rows, _ = download("https://example.test", "fake", 0, 3000, server)
        self.assertEqual([r["observedAt"] for r in rows], [1, 2, 2.999])
        self.assertEqual(len(server.calls), 3)  # Auth and two pages; no third page needed.

    def test_ignored_lower_bound_is_not_silently_clipped(self):
        with self.assertRaisesRegex(ImportFailure, "before the requested start"):
            download("https://example.test", "fake", 1000, 3000, FakeServer([[row(999), row(1000)]]))

    def test_out_of_order_across_end_boundary_rejects_batch(self):
        with self.assertRaisesRegex(ImportFailure, "paging order"):
            download("https://example.test", "fake", 0, 3000,
                     FakeServer([[row(1000), row(3000), row(2000)]]))

    def test_host_that_overwrites_same_field_operators(self):
        # Reproduces the observed host: last operator for a given field wins.
        source = [row(500), row(1000), row(2000), row(3000), row(4000)]
        calls = []
        def server(url, bearer=None):
            if bearer is None:
                return {"token": "fake-jwt"}
            query = parse_qs(urlsplit(url).query)
            calls.append(query)
            selected = source
            if "date$gte" in query:
                selected = [r for r in source if r["date"] >= int(query["date$gte"][0])]
            if "date$lt" in query:
                selected = [r for r in source if r["date"] < int(query["date$lt"][0])]
            skip = int(query["skip"][0])
            return {"result": selected[skip:skip + 2]}
        rows, _ = download("https://example.test", "fake", 1000, 3000, server)
        self.assertEqual([r["observedAt"] for r in rows], [1, 2])
        self.assertTrue(all("date$gte" in q and "date$lt" not in q for q in calls))

    def test_conflict_rejected(self):
        with self.assertRaises(ImportFailure):
            download("https://example.test", "fake", 0, 3000,
                     FakeServer([[row(1000), row(1000, 250)]]))

    def test_ignored_paging_rejected(self):
        with self.assertRaises(ImportFailure):
            download("https://example.test", "fake", 0, 3000,
                     FakeServer([[row(1000)], [row(1000)]]))

    def test_unknown_sensor_type_rejected(self):
        invalid = row(1000); invalid["type"] = "mbg"
        with self.assertRaises(ImportFailure):
            download("https://example.test", "fake", 0, 3000, FakeServer([[invalid]]))

    def test_bad_values_and_window_rejected(self):
        for invalid in [row(-1), row(3000), row(1000, float("nan")), row(True), row(1000, True)]:
            with self.assertRaises(ImportFailure):
                download("https://example.test", "fake", 0, 3000, FakeServer([[invalid]]))

    def test_secret_bearing_or_insecure_site_rejected(self):
        for site in ["http://example.test", "https://u:p@example.test", "https://example.test?token=fake",
                     "https://example.test/path", "https://example.test/#token=fake"]:
            with self.assertRaises(ImportFailure):
                site_url(site)

    def test_redirect_is_refused(self):
        with self.assertRaises(ImportFailure):
            NoRedirect().redirect_request(None, None, 302, "", {}, "https://elsewhere.test")

    def test_chronological_split_disjoint_and_fixed_by_time(self):
        data = [{"observedAt": t, "receivedAt": t, "glucose": 200} for t in range(100)]
        splits, boundaries = split_history(data, 0, 100000)
        self.assertEqual([len(rows) for rows in splits.values()], [60, 20, 20])
        self.assertEqual(boundaries, [0, 60, 80, 100])
        self.assertEqual(splits["holdout"][0]["observedAt"], 80)

    def test_private_files_exclude_secrets_and_unrequested_fields(self):
        rows, _ = download("https://example.test", "synthetic-token", 0, 3000,
                           FakeServer([[dict(row(1000), insulin=999, device="not-retained")], []]))
        splits, boundaries = split_history(rows, 0, 3000)
        with tempfile.TemporaryDirectory() as temp:
            dest = Path(temp) / "synthetic-import"
            save_private(dest, splits, boundaries, 0)
            self.assertTrue((dest / "manifest.json").exists())
            for file in dest.iterdir():
                self.assertEqual(file.stat().st_mode & 0o777, 0o600)
                contents = file.read_text()
                self.assertNotIn("synthetic-token", contents)
                self.assertNotIn("example.test", contents)
                self.assertNotIn("not-retained", contents)
                self.assertNotIn('"insulin"', contents)
            data = json.loads((dest / "development.json").read_text())
            self.assertEqual(data["contexts"], [])
            self.assertEqual(set(data["readings"][0]), {"observedAt", "receivedAt", "glucose"})
            with self.assertRaises(FileExistsError):
                save_private(dest, splits, boundaries, 0)

    def test_unsorted_page_rejected(self):
        with self.assertRaises(ImportFailure):
            download("https://example.test", "fake", 0, 3000,
                     FakeServer([[row(2000), row(1000)]]))


if __name__ == "__main__":
    unittest.main()
