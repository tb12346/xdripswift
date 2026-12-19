#!/usr/bin/env python3
"""Explicit, glucose-only Nightscout download. No credentials in args, files or logs.

Requires a local interactive terminal for URL and hidden readable-token entry.
Uses the Nightscout v3 search contract, not private simulator Keychain extraction.
No third-party dependencies; all network requests are GET, redirects refused.
"""
import argparse
import getpass
import json
import math
import os
from pathlib import Path
import ssl
import socket
import subprocess
import sys
import time
import urllib.parse
import urllib.error
import urllib.request


class ImportFailure(Exception):
    """Deliberately contains no server response, credential, URL or raw row."""


IMPORTER_USER_AGENT = "AttentionReplay/0.1 (read-only historical research)"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ImportFailure("Redirect refused; check the direct HTTPS site address.")


def site_url(value):
    p = urllib.parse.urlsplit(value.strip())
    if (p.scheme != "https" or not p.hostname or p.username or p.password
            or p.query or p.fragment or p.path not in ("", "/")):
        raise ImportFailure("Enter the direct HTTPS Nightscout site, without paths or credentials.")
    return urllib.parse.urlunsplit(("https", p.netloc, "", "", ""))


def make_get(opener=None):
    # No cookie jar, disk cache, credential store, retries, proxy discovery, or telemetry.
    if opener is None:
        opener = urllib.request.build_opener(
            urllib.request.ProxyHandler({}), NoRedirect(),
            urllib.request.HTTPSHandler(context=ssl.create_default_context()))

    def get(url, bearer=None):
        headers = {"Accept": "application/json", "Cache-Control": "no-store",
                   "User-Agent": IMPORTER_USER_AGENT}
        if bearer:
            headers["Authorization"] = "Bearer " + bearer
        request = urllib.request.Request(url, headers=headers, method="GET")
        stage = "Glucose download" if bearer else "Connection/authentication"
        try:
            with opener.open(request, timeout=30) as response:
                if response.status != 200:
                    raise ImportFailure("Request was not accepted.")
                body = response.read(5_000_001)
                if len(body) > 5_000_000:
                    raise ImportFailure("Response exceeded the bounded import size.")
                return json.loads(body)
        except ImportFailure:
            raise
        except urllib.error.HTTPError as error:
            # Only the numeric HTTP code is safe: URL, reason, headers and body can contain secrets.
            hints = {
                400: "The server rejected the request format.",
                401: "The server did not accept authentication; check the readable token.",
                403: "Access was refused; this may be host filtering or token permissions.",
                404: "The requested API endpoint was not found.",
                429: "The server is limiting requests; wait before retrying.",
            }
            code = error.code if isinstance(error.code, int) and 100 <= error.code <= 599 else 0
            error.close()  # Release the response; implicit-cleanup warnings can include raw server reasons.
            hint = hints.get(code, "The server could not complete the request.")
            raise ImportFailure(f"{stage} failed (HTTP {code}). {hint}") from None
        except (urllib.error.URLError, ssl.SSLError, TimeoutError, OSError) as error:
            reason = error.reason if isinstance(error, urllib.error.URLError) else error
            if isinstance(reason, ssl.SSLCertVerificationError):
                hint = "TLS certificate verification failed. Certificate checks remain enabled."
            elif isinstance(reason, ssl.SSLError):
                hint = "A secure TLS connection could not be established."
            elif isinstance(reason, socket.gaierror):
                hint = "The site address could not be resolved; check the address and network."
            elif isinstance(reason, TimeoutError):
                hint = "The connection timed out; no complete download was saved."
            else:
                hint = "The network connection failed; check connectivity."
            raise ImportFailure(f"{stage} failed. {hint}") from None
        except (ValueError, UnicodeError):
            raise ImportFailure(f"{stage} failed. The response was not valid JSON.") from None
        except Exception:
            # HTTP and JSON exceptions may echo secret-bearing URLs or raw health content.
            raise ImportFailure("Request failed; check connectivity and read-only access.") from None
    return get


