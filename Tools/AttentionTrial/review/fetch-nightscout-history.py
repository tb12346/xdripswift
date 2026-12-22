#!/usr/bin/env python3
"""Read-only Nightscout history download for local Attention policy replay.

- Site address and readable token are typed into this terminal; the token is hidden,
  never saved, never printed, never passed as an argument.
- Saves sensor glucose (mg/dL) and the TIMES of positive rapid-insulin records only.
  Insulin amounts, notes, carbs, profiles and device status are never saved.
- Writes to a new owner-only folder outside any Git checkout (default ~/AttentionTrialData).
- GET requests only, redirects refused, no retries, no raw server errors printed.
Outputs readings.csv (epoch,mgdl) and insulin.csv (id,epoch,) matching review-phone.sh.
"""
import argparse
import datetime as dt
import getpass
import json
import math
import os
import ssl
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path


class Failure(Exception):
    """Messages are fixed strings: never a URL, token, server response or raw row."""


AGENT = "AttentionReplay/0.2 (read-only historical replay)"
RAPID = {"bolus", "correction bolus", "meal bolus", "snack bolus"}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise Failure("Redirect refused; enter the direct HTTPS site address.")


def site_url(value):
    value = value.strip()
    if "://" not in value:
        value = "https://" + value
    p = urllib.parse.urlsplit(value)
    if (p.scheme != "https" or not p.hostname or p.username or p.password
            or p.query or p.fragment or p.path not in ("", "/")):
        raise Failure("Enter the direct HTTPS Nightscout site, without paths or credentials.")
    return urllib.parse.urlunsplit(("https", p.netloc, "", "", ""))


def make_get():
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}), NoRedirect(),
        urllib.request.HTTPSHandler(context=ssl.create_default_context()))

    def get(url, bearer=None):
        headers = {"Accept": "application/json", "Cache-Control": "no-store", "User-Agent": AGENT}
        if bearer:
            headers["Authorization"] = "Bearer " + bearer
        try:
            with opener.open(urllib.request.Request(url, headers=headers, method="GET"), timeout=60) as r:
                if r.status != 200:
                    raise Failure("Request was not accepted.")
                body = r.read(20_000_001)
                if len(body) > 20_000_000:
                    raise Failure("Response exceeded the bounded size.")
                return json.loads(body)
        except Failure:
            raise
        except urllib.error.HTTPError as e:
            code = e.code if isinstance(e.code, int) and 100 <= e.code <= 599 else 0
            e.close()
            hint = {401: "Token not accepted; check it is a readable token.",
                    403: "Access refused; check token permissions.",
                    404: "API endpoint not found; Nightscout v14+ is needed.",
                    429: "Server is rate limiting; wait and retry."}.get(code, "Server could not complete the request.")
            raise Failure(f"Request failed (HTTP {code}). {hint}") from None
        except Exception:
            raise Failure("Network request failed; check the address and connectivity.") from None
    return get


def stamp_seconds(value):
    if isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value):
        return value / 1000
    if isinstance(value, str):
        try:
            d = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
            if d.tzinfo is not None:
                return d.timestamp()
        except ValueError:
            pass
    return None


def fetch_glucose(base, bearer, start_ms, end_ms, get):
    readings, cursor, pages = {}, start_ms, 0
    while pages < 2000:
        pages += 1
        q = urllib.parse.urlencode({"date$gte": cursor, "type": "sgv", "sort": "date",
                                    "limit": 1000, "fields": "date,sgv,type"})
        res = get(base + "/api/v3/entries?" + q, bearer)
        if not isinstance(res, dict) or not isinstance(res.get("result"), list):
            raise Failure("Unexpected glucose response format.")
        page = res["result"]
        newest = None
        for row in page:
            s, g = (row or {}).get("date"), (row or {}).get("sgv")
            if not isinstance(s, (int, float)) or isinstance(s, bool) or not math.isfinite(s):
                continue
            if s < cursor:
                raise Failure("Server ignored the date filter; no partial history kept.")
            newest = s if newest is None else max(newest, s)
            if s >= end_ms or row.get("type") != "sgv":
                continue
            if isinstance(g, (int, float)) and not isinstance(g, bool) and math.isfinite(g) and 20 <= g <= 600:
                readings[s] = g
        if newest is None or newest >= end_ms:
            return readings
        cursor = newest + 1
        print(f"  glucose: {len(readings):,} readings, up to {dt.datetime.fromtimestamp(newest / 1000):%d %b %Y}", end="\r", flush=True)
    raise Failure("Glucose paging exceeded the bounded limit.")


