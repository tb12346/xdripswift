# Offline Attention replay

Research tool, **not a live alert policy**. This package has no app dependency,
notification, treatment-write, dose calculation, CGM connection or upload API.
It is intentionally not linked into either xDrip app target yet.

The pure Swift `AttentionReplayCore` library accepts a supplied event time. The
CLI and a separate read-only importer handle files/network. Future V7 adapters
should call this same library after review, not reimplement the algorithm in
views. Existing prototype reducers stay inert; this tool does not claim they
already run the new interpretation logic.

## Run and test

From this directory, on this Mac:

```sh
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift test
python3 -m unittest -v test_fetch_history.py test_cli.py test_insulin_context.py test_context_analysis.py
.build/debug/attention-replay synthetic ../../docs/product/replay-results/synthetic-comparison.md
```

Specifying Xcode avoids the currently mismatched Command Line Tools SDK/compiler.
No Simulator is needed. There are no external package dependencies.

## Private Nightscout history — no CSV

Double-click `Import Nightscout.command`. Enter the direct HTTPS Nightscout site
and a dedicated readable token in the local Terminal window. Token entry is
hidden. The import can take a little time; completion is explicitly printed.
It downloads up to 14 days of sensor glucose and runs only the development
comparison. It never asks for API-secret/admin access. It cannot access the
saved iOS Simulator Keychain credential and does not try to extract it.

The importer identifies itself as `AttentionReplay/0.1`, rather than using
Python's default client identity. A hosted-site compatibility check reproduced
HTTP 403 with the default and HTTP 200 with the explicit importer identity on
the public version endpoint. This does not validate a token or a glucose download.
TLS verification and redirect refusal remain enabled. Request errors distinguish
authentication/download stages and HTTP, TLS, DNS, timeout and response-format
failures, without printing URLs, server bodies or exception reasons.

Each attempt writes a restricted, Git-ignored `*.status.json` next to its intended
import folder. This contains only a completion/failure state and a sanitised
message; no address, token, glucose or response content. `download_complete`
does not mean the subsequent comparison completed: check its report separately.
On failure the launcher explicitly says it did not finish and waits for Return,
instead of closing immediately into the shell's unrelated session-save messages.

The script creates a new folder under the checkout's existing Git-ignored
`PrivateHealthData/`. It stores only timestamps/glucose, empty (unknown) context,
and a private manifest, using restricted file permissions. URL, token, JWT,
raw API responses, device IDs, treatment quantities and free text are not saved.
No treatments, profiles, food or exercise are requested or uploaded. All
private derived reports belong in that same ignored folder, never in docs.

The requested time window is split chronologically, before examining glucose:
60% development, 20% validation, 20% untouched holdout. This is an engineering
evaluation design choice, not a claim that 14 days is representative. Empty or
sparse partitions must be reported as insufficient evidence. Windows start
with a cold engine; boundary-straddling episodes need review before interpreting
partition metrics. Holdout is a process boundary, not an encryption boundary.

The importer authenticates using the upstream token-exchange endpoint and then
uses bearer authentication for bounded, paginated SGV requests. It refuses
redirects; does not log credential-bearing URLs; does not use a cache, cookies,
system proxies or analytics; and rejects invalid/conflicting/out-of-window data.
The upstream token exchange places a token in an HTTPS request path: the
Nightscout host/reverse proxy may log it. Do not use a broad-access token.
The hosted API was observed to keep only the last operator when two date
conditions target the same field. The importer therefore sends one lower date
bound, pages in ascending order and applies its frozen upper bound locally.
Readings before the requested start still fail the import; readings at/after
the frozen end are excluded, not retained. Pagination continues until an empty
page or the frozen end is reached (not just a short page). Repeated or
unsorted pages fail rather than silently claiming a complete download. The API
is not a transaction snapshot; concurrent historical edits can still affect
offset pagination. A complete authenticated import and development replay have
now succeeded against the user's host. Their data and results remain private.

Reference protocol: [Nightscout API v3 tutorial](https://github.com/nightscout/cgm-remote-monitor/blob/master/lib/api3/doc/tutorial.md)
and [search/filter/pagination specification](https://github.com/nightscout/cgm-remote-monitor/blob/master/lib/api3/swagger.yaml).

Historical sensor receipt times are unknown: the importer explicitly assumes
`receivedAt = observedAt` and records that limitation. It cannot retrospectively
reproduce connectivity delays, actual past alerts or unlogged user actions.

For an existing private normalized file:

```sh
.build/debug/attention-replay history ../../PrivateHealthData/run/development.json ../../PrivateHealthData/run/development-report.md
```

Reports refuse to overwrite an existing output, or write historical results
outside a private folder. An import without `manifest.json` is incomplete; do
not analyze its partial files. No automatic deletion/retention schedule exists;
private inputs and reports remain on this Mac until explicitly removed.

## Interpretation

### Explicitly authorized insulin enrichment

The separate `insulin_context.py` entry point enriches an existing development
partition with positive recorded bolus timing; the default glucose importer
does not start requesting treatments implicitly. It retains no dose quantities,
source identifiers or free text. `attention-replay audit` writes exact Swift
engine evaluations into private JSON. `context_analysis.py` uses those audit
files for multi-factor comparisons without changing the policy or opening
validation/holdout. See `docs/product/07-insulin-aware-development-review.md`
for timestamp provenance, type separation and retrospective-metric limitations.

Example (all inputs/outputs remain private; token is prompted without echo):

```sh
python3 insulin_context.py --manifest ../../PrivateHealthData/run/manifest.json --site https://your-nightscout-site
.build/debug/attention-replay audit ../../PrivateHealthData/run/development.json ../../PrivateHealthData/run/audit-glucose.json
.build/debug/attention-replay audit ../../PrivateHealthData/run/development-insulin-recorded.json ../../PrivateHealthData/run/audit-insulin-recorded.json
.build/debug/attention-replay audit ../../PrivateHealthData/run/development-insulin-event-time-sensitivity.json ../../PrivateHealthData/run/audit-insulin-event-time.json
python3 context_analysis.py ../../PrivateHealthData/run
```

See `docs/product/06-offline-attention-replay.md` for the behavioral contract,
known limits, the first discovered mismatch, and the next work. All candidate
values appear in each report. Synthetic fixtures test authored expectations;
they do not select a clinical policy or demonstrate improved glucose outcomes.
# Bounded reassessment update (2026-10-04)

`attention-replay audit-reassessment PrivateHealthData/input.json PrivateHealthData/output.json`
compares preserved A/B controls with C/D rule revisions. C/D reuse A/B numeric
values, adding bounded automatic reassessment and stable worsening references.
`reassessment_review.py <private-import-directory>` compares development audits,
verifies the original timelines, and saves private metrics/configuration/source
fingerprints. Existing files are never overwritten. No holdout is opened.

IOB is not calculated here. App integration must reuse released xDrip's
`TherapyMetricsManager`; see
[`08-bounded-reassessment-and-iob-reuse.md`](../../docs/product/08-bounded-reassessment-and-iob-reuse.md).
