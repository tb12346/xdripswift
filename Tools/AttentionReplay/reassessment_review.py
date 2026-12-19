"""Private development-only comparison; no fitting, downloads or holdout access."""
import argparse
import hashlib
import json
import os
from pathlib import Path

from context_analysis import analyze
from insulin_context import private_file, write_json


def compare(dataset, insulin, glucose, recorded, original_glucose, original_recorded):
    for revised, original in [(glucose, original_glucose), (recorded, original_recorded)]:
        for name in ["A-shorter-wait", "B-longer-wait", "fixed-baseline"]:
            if revised[name]["rows"] != original[name]["rows"]:
                raise ValueError("Original decision timeline changed")
    result = analyze(dataset, insulin, {"glucose-only": glucose, "recorded-insulin": recorded})
    result["analysisVersion"] = "bounded-reassessment-v1"
    result["limits"][-1] = "C/D change rules only, not numeric thresholds; validation and holdout untouched. No candidate selected."
    result["originalTimelinesPreserved"] = True
    result["iob"] = "Not supplied in these datasets. No IOB was inferred from elapsed time or reconstructed by a replacement calculator."
    result["configurations"] = {name: run["policy"] for name, run in recorded.items()}
    return result


def markdown(result):
    out = "# Private bounded-reassessment comparison\n\nDevelopment only. Hypothetical prompts, not observed alerts or clinical validation. A/B are preserved controls; C/D change rule ordering and context-anchor handling, with the same provisional numeric settings.\n\n"
    out += "| Arm / policy | Prompts | Falling at prompt | Escalations | High windows without related prompt | Higher-band windows without related prompt |\n|---|---:|---:|---:|---:|---:|\n"
    for name, m in result["policyMetrics"].items():
        unmatched = [sum(w["policies"][name]["firstRelatedPromptMinutes"] is None for w in result[b]) for b in ["reference180", "reference250"]]
        out += f"| {name} | {m['prompts']} | {m['fallingAtPrompt']} | {m['escalations']} | {unmatched[0]} | {unmatched[1]} |\n"
    out += "\nUnmatched windows are review flags, not proven misses. Reference bands and matching rules are unchanged from the multi-factor review. Lower prompt counts alone do not select a winner.\n\n"
    out += "## Timing and quiet-window review\n\n"
    for name in result["policyMetrics"]:
        times = [w["policies"][name]["firstRelatedPromptMinutes"] for w in result["reference180"]]
        observed = [t for t in times if t is not None]
        quiet = [w for w in result["reference180"] if w["policies"][name]["firstRelatedPromptMinutes"] is None]
        out += f"- {name}: latest first related prompt {max(observed) if observed else 'unknown'} minutes after high-window start; unmatched window endings: {[w['closedBy'] for w in quiet]}.\n"
    out += "\n## What changed\n\nA first/ceiling automatic attention opportunity can receive one non-renewable confirmation window when a fall is emerging or an insulin event just occurred. The existing improvement-confirmation duration is reused as an observation budget, **not insulin action duration or IOB**. Recovery, explicit reminders, stale-data handling and worsening remain separate. Context entries cannot move the worsening reference away from the episode opening/last prompt.\n\n"
    out += "## IOB\n\n" + result["iob"] + "\n\n"
    out += "## Limits\n\n" + "\n".join("- " + v for v in result["limits"]) + "\n"
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory")
    args = parser.parse_args()
    root = Path(args.directory)
    def read(name): return json.loads(private_file(root / name).read_text())
    result = compare(read("development.json"), read("insulin-context.json"),
                     read("audit-reassessment-glucose.json"), read("audit-reassessment-recorded.json"),
                     read("audit-glucose.json"), read("audit-insulin-recorded.json"))
    source = Path(__file__).resolve().parent
    files = sorted((source / "Sources").rglob("*.swift")) + [source / "context_analysis.py", Path(__file__).resolve()]
    result["sourceSHA256"] = {str(p.relative_to(source)): hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    report = markdown(result)
    write_json(root / "reassessment-review.json", result)
    output = private_file(root / "reassessment-review.md", must_exist=False)
    descriptor = os.open(output, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as f: f.write(report)
    print("Private development reassessment review saved. Original timelines verified; validation and holdout untouched.")


if __name__ == "__main__":
    os.umask(0o077)
    try: main()
    except Exception:
        print("Review failed; private values and exception details withheld.")
        raise SystemExit(1)
