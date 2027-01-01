#!/usr/bin/env python3
"""Day-1 plumbing check for an Attention trial (docs/attention/PROCESS.md section 3).

Usage: python3 -I day1-check.py <pull folder from review-phone.sh> <install time, YYYY-MM-DDTHH:MM local>

Checks only what decides whether the trial can continue:
  A. no Attention Trial crash logs since install
  B. engine coverage (inputs no more than 15 min apart) since install
  C. every insulin entry reached the journal within 15 min of the time it was taken
Prints PASS / WATCH / FAIL per check. Reads local files only and writes nothing.
"""
import datetime as dt
import json
import pathlib
import sys

GAP = 15 * 60


def main():
    pull = pathlib.Path(sys.argv[1])
    since = dt.datetime.fromisoformat(sys.argv[2]).timestamp()
    journal = pull / "Library/Application Support/AttentionShadow/session-v1.json"
    events = json.loads(journal.read_text())["events"]

    # A. crash logs copied by review-phone.sh into crashes/
    crashes = []
    for path in sorted((pull / "crashes").glob("*.ips")):
        try:
            stamp = dt.datetime.strptime(path.stem[-17:], "%Y-%m-%d-%H%M%S").timestamp()
        except ValueError:
            continue
        if stamp >= since:
            crashes.append(path.name)
    print(f"A. App alive: {'PASS' if not crashes else 'FAIL'} ({len(crashes)} crash logs since install)")
    for name in crashes:
        print(f"   {name}")

    # B. coverage since install
    clock, times, arrivals = None, [], []
    for event in events:
        kind, value = next(iter(event.items()))
        if kind == "tick":
            clock = value
        elif kind == "reading":
            clock = value["receivedAt"]
        else:
            if value.get("kind") == "recordedInsulin" and not value.get("retracted") \
                    and value.get("occurredAt", 0) >= since and clock is not None:
                arrivals.append((clock - value["occurredAt"]) / 60)
        if clock is not None and clock >= since:
            times.append(clock)
    times.sort()
    now = max(times) if times else since
    covered = sum(b - a for a, b in zip(times, times[1:]) if b - a <= GAP)
    span = max(now - since, 1)
    share = covered / span
    verdict = "PASS" if share >= 0.9 else "WATCH" if share >= 0.75 else "FAIL"
    last = dt.datetime.fromtimestamp(now).strftime("%a %d %b %H:%M")
    print(f"B. Coverage: {verdict} ({share:.0%} of {span / 3600:.1f} h; last input {last})")

    # C. insulin arrival delay
    if not arrivals:
        print("C. Insulin arrival: NO DATA (no insulin logged since install)")
    else:
        worst = max(arrivals)
        verdict = "PASS" if worst <= 15 else "WATCH" if worst <= 30 else "FAIL"
        print(f"C. Insulin arrival: {verdict} ({len(arrivals)} entries, worst {worst:.0f} min)")


if __name__ == "__main__":
    main()
