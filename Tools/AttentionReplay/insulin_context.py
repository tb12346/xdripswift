"""Explicit insulin-timing enrichment for an existing PRIVATE development partition.

No dose/IOB calculation. Quantities are inspected only to establish a positive
recorded-insulin event, then discarded. No notes, profiles or device status.
"""
import argparse
import datetime as dt
import getpass
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import urllib.parse

from fetch_history import ImportFailure, make_get, site_url


def private_file(path, must_exist=True):
    path = Path(path).resolve()
    if "PrivateHealthData" not in path.parts or (must_exist and not path.is_file()):
        raise ImportFailure("Expected a private local file.")
    ignored = subprocess.run(["git", "-C", str(path.parent), "check-ignore", "-q", str(path)], capture_output=True)
    if ignored.returncode != 0:
        raise ImportFailure("Private data must be Git-ignored, not tracked.")
    return path


def write_json(path, data):
    path = private_file(path, must_exist=False)
    descriptor = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
        json.dump(data, handle, allow_nan=False, separators=(",", ":"))


def timestamp(value):
    if isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value):
        return value / 1000
    if isinstance(value, str):
        try:
            date = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
            if date.tzinfo is not None:
                return date.timestamp()
        except ValueError:
            pass
    raise ImportFailure("Invalid or timezone-ambiguous treatment timestamp.")


def normalize(row):
    occurred = timestamp(row.get("created_at", row.get("date")))
    if "created_at" in row and "date" in row and abs(timestamp(row["date"]) - occurred) > 1:
        raise ImportFailure("Conflicting treatment timestamps; no partial enrichment accepted.")
    insulin = row.get("insulin")
    if isinstance(insulin, bool) or not isinstance(insulin, (int, float)) or not math.isfinite(insulin) or insulin <= 0:
        raise ImportFailure("Invalid recorded-insulin event; quantities are not inferred.")
    kind = str(row.get("eventType", "")).strip().lower()
    if kind in {"bolus", "correction bolus", "meal bolus", "snack bolus"}:
        category = "bolus"
    elif kind in {"long acting insulin", "long-acting insulin", "basal insulin"}:
        category = "longActing"
    else:
        category = "ambiguousOrExtended"
    created = timestamp(row["srvCreated"]) if row.get("srvCreated") is not None else None
    modified = timestamp(row["srvModified"]) if row.get("srvModified") is not None else None
    if created is not None and modified is not None and modified < created:
        raise ImportFailure("Conflicting server availability timestamps.")
    # Current snapshot, not full edit history: don't backdate the current version.
    available = max(occurred, created or occurred, modified or occurred) if created is not None else None
    return {"occurredAt": occurred, "availableAt": available, "category": category,
            "availability": "server-current-version" if available is not None else "unknown",
            "modifiedAfterCreation": created is not None and modified is not None and modified > created + 1}


def download_insulin(base, token, start, end, get):
    base = site_url(base)
    auth = get(base + "/api/v2/authorization/request/" + urllib.parse.quote(token, safe=""))
    if not isinstance(auth, dict) or not isinstance(auth.get("token"), str):
        raise ImportFailure("Insulin-context authentication failed.")
    lower = dt.datetime.fromtimestamp(start, dt.timezone.utc).isoformat()
    rows, seen, offset, previous = [], {}, 0, None
    for _ in range(100):
        query = urllib.parse.urlencode({
            "created_at$gte": lower, "insulin$gt": 0, "sort": "created_at", "limit": 1000,
            "skip": offset, "fields": "date,created_at,srvCreated,srvModified,eventType,insulin,identifier,isValid"
        })
        response = get(base + "/api/v3/treatments?" + query, auth["token"])
        if not isinstance(response, dict) or not isinstance(response.get("result"), list):
            raise ImportFailure("Unexpected treatment response format.")
        page = response["result"]
        if not page:
            return rows
        reached_end = False
        new_ids = 0
        for raw in page:
            if not isinstance(raw, dict):
                raise ImportFailure("Malformed treatment record.")
            occurred = timestamp(raw.get("created_at", raw.get("date")))
            if occurred < start or (previous is not None and occurred < previous):
                raise ImportFailure("Treatment date filter or ascending pagination was not honoured.")
            previous = occurred
            if occurred >= end:
                reached_end = True
                continue
            if raw.get("isValid") is False:
                continue
            identifier = raw.get("identifier")
            if not isinstance(identifier, str) or not identifier:
                raise ImportFailure("Treatment identity missing; cannot safely distinguish repeated records.")
            record = normalize(raw)
            fingerprint = (dict(record), raw["insulin"])
            if identifier in seen:
                if seen[identifier] != fingerprint:
                    raise ImportFailure("Conflicting treatment versions during pagination.")
                continue
            seen[identifier] = fingerprint  # Source ID and amount stay in memory only.
            new_ids += 1
            record["id"] = "insulin-%04d" % (len(rows) + 1)
            rows.append(record)
        if reached_end:
            return rows
        if new_ids == 0:
            raise ImportFailure("Treatment paging made no progress; completeness unverified.")
        offset += len(page)
    raise ImportFailure("Treatment pagination exceeded the bounded request limit.")


def contexts(events, end, optimistic=False):
    result = []
    for e in events:
        if e["category"] != "bolus":
            continue  # Never treat long-acting/unknown/extended records as rapid bolus context.
        recorded = e["occurredAt"] if optimistic else e["availableAt"]
        if recorded is None or recorded >= end:
            continue
        result.append({"id": e["id"], "kind": "recordedInsulin", "occurredAt": e["occurredAt"],
                       "recordedAt": recorded, "retracted": False})
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--manifest", required=True)
    p.add_argument("--site", required=True)  # No credentials allowed in this address.
    args = p.parse_args()
    manifest_path = private_file(args.manifest)
    manifest = json.loads(manifest_path.read_text())
    if manifest.get("status") != "complete":
        raise ImportFailure("A complete original import is required.")
    start, end = manifest["boundariesEpochSeconds"][:2]
    if not 0 < end - start <= 14 * 86400:
        raise ImportFailure("Invalid development window.")
    base = site_url(args.site)
    if not sys.stdin.isatty():
        raise ImportFailure("Use hidden interactive token entry.")
    token = getpass.getpass("Read-only token: ").strip()
    events = download_insulin(base, token, start, end, make_get())
    del token
    dataset = json.loads(private_file(manifest_path.parent / "development.json").read_text())
    causal = contexts(events, end)
    optimistic = contexts(events, end, optimistic=True)
    source = {"status": "complete", "scope": "existing development partition only",
              "events": events, "recordedContexts": len(causal), "eventTimeContexts": len(optimistic),
              "availabilityLimit": "Server current-version time is a conservative proxy, not actual app receipt. Edit history unavailable.",
              "amounts": "Positive amount establishes event existence only; quantities not retained or modeled.",
              "foodExercise": "Unknown, not inferred"}
    write_json(manifest_path.parent / "insulin-context.json", source)
    for suffix, records in [("recorded", causal), ("event-time-sensitivity", optimistic)]:
        enriched = dict(dataset, contexts=records)
        write_json(manifest_path.parent / ("development-insulin-" + suffix + ".json"), enriched)
    print("Private insulin timing enrichment complete. Quantities/credentials not saved. Validation and holdout untouched.")


if __name__ == "__main__":
    os.umask(0o077)
    try:
        main()
    except ImportFailure as e:
        print(str(e), file=sys.stderr)
        sys.exit(1)
    except Exception:
        print("Insulin enrichment failed; no raw exception, credential or health values printed.", file=sys.stderr)
        sys.exit(1)
