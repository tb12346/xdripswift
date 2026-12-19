"""Private descriptive multi-factor audit. No policy fitting, dose model or clinical labels."""
import argparse
import bisect
import datetime as dt
import json
import os
from collections import Counter
from pathlib import Path
from zoneinfo import ZoneInfo

from insulin_context import private_file, write_json

GAP = 12 * 60
HORIZON = 60 * 60
CHANGE = 30  # mg/dL, descriptive review bucket, not a clinical threshold.


def reference_windows(readings, threshold, duration=15 * 60):
    """Retrospective, candidate-independent consecutive above-band observations.

    No interpolation across gaps, no bridging below-band observations. End of
    file/gap is censored, not inferred recovery. Used ONLY for evaluation.
    """
    windows, active = [], []
    def close(reason):
        if active and active[-1]["observedAt"] - active[0]["observedAt"] >= duration:
            windows.append({"start": active[0]["observedAt"], "end": active[-1]["observedAt"],
                            "peak": max(r["glucose"] for r in active), "closedBy": reason})
        active.clear()
    previous = None
    for r in readings:
        if previous is not None and r["observedAt"] - previous > GAP:
            close("gap")
        if r["glucose"] >= threshold:
            active.append(r)
        else:
            close("below-band")
        previous = r["observedAt"]
    close("end-of-data")
    return windows


class Trace:
    def __init__(self, readings):
        self.rows = sorted(readings, key=lambda r: r["observedAt"])
        self.times = [r["observedAt"] for r in self.rows]

    def before(self, at):
        i = bisect.bisect_right(self.times, at) - 1
        return self.rows[i] if i >= 0 and at - self.times[i] <= GAP else None

    def subsequent_change(self, at):
        first = self.before(at)
        target = bisect.bisect_left(self.times, at + HORIZON)
        if first is None or target >= len(self.rows) or self.times[target] - (at + HORIZON) > GAP:
            return None
        start = bisect.bisect_right(self.times, first["observedAt"]) - 1
        if any(self.times[i] - self.times[i - 1] > GAP for i in range(start + 1, target + 1)):
            return None
        return self.rows[target]["glucose"] - first["glucose"]


def recent_insulin(events, at, use_event_time=False):
    known = [e for e in events if e["category"] == "bolus" and e["occurredAt"] <= at
             and (use_event_time or (e["availableAt"] is not None and e["availableAt"] <= at))]
    return max(known, key=lambda e: e["occurredAt"], default=None)


def prompts(run):
    return [r for r in run["rows"] if r["decision"] in ("notify", "escalate")]


def outcome_bucket(delta):
    if delta is None: return "unobserved-or-gapped"
    if delta <= -CHANGE: return "lower-by-at-least-30"
    if delta >= CHANGE: return "higher-by-at-least-30"
    return "between-minus30-and-plus30"


def prompt_metrics(run, trace, events, slopes, optimistic=False):
    pp = prompts(run)
    insulin_buckets = Counter()
    for p in pp:
        e = recent_insulin(events, p["at"], use_event_time=optimistic)
        age = (p["at"] - e["occurredAt"]) / 60 if e else None
        bucket = "unknown-or-record-older-than-120m" if age is None or age > 120 else (
            "0-30m-after-known-bolus" if age <= 30 else "30-60m-after-known-bolus" if age <= 60 else "60-120m-after-known-bolus")
        insulin_buckets[bucket] += 1
    night = sum(0 <= dt.datetime.fromtimestamp(p["at"], ZoneInfo("Europe/London")).hour < 6 for p in pp)
    ids = Counter(p.get("episode") for p in pp)
    return {"prompts": len(pp), "repeatsWithinCandidateEpisodes": sum(max(0, c - 1) for c in ids.values()),
            "escalations": sum(p["decision"] == "escalate" for p in pp),
            "clockNight00to06": night,
            "fallingAtPrompt": sum(slopes.get(p["at"], 0) <= -.5 for p in pp),
            "insulinTiming": dict(insulin_buckets),
            "nextHourObservedChange": dict(Counter(outcome_bucket(trace.subsequent_change(p["at"])) for p in pp)),
            "repeatReasonCounts": dict(Counter(p["reason"].split(";")[0] for p in pp))}


