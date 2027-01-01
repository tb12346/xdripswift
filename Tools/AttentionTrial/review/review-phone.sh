#!/bin/bash
# Copy the Attention Trial's data off a connected phone and replay it through the frozen C-v1 engine.
# Everything stays in ~/AttentionTrialData (outside any Git checkout, owner-only). Nothing is uploaded.
# Usage: ATTENTION_TRIAL_DEVICE=<UDID> bash Tools/AttentionTrial/review/review-phone.sh
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
: "${ATTENTION_TRIAL_DEVICE:?Set the phone UDID (xcrun devicectl list devices)}"
bundle="${ATTENTION_TRIAL_BUNDLE:-com.JGG6DFVUTW.xdripswift.attentiontrial}"
root="$HOME/AttentionTrialData"
out="$root/pull-$(date +%Y-%m-%d-%H%M)"
case "$out" in "$repo"/*) echo "Refusing to write health data inside the repository" >&2; exit 1 ;; esac
umask 077
mkdir -p "$out"; chmod 700 "$root"
echo "Unlock the phone first: the journal is protected while it is locked."
xcrun devicectl device copy from --device "$ATTENTION_TRIAL_DEVICE" --domain-type appDataContainer \
    --domain-identifier "$bundle" --source / --destination "$out" >/dev/null
db="$out/Documents/xdrip.sqlite"
sqlite3 -csv "$db" "select ZTIMESTAMP+978307200, ZCALCULATEDVALUE from ZBGREADING order by 1" > "$out/readings.csv"
sqlite3 -csv "$db" "select Z_PK, ZDATE+978307200, ZTREATMENTDELETED from ZTREATMENTENTRY where ZTREATMENTTYPE=0 and ZVALUE>0" > "$out/insulin.csv"
/bin/sh "$repo/Tools/AttentionTrial/verify-frozen-engine.sh" >/dev/null
bin="$out/.replay"
# Top-level code must be in a file named main.swift when compiling several files.
src=$(mktemp -d); cp "$repo/Tools/AttentionTrial/review/replay-pull.swift" "$src/main.swift"
xcrun swiftc -O -o "$bin" "$repo"/Packages/AttentionReplay/Sources/AttentionReplayCore/*.swift "$src/main.swift"
rm -rf "$src"
"$bin" "$out" "$out/readings.csv" "$out/insulin.csv" > "$out/replay.txt"
rm -f "$bin"
# The key contains a dot, which plutil reads as a key path, so decode it with plistlib.
python3 -I -c 'import json,plistlib,sys; p=plistlib.load(open(sys.argv[1],"rb")); d=p.get("attentionPromptLog.v1"); open(sys.argv[2],"w").write(json.dumps(json.loads(d),indent=1) if d else "[]")' \
    "$out/Library/Preferences/$bundle.plist" "$out/prompt-log.json" 2>/dev/null || true
# Crash logs for this app only (for the day-1 "app alive" check).
crash_all=$(mktemp -d); mkdir -p "$out/crashes"
xcrun devicectl device copy from --device "$ATTENTION_TRIAL_DEVICE" --domain-type systemCrashLogs \
    --source / --destination "$crash_all" >/dev/null 2>&1 || true
grep -l "\"bundleID\":\"$bundle\"" "$crash_all"/*.ips 2>/dev/null | while read -r f; do cp "$f" "$out/crashes/"; done
rm -rf "$crash_all"
echo "Pulled and replayed into $out (replay.txt, prompt-log.json). Keep it out of Git."
