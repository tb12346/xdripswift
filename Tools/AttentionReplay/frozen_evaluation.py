"""Pre-register C, then evaluate one unseen partition without retuning or app writes."""
import argparse
import datetime as dt
import getpass
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

from context_analysis import analyze
from fetch_history import ImportFailure, make_get, site_url
from insulin_context import contexts, download_insulin, private_file, write_json

ROOT = Path(__file__).resolve().parent
CLI = ROOT / ".build/debug/attention-replay"
FREEZE = ROOT / "frozen-c-v1.json"
CONTROL = "A-shorter-wait"
CANDIDATE = "C-bounded-reassessment"


def fingerprints():
    paths = sorted((ROOT / "Sources").rglob("*.swift")) + [ROOT / n for n in
        ["context_analysis.py", "insulin_context.py", "fetch_history.py", "frozen_evaluation.py", "Package.swift"]]
    return {str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}


def policy():
    return json.loads(subprocess.run([str(CLI), "frozen-policy"], check=True, capture_output=True).stdout)


def freeze():
    record = {"id": "C-v1-unseen-evaluation", "frozenAtUTC": dt.datetime.now(dt.timezone.utc).isoformat(),
              "candidate": policy(), "control": CONTROL, "sourceSHA256": fingerprints(),
              "selectionReason": "Retain the shorter-wait settings while testing bounded reassessment, rather than select the fewest prompts.",
              "gates": ["No newly unmatched sustained higher-band reference window versus A.",
                        "No higher-band first-related-prompt delay beyond the frozen improvement-confirmation duration versus A.",
                        "Falling-at-prompt count no greater than A.",
                        "No newly quiet high-band window censored by gap/end rather than observed below-band exit."],
              "interpretation": "Research regression gates only, not clinical safety qualification or authorization for alerts.",
              "plan": "Carry preceding partitions as causal warm-up; score only the named unseen partition. Strict server availability primary; event-time arm sensitivity only. Freeze before opening validation; run holdout only after validation gates pass. Never retune against either result.",
              "iob": "Unavailable in these datasets; timing-only evaluation, not IOB-aware qualification."}
    with FREEZE.open("x", encoding="utf-8") as f: json.dump(record, f, indent=2, sort_keys=True); f.write("\n")
    print("Candidate and research gates frozen before unseen-partition access. No health data read.")


def verify_freeze(record):
    if record["sourceSHA256"] != fingerprints() or record["candidate"] != policy():
        raise ImportFailure("Frozen code/configuration changed; do not evaluate or silently retune.")


def gate_results(result, budget_minutes):
    prefix = "recorded-insulin/"
    a, c = prefix + CONTROL, prefix + CANDIDATE
    newly_unmatched, delayed, uncertain_quiet = [], [], []
    for w in result["reference250"]:
        before, after = (w["policies"][n]["firstRelatedPromptMinutes"] for n in [a, c])
        if before is not None and after is None: newly_unmatched.append(w["id"])
        if before is not None and after is not None and after - before > budget_minutes:
            delayed.append(w["id"])
    for w in result["reference180"]:
        if (w["policies"][a]["firstRelatedPromptMinutes"] is not None
                and w["policies"][c]["firstRelatedPromptMinutes"] is None and w["closedBy"] != "below-band"):
            uncertain_quiet.append(w["id"])
    falling = result["policyMetrics"][c]["fallingAtPrompt"] <= result["policyMetrics"][a]["fallingAtPrompt"]
    checks = {"noNewUnmatchedHigherBand": not newly_unmatched, "noExcessHigherBandDelay": not delayed,
              "fallingPromptsNotIncreased": falling, "noNewCensoredQuietHighWindow": not uncertain_quiet}
    return {"passed": all(checks.values()), "checks": checks,
            "flaggedWindows": {"newlyUnmatchedHigherBand": newly_unmatched, "excessDelayHigherBand": delayed,
                               "newCensoredQuietHigh": uncertain_quiet}}


def partition_bounds(manifest, partition):
    if manifest.get("status") != "complete": raise ImportFailure("Original import incomplete.")
    index = {"validation": 1, "holdout": 2}[partition]
    bounds = manifest["boundariesEpochSeconds"]
    if len(bounds) != 4 or not all(a < b for a, b in zip(bounds, bounds[1:])):
        raise ImportFailure("Invalid original split.")
    return bounds[index], bounds[index + 1]


def read(root, name):
    return json.loads(private_file(root / name).read_text())


def render(result):
    out = f"# Private frozen C-v1 — {result['partition']}\n\nResearch regression gates: **{'PASS' if result['gates']['passed'] else 'REVIEW REQUIRED'}**. This is not clinical validation or permission to deliver alerts.\n\n"
    out += "| Arm / policy | Prompts | Falling at prompt | Escalations |\n|---|---:|---:|---:|\n"
    for name, m in result["analysis"]["policyMetrics"].items():
        out += f"| {name} | {m['prompts']} | {m['fallingAtPrompt']} | {m['escalations']} |\n"
    out += "\n## Pre-registered checks\n\n"
    for name, passed in result["gates"]["checks"].items(): out += f"- {name}: {'pass' if passed else 'review required'}\n"
    out += "\n## Interpretation\n\nThe prior partitions warm the same deterministic engine; only this partition is scored. Server-current-version availability is the primary arm; event-time availability is an optimistic sensitivity arm. Existing hypothetical prompts from up to 30 minutes before the boundary remain eligible for reference-window matching but are not counted as new partition prompts. Windows touching a partition edge can be truncated. Missing IOB/food/exercise stay unknown. No dose adequacy, causal benefit or measured Zukka comparison is established.\n\n"
    out += "These gates were frozen before seeing validation. Code/configuration fingerprints are verified for every run. A failure is retained, not tuned away. Full timings, gaps and review windows are in the sibling private JSON.\n"
    return out