def window_comparison(windows, runs, events):
    results = []
    for index, w in enumerate(windows, 1):
        row = dict(w, id=index, durationMinutes=(w["end"] - w["start"]) / 60)
        row["recentKnownBolusAtStart"] = recent_insulin(events, w["start"]) is not None and (
            w["start"] - recent_insulin(events, w["start"])["occurredAt"] <= 120 * 60)
        row["bolusRecordsWithinWindow"] = sum(w["start"] <= e["occurredAt"] <= w["end"] and e["category"] == "bolus" for e in events)
        row["policies"] = {}
        for name, run in runs.items():
            matched = [p for p in prompts(run) if w["start"] - 30 * 60 <= p["at"] <= w["end"]]
            inside = [p for p in matched if p["at"] >= w["start"]]
            row["policies"][name] = {
                "promptsWithin": len(inside),
                "promptInPrior30m": any(p["at"] < w["start"] for p in matched),
                "firstRelatedPromptMinutes": (matched[0]["at"] - w["start"]) / 60 if matched else None,
            }
        results.append(row)
    return results


def analyze(dataset, insulin, audits):
    trace = Trace(dataset["readings"])
    events = insulin["events"]
    runs = {}
    metrics = {}
    for arm, audit in audits.items():
        slopes = {r["at"]: r["slopePerMinute"] for r in audit["A-shorter-wait"]["rows"] if r.get("slopePerMinute") is not None}
        for name, run in audit.items():
            if name == "fixed-baseline" and arm != "glucose-only": continue
            label = name if name == "fixed-baseline" else arm + "/" + name
            runs[label] = run
            metrics[label] = prompt_metrics(run, trace, events, slopes, optimistic=arm == "event-time-sensitivity")
    intervals = [b - a for a, b in zip(trace.times, trace.times[1:])]
    boluses = [e for e in events if e["category"] == "bolus"]
    return {"analysisVersion": 1,
            "definitions": {"referenceBandsMGDL": [180, 250], "minimumReferenceMinutes": 15,
                            "gapMinutes": 12, "priorPromptLookbackMinutes": 30,
                            "postEventObservationMinutes": 60, "changeBucketMGDL": 30,
                            "clockNight": "00:00-06:00 Europe/London, not inferred sleep"},
            "data": {"readings": len(trace.rows), "insulinRecords": len(events), "bolusRecords": len(boluses),
                     "knownAvailability": sum(e["availableAt"] is not None for e in events),
                     "unknownAvailability": sum(e["availableAt"] is None for e in events),
                     "observedHours": sum(i for i in intervals if i <= GAP) / 3600,
                     "gaps": sum(i > GAP for i in intervals), "longestGapMinutes": max(intervals, default=0) / 60},
            "policyMetrics": metrics,
            "reference180": window_comparison(reference_windows(trace.rows, 180), runs, events),
            "reference250": window_comparison(reference_windows(trace.rows, 250), runs, events),
            "bolusAssociations": {"nextHourObservedChange": dict(Counter(outcome_bucket(trace.subsequent_change(e["occurredAt"])) for e in boluses)),
                                  "glucoseAtOrAbove180BeforeRecord": sum((trace.before(e["occurredAt"]) or {}).get("glucose", 0) >= 180 for e in boluses)},
            "limits": ["No insulin amount, type-specific activity model or validated IOB; timing is not physiology.",
                       "Missing food/exercise and unlogged insulin unknown. No meal or exercise inference.",
                       "Future observed trajectories describe association, not causal effect or benefit of a hypothetical prompt.",
                       "Reference windows are retrospective review aids, not clinical ground truth or sensitivity estimates.",
                       "Candidate configurations unchanged; validation and holdout untouched."]}