def fetch_insulin(base, bearer, start, end, get):
    times, kinds, seen, cursor, pages = [], {}, set(), start, 0
    while pages < 500:
        pages += 1
        lower = dt.datetime.fromtimestamp(cursor, dt.timezone.utc).isoformat()
        q = urllib.parse.urlencode({"created_at$gte": lower, "insulin$gt": 0, "sort": "created_at",
                                    "limit": 1000, "fields": "created_at,date,eventType,insulin,identifier,isValid"})
        res = get(base + "/api/v3/treatments?" + q, bearer)
        if not isinstance(res, dict) or not isinstance(res.get("result"), list):
            raise Failure("Unexpected treatment response format.")
        page = res["result"]
        newest, progressed = None, False
        for row in page:
            if not isinstance(row, dict):
                continue
            at = stamp_seconds(row.get("created_at", row.get("date")))
            if at is None:
                continue
            newest = at if newest is None else max(newest, at)
            ident = row.get("identifier") or f"{at}"
            if ident in seen:
                continue
            seen.add(ident); progressed = True
            if at >= end or row.get("isValid") is False:
                continue
            amount = row.get("insulin")  # Checked to be positive, then discarded.
            if isinstance(amount, bool) or not isinstance(amount, (int, float)) or not amount > 0:
                continue
            kind = str(row.get("eventType", "")).strip().lower()
            category = "rapid" if kind in RAPID else ("longActing" if "long" in kind or "basal" in kind else "other")
            kinds[category] = kinds.get(category, 0) + 1
            if category == "rapid":
                times.append(at)
        if newest is None or newest >= end or not progressed:
            return sorted(set(times)), kinds
        cursor = newest
    raise Failure("Treatment paging exceeded the bounded limit.")


def safe_destination(path):
    """Checks only; the folder is created after a complete download."""
    path = Path(path).expanduser().resolve()
    if path.exists():
        raise Failure("Output folder already exists; choose a new one.")
    parent = path.parent
    parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    inside = subprocess.run(["git", "-C", str(parent), "rev-parse", "--is-inside-work-tree"],
                            capture_output=True, text=True)
    if inside.returncode == 0 and inside.stdout.strip() == "true":
        raise Failure("Refusing to write health data inside a Git checkout.")
    return path


def write_private(path, text):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--days", type=int, default=365, choices=range(1, 731), metavar="1-730")
    p.add_argument("--output", default=f"~/AttentionTrialData/nightscout-{dt.date.today():%Y-%m-%d}")
    args = p.parse_args()
    if not sys.stdin.isatty():
        print("Run this in an interactive terminal so the token can be typed hidden.", file=sys.stderr)
        return 2
    try:
        dest = safe_destination(args.output)
        base = site_url(input("Nightscout address (e.g. yoursite.example.com): "))
        token = getpass.getpass("Readable token (hidden, not saved): ").strip()
        if not token or len(token) > 1024 or any(c.isspace() for c in token):
            raise Failure("Token is empty or malformed.")
        get = make_get()
        auth = get(base + "/api/v2/authorization/request/" + urllib.parse.quote(token, safe=""))
        del token
        if not isinstance(auth, dict) or not isinstance(auth.get("token"), str) or not auth["token"]:
            raise Failure("Nightscout did not return an access token.")
        bearer = auth["token"]
        end = time.time(); start = end - args.days * 86400
        print(f"Downloading {args.days} days (read-only)...")
        readings = fetch_glucose(base, bearer, int(start * 1000), int(end * 1000), get)
        print()
        insulin, kinds = fetch_insulin(base, bearer, start, end, get)
        if not readings:
            raise Failure("No glucose readings returned.")
        dest.mkdir(mode=0o700)
        write_private(dest / "readings.csv", "".join(f"{s / 1000:.3f},{g}\n" for s, g in sorted(readings.items())))
        write_private(dest / "insulin.csv", "".join(f"{i + 1},{t:.3f},\n" for i, t in enumerate(insulin)))
        first, last = min(readings) / 1000, max(readings) / 1000
        write_private(dest / "manifest.json", json.dumps({
            "source": "Nightscout read-only: SGV + rapid-insulin record times (no amounts)",
            "downloadedAt": dt.datetime.now(dt.timezone.utc).isoformat(),
            "days": args.days, "readings": len(readings), "firstReading": first, "lastReading": last,
            "insulinRecordsByCategory": kinds, "rapidInsulinTimesSaved": len(insulin)}, indent=2))
        print(f"Done: {len(readings):,} glucose readings and {len(insulin):,} rapid-insulin times saved to {dest}")
        print(f"Insulin records seen by type (amounts not saved): {kinds}")
        return 0
    except Failure as e:
        print(f"\nStopped: {e}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\nCancelled.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