def evaluate(root, partition, site):
    frozen = json.loads(FREEZE.read_text()); verify_freeze(frozen)
    root = private_file(root / "manifest.json").parent
    if partition == "holdout" and not read(root, "validation-frozen-evaluation.json")["gates"]["passed"]:
        raise ImportFailure("Validation gates did not pass; holdout remains unopened.")
    # Reserve a run before any unseen access; accidental reruns cannot replace prior findings.
    write_json(root / (partition + "-frozen-attempt.json"), {"status": "started", "freeze": frozen["id"]})
    start, end = partition_bounds(read(root, "manifest.json"), partition)
    if not sys.stdin.isatty(): raise ImportFailure("Hidden interactive token entry required.")
    token = getpass.getpass("Read-only token: ").strip()
    new_events = download_insulin(site_url(site), token, start, end, make_get())
    del token
    # No dose amounts retained. Reuse the same type/availability normalization as development.
    for e in new_events: e["id"] = partition + "-" + e["id"]
    write_json(root / (partition + "-insulin-context.json"), {"events": new_events})
    readings = read(root, "development.json")["readings"]
    events = read(root, "insulin-context.json")["events"]
    if partition == "holdout":
        readings += read(root, "validation.json")["readings"]
        events += read(root, "validation-insulin-context.json")["events"]
    target = read(root, partition + ".json")
    if not target["readings"] or any(not start <= r["observedAt"] < end for r in target["readings"]):
        raise ImportFailure("Partition contains out-of-window readings.")
    readings += target["readings"]; events += new_events
    audits = {}
    for arm, optimistic in [("recorded-insulin", False), ("event-time-sensitivity", True)]:
        dataset = {"schemaVersion": 1, "readings": readings, "contexts": contexts(events, end, optimistic)}
        input_path = root / (partition + "-frozen-" + arm + "-input.json")
        audit_path = root / (partition + "-frozen-" + arm + "-audit.json")
        write_json(input_path, dataset)
        subprocess.run([str(CLI), "audit-reassessment", str(input_path), str(audit_path)], check=True, capture_output=True)
        audit = read(root, audit_path.name)
        audits[arm] = {n: dict(audit[n], rows=[r for r in audit[n]["rows"] if start <= r["at"] < end]) for n in [CONTROL, CANDIDATE]}
    result = analyze(target, {"events": events}, audits)
    # Include pre-boundary prompts only for reference matching, never interruption counts.
    for arm in audits:
        full = read(root, partition + "-frozen-" + arm + "-audit.json")
        for band in ["reference180", "reference250"]:
            for w in result[band]:
                for name in [CONTROL, CANDIDATE]:
                    pp = [r for r in full[name]["rows"] if r["decision"] in ("notify", "escalate")
                          and w["start"] - 1800 <= r["at"] <= w["end"]]
                    w["policies"][arm + "/" + name] = {"promptsWithin": sum(r["at"] >= w["start"] for r in pp),
                        "promptInPrior30m": any(r["at"] < w["start"] for r in pp),
                        "firstRelatedPromptMinutes": (pp[0]["at"] - w["start"]) / 60 if pp else None}
    result["limits"][-1] = "Frozen C-v1 evaluation; no retuning. Preceding partitions used as warm-up only."
    # Insulin counts above include warm-up: expose scored-window count separately.
    result["data"]["partitionInsulinRecords"] = len(new_events)
    result["data"]["insulinCountScope"] = "Includes prior-partition warm-up records; partitionInsulinRecords is the scored-window count."
    result.pop("bolusAssociations", None)  # Do not mix warm-up and scored-window outcomes.
    record = {"partition": partition, "freeze": frozen, "analysis": result,
              "gates": gate_results(result, frozen["candidate"]["improvementDuration"] / 60)}
    write_json(root / (partition + "-frozen-evaluation.json"), record)
    output = private_file(root / (partition + "-frozen-evaluation.md"), must_exist=False)
    with os.fdopen(os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as f: f.write(render(record))
    print("Frozen unseen-partition evaluation complete; private report saved. No data printed or alerts enabled.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["freeze", "validation", "holdout"])
    parser.add_argument("--directory", type=Path)
    parser.add_argument("--site")
    args = parser.parse_args()
    if args.action == "freeze": freeze()
    else: evaluate(args.directory, args.action, args.site)


if __name__ == "__main__":
    os.umask(0o077)
    try: main()
    except Exception:
        print("Frozen evaluation stopped; private details withheld. Existing outputs preserved.", file=sys.stderr)
        raise SystemExit(1)