def markdown(result):
    out = "# Private multi-factor development review\n\nGlucose + recorded bolus timing + trajectory/recovery + data gaps + repetition + time of day. No selected policy, insulin dosing, clinical validation, or live alert changes.\n\n"
    out += "## Evidence and uncertainty\n\n"
    d = result["data"]
    out += f"{d['readings']} glucose readings, {d['insulinRecords']} positive insulin records ({d['bolusRecords']} classified as bolus); {d['observedHours']:.1f} observed hours, {d['gaps']} gaps beyond 12 minutes.\n\n"
    out += "The strict-context replay makes each current insulin record available no earlier than its occurrence, server creation and latest modification. This is a conservative server-availability proxy, not actual app receipt. The event-time sensitivity assumes immediate availability and is explicitly optimistic. No context/policy constants were fitted to these results.\n\n"
    out += "## Policy comparison\n\n| Arm / policy | Prompts | Repeats | Escalations | 00–06 local | Falling at prompt | Within 60m of known bolus |\n|---|---:|---:|---:|---:|---:|---:|\n"
    for name, m in result["policyMetrics"].items():
        within60 = m["insulinTiming"].get("0-30m-after-known-bolus", 0) + m["insulinTiming"].get("30-60m-after-known-bolus", 0)
        out += f"| {name} | {m['prompts']} | {m['repeatsWithinCandidateEpisodes']} | {m['escalations']} | {m['clockNight00to06']} | {m['fallingAtPrompt']} | {within60} |\n"
    out += "\nBaseline is a simple fixed threshold/hourly snooze, not measured Zukka. Repeats use each candidate's episode model; the independent windows below avoid using that model to define the review denominator. Falling means the existing engine's observed slope was at or below −0.5 mg/dL/min, not established recovery. Clock night is not inferred sleep.\n\n"
    out += "## Candidate-independent timing review\n\nReference windows are consecutive observations at/above 180 or 250 mg/dL for at least 15 minutes, broken by below-band values or gaps over 12 minutes. These are explicitly provisional reporting definitions, not clinical alarm targets. A related prompt can be within the window or up to 30 minutes before it. An unmatched window is a review flag, **not a proven missed clinical alert**.\n\n"
    for band in [180, 250]:
        windows = result["reference" + str(band)]
        out += f"### Reference band {band}: {len(windows)} windows\n\n| Arm / policy | Windows with no related prompt | Latest first related prompt (minutes after window start) |\n|---|---:|---:|\n"
        for name in result["policyMetrics"]:
            times = [w["policies"][name]["firstRelatedPromptMinutes"] for w in windows]
            observed = [t for t in times if t is not None]
            latest = f"{max(observed):.1f}" if observed else "—"
            out += f"| {name} | {sum(t is None for t in times)} | {latest} |\n"
        out += "\n"
    out += "## Recorded insulin and subsequent trajectory\n\n"
    out += "These descriptive changes compare the last fresh reading at/before the event with the first reading at/after 60 minutes. Gapped/incomplete follow-up is unknown. They do not establish insulin effectiveness, dose adequacy, meal cause, or what would happen after a different alert. Overlapping events are not independent experiments.\n\n"
    for k, v in result["bolusAssociations"]["nextHourObservedChange"].items(): out += f"- {k}: {v}\n"
    out += "\n## Representative windows for review\n\nLongest five high-band windows (ranked by duration, not cherry-picked for policy benefit). Exact full results are in the sibling JSON.\n\n| Window | Duration min | Peak mg/dL | Recent known bolus at start | Bolus records during | Strict A first prompt min | Strict B first prompt min |\n|---|---:|---:|---|---:|---:|---:|\n"
    for w in sorted(result["reference180"], key=lambda w: w["durationMinutes"], reverse=True)[:5]:
        def delay(name):
            t = w["policies"]["recorded-insulin/" + name]["firstRelatedPromptMinutes"]
            return "none" if t is None else f"{t:.1f}"
        out += f"| {w['id']} | {w['durationMinutes']:.1f} | {w['peak']:.0f} | {w['recentKnownBolusAtStart']} | {w['bolusRecordsWithinWindow']} | {delay('A-shorter-wait')} | {delay('B-longer-wait')} |\n"
    out += "\n## Limits\n\n" + "\n".join("- " + x for x in result["limits"]) + "\n"
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory")
    args = parser.parse_args()
    root = Path(args.directory)
    def read(name): return json.loads(private_file(root / name).read_text())
    result = analyze(read("development.json"), read("insulin-context.json"), {
        "glucose-only": read("audit-glucose.json"), "recorded-insulin": read("audit-insulin-recorded.json"),
        "event-time-sensitivity": read("audit-insulin-event-time.json")})
    write_json(root / "multi-factor-review.json", result)
    output = private_file(root / "multi-factor-review.md", must_exist=False)
    descriptor = os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as f: f.write(markdown(result))
    print("Private multi-factor review generated. No raw health values printed; no validation or holdout accessed.")


if __name__ == "__main__":
    os.umask(0o077)
    try: main()
    except Exception:
        print("Analysis failed; raw input and exception details withheld. Check private paths and audit files.")
        raise SystemExit(1)