def write_status(dest, status, message):
    """One final, private status per attempt; callers supply only fixed/redacted messages."""
    dest.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    status_file = dest.parent / (dest.name + ".status.json")
    # Never overwrite another attempt or a user file. No URL, credential or API response.
    descriptor = os.open(status_file, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        json.dump({"status": status, "message": message}, handle)


def download(base, token, start_ms, end_ms, get):
    base = site_url(base)
    if not token or len(token) > 1024 or any(c.isspace() for c in token):
        raise ImportFailure("Readable token is empty or malformed.")
    if not 0 < end_ms - start_ms <= 14 * 86400 * 1000:
        raise ImportFailure("Import must be a bounded window of at most 14 days.")
    # This path is the upstream authentication protocol. It is never logged locally.
    # Nightscout/reverse-proxy operators may log requests at the server.
    auth = get(base + "/api/v2/authorization/request/" + urllib.parse.quote(token, safe=""))
    if not isinstance(auth, dict) or not isinstance(auth.get("token"), str) or not auth["token"]:
        raise ImportFailure("Nightscout did not return an access token.")
    bearer = auth["token"]
    readings = {}
    duplicate_count = 0
    offset = 0
    fingerprints = set()
    previous_date = None

    def complete():
        if not readings:
            raise ImportFailure("No sensor glucose readings were returned for this window.")
        return [readings[t] for t in sorted(readings)], duplicate_count

    for _ in range(100):
        # Some hosted versions overwrite the first date operator with the second.
        # Use one server lower bound, ascending pages, and enforce the frozen end locally.
        # This also prevents newly arriving records from shifting earlier offset pages.
        query = urllib.parse.urlencode({
            "date$gte": start_ms, "type": "sgv",
            "sort": "date", "limit": 1000, "skip": offset, "fields": "date,sgv,type"
        })
        response = get(base + "/api/v3/entries?" + query, bearer)
        if not isinstance(response, dict) or not isinstance(response.get("result"), list):
            raise ImportFailure("Unexpected Nightscout response format.")
        page = response["result"]
        if not page:
            return complete()
        signature = []
        reached_end = False
        for row in page:
            if not isinstance(row, dict):
                raise ImportFailure("Malformed observation object; no partial history accepted.")
            stamp, glucose = row.get("date"), row.get("sgv")
            if (isinstance(stamp, bool) or not isinstance(stamp, (int, float))
                    or not math.isfinite(stamp)):
                raise ImportFailure("Invalid observation timestamp; no partial history accepted.")
            if stamp < start_ms:
                raise ImportFailure("Server returned observations before the requested start; date filter not honoured.")
            if previous_date is not None and stamp < previous_date:
                raise ImportFailure("Unstable or ignored paging order; no partial history accepted.")
            previous_date = stamp
            if stamp >= end_ms:
                reached_end = True
                continue  # Newer readings are not retained, interpreted, or included in splits.
            if row.get("type") != "sgv":
                raise ImportFailure("Non-sensor entry received; no partial history accepted.")
            if (isinstance(glucose, bool) or not isinstance(glucose, (int, float))
                    or not math.isfinite(glucose) or glucose <= 0):
                raise ImportFailure("Invalid glucose value; no partial history accepted.")
            signature.append((stamp, glucose))
            normalized = {"observedAt": stamp / 1000, "receivedAt": stamp / 1000, "glucose": glucose}
            if stamp in readings:
                if readings[stamp]["glucose"] != glucose:
                    raise ImportFailure("Conflicting observations at one timestamp; review data quality first.")
                duplicate_count += 1
            readings[stamp] = normalized
        if reached_end:
            return complete()
        fingerprint = tuple(signature)
        if fingerprint in fingerprints:
            raise ImportFailure("Repeated page; server may be ignoring pagination.")
        fingerprints.add(fingerprint)
        offset += len(page)
        # Continue to an EMPTY page even if the server caps pages below requested size.
    raise ImportFailure("Pagination exceeded the bounded import limit; no partial history accepted.")


def split_history(readings, start_ms, end_ms):
    # Freeze before examining values. Chronological 60/20/20 by requested time, not random rows.
    start, end = start_ms / 1000, end_ms / 1000
    cut1, cut2 = start + .6 * (end - start), start + .8 * (end - start)
    return {
        "development": [r for r in readings if start <= r["observedAt"] < cut1],
        "validation": [r for r in readings if cut1 <= r["observedAt"] < cut2],
        "holdout": [r for r in readings if cut2 <= r["observedAt"] < end],
    }, [start, cut1, cut2, end]


def private_destination(path):
    dest = Path(path).expanduser().resolve()
    if "PrivateHealthData" not in dest.parts or dest.exists():
        raise ImportFailure("Choose a new folder under the repository's ignored PrivateHealthData directory.")
    repo = Path(__file__).resolve().parents[2]
    try:
        relative = dest.relative_to(repo)
    except ValueError:
        raise ImportFailure("Private output must be inside this checkout's ignored directory.") from None
    ignored = subprocess.run(["git", "check-ignore", "-q", str(relative)], cwd=repo, capture_output=True)
    tracked = subprocess.run(["git", "ls-files", "--", str(relative)], cwd=repo, capture_output=True)
    if ignored.returncode != 0 or tracked.returncode != 0 or tracked.stdout:
        raise ImportFailure("Private output is not safely excluded from Git.")
    return dest


def save_private(dest, splits, boundaries, duplicate_count):
    dest.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    dest.mkdir(mode=0o700)  # Exclusive; never overwrite an earlier import.
    for name, rows in splits.items():
        payload = {"schemaVersion": 1, "readings": rows, "contexts": []}
        with (dest / (name + ".json")).open("x", encoding="utf-8") as handle:
            os.chmod(handle.name, 0o600)
            json.dump(payload, handle, separators=(",", ":"), allow_nan=False)
    manifest = {
        "schemaVersion": 1, "status": "complete", "source": "Nightscout SGV only",
        "boundariesEpochSeconds": boundaries, "split": "chronological requested-time 60/20/20, frozen before analysis",
        "counts": {name: len(rows) for name, rows in splits.items()}, "duplicatesRemoved": duplicate_count,
        "receiptTiming": "UNKNOWN: receivedAt assumed equal to observedAt; not measured historical app delivery",
        "context": "UNKNOWN: no treatments, food or exercise requested",
        "pagination": "server lower date bound, ascending date, offset pages until empty or frozen local end; API is not a transaction snapshot",
        "holdout": "Do not analyze until candidate choice is frozen; no claim of clinical validation"
    }
    with (dest / "manifest.json").open("x", encoding="utf-8") as handle:
        os.chmod(handle.name, 0o600)
        json.dump(manifest, handle, indent=2)
    # Manifest is written last. If disk writing fails, a folder without it is incomplete.


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--days", type=int, choices=range(1, 15), default=14)
    parser.add_argument("--output", required=True, help="New, Git-ignored PrivateHealthData subfolder")
    args = parser.parse_args()
    if not sys.stdin.isatty():
        raise ImportFailure("Use a local interactive terminal; do not put credentials in chat, commands or pipes.")
    dest = private_destination(args.output)
    try:
        base = site_url(input("Direct Nightscout HTTPS address: "))
        token = getpass.getpass("Dedicated readable token (hidden, not saved): ").strip()
        end_ms = int(time.time() * 1000)
        start_ms = end_ms - args.days * 86400 * 1000
        print("Authenticating and requesting sensor glucose only. No treatment/profile requests or uploads.")
        rows, duplicates = download(base, token, start_ms, end_ms, make_get())
        del token
        splits, boundaries = split_history(rows, start_ms, end_ms)
        save_private(dest, splits, boundaries, duplicates)
    except ImportFailure as error:
        write_status(dest, "failed", str(error))
        raise
    except (KeyboardInterrupt, EOFError):
        write_status(dest, "cancelled", "Import cancelled; no completed download confirmed.")
        raise ImportFailure("Import cancelled.") from None
    except Exception:
        write_status(dest, "failed", "Import failed locally; inspect whether a complete manifest exists.")
        raise ImportFailure("Import failed locally; no raw error details printed.") from None
    write_status(dest, "download_complete", "Glucose import complete. Comparison completion must be checked separately.")
    print("Download complete. Private development, validation and untouched holdout files saved locally.")
    print("Read manifest before analysis. An empty partition means insufficient data, not a successful policy test.")


if __name__ == "__main__":
    os.umask(0o077)
    try:
        main()
    except (ImportFailure, KeyboardInterrupt) as error:
        print(str(error) if isinstance(error, ImportFailure) else "Cancelled.", file=sys.stderr)
        sys.exit(1)
    except Exception:
        print("Import failed. No complete import exists without its manifest; no raw error details printed.", file=sys.stderr)
        sys.exit(1)
