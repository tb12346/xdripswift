# Offline Attention replay: implementation and evidence

**Status: 2026-10-03 — standalone synthetic comparison and first private
historical development comparison completed. Validation and holdout remain
untouched; no live policy selected.**

**2026-10-04 scope extension:** the user authorized insulin records and a broader
development review. See [insulin-aware multi-factor review](07-insulin-aware-development-review.md).
Glucose-only results below remain a baseline, not the final assessment.

## Product decision

The next learning milestone is interpreting time-ordered glucose/context and
comparing hypothetical attention decisions **outside the iPhone Simulator**.
The user explicitly requested this change of approach. A CSV, simulator debug
screen or repeated manual policy entry is not a prerequisite for analysis.
Historical inputs and derived reports may now be retained locally for this
explicit research workflow, under Git-ignored `PrivateHealthData/`.

This updates the workflow gates in `04-provisional-shadow-policy-selection.md`
and supplements (does not change) the existing in-app preview described in
`05-local-historical-replay-import-contract.md`. It does not weaken safety gates
for live Attention alerts. Zukka remains the independent safety app; running
two apps is not evidence that experimental alerts are clinically validated.

## What was built

`Tools/AttentionReplay` is a dependency-free Swift package with:

- a reusable, pure event-driven engine with an injected clock;
- actual numeric synthetic trajectories, not manually supplied outcome flags;
- two explicitly provisional candidate configurations and a fixed-threshold /
  one-hour-snooze comparator (not an emulation of Zukka);
- explainable hypothetical prompt and state histories, prompt/repeat counts,
  first-prompt timing, silent closures, observed exposure and gap counts;
- regression tests for causal timing, cadence, gaps, unknown context, duplicate
  and conflicting observations, reminders, correction/undo and episode linkage;
- a separate read-only Nightscout downloader with mocked transport tests, and
  a local hidden-token launcher that can import without the Simulator or CSV.

The package lives on the requested `research/v7-readiness` branch. It changes
neither app target, the V7 Review UI, nor existing uncommitted logging/UI work.
The remote research branch was checked read-only and matched the local base
`a10b27e9c86559340956d7a8de78b3a6435199a8` before this work.

## Behavioral test contract

The starting problems come from `PRODUCT_SPEC.md` and the locked
`02-attention-episode-engine.md`, particularly first attention, user actions,
re-alerting, resolving and resolution. These are product expectations, not
clinical labels inferred from data.

| Problem / context | Required behavior exercised |
|---|---|
| Same high reading, same unresolved situation | Preserve episode identity, reduce repeated nags, retain a maximum quiet interval |
| Worsening while snoozed/acknowledged | Fresh, sustained material change can override patience before the fixed snooze ends |
| Insulin recorded and glucose recovers | Allow bounded patience; quiet recovery; no claim of treatment adequacy or causation |
| Ate, then a rise that settles | Ate alone never prompts; ordinary developing meal rise gets patience |
| Active Exercise | No invented automatic end; bounded patience, material-worsening override |
| No insulin/food/exercise records | Unknown actions, not evidence that nothing happened |
| A single spike | No new prompt or re-alert based on one anomalous sample |
| Falling but still high | Resolving can be quiet without falsely closing |
| Gap while recovering | Break continuity and require new evidence, never resolve across the gap |
| Backdated record / undo | Apply at recorded time, re-evaluate now, never rewrite earlier decisions |
| Recovery from an observed low | Derive context without demanding another user tap |
| Explicit reminder with weak improvement | Reminder remains due unless recovery is convincingly persistent |
| Strong recovery / resolution | Cancel pending reminder quietly |
| Immediate reversal after resolution | Reopen/link the recent episode |

## State model and ordering

Episode state and attention decision are independent:

- **Active:** an unresolved situation is being tracked, possibly quietly.
- **Resolving:** sustained falling evidence; high glucose can remain unresolved.
- **Resolved:** sustained acceptable position and non-rising trajectory.
- **Quiet / Notify / Escalate / Resolve:** hypothetical action on this evaluation,
  always accompanied by a reason. There is no notification-sending implementation.

Readings have `observedAt` and `receivedAt`. Context has stable ID, `occurredAt`,
`recordedAt`, optional exercise end/reminder time, and retraction state. Events
are replayed by availability time. At a tied timestamp, context precedes glucose,
then a timer evaluation. A correction only becomes visible at its recorded
time. Repeated identical observations are counted/deduplicated; contradictory
same-time observations or context revisions reject the batch. Late readings
cannot rewind the current observation. Gaps break evidence streaks without
pretending the unresolved episode disappeared.

Slope is a time-normalised least-squares slope over a bounded recent window,
with minimum sample count and time span. It is an engineering hypothesis, not a
validated physiological model or device trend-arrow conversion. Persistently
conflicting/noisy sequences beyond the tested isolated-spike cases need more
work. Context means recorded facts/intent, never physiological certainty.

Rule priority: data quality/freshness → persistent resolution → material
worsening → convincing improvement → explicit reminder → sustained concern →
maximum quiet interval → context patience → first attention → stay quiet.
Material worsening requires multiple fresh observations, relative to the
latest attention/action reference and at least the candidate high reference.
This prevents ordinary movement up from a lower starting point being treated
as an automatic escalation. Reminders that expire without fresh glucose make
no contextual prompt; independent existing stale-data alerts remain untouched.

The engine contains no recorded dose/IOB calculation. Recorded-insulin timing
is only a bounded contextual hypothesis. IOB integration is still future work.

## First findings: synthetic, not personal

The first run exposed a mismatch: a moderate invented meal rise produced a
prompt because the original worsening rule measured change from the episode's
lower starting value. The rule was changed to separate a developing rise from
material worsening above the attention reference, and require fresh sustained
confirmation. The original meal scenario and a new spike-in-an-existing-episode
test protect the change. This is a transparent product-rule revision, not
evidence that the numerical boundaries are clinically appropriate.

The current report shows:

- three hours of unchanged high: two hypothetical candidate prompts versus
  four from the simple hourly-snooze baseline;
- the invented meal and recorded-action recovery traces: no candidate prompts;
- worsening can override acknowledgement/exercise patience;
- longer patience changes timing and can remove an early prompt. Fewer prompts
  alone does not establish that the longer-wait candidate is better.

See [generated synthetic comparison](replay-results/synthetic-comparison.md)
for every candidate value, count and decision timeline. Both candidates remain
unselected. There was no parameter search, personal-data fitting or clinical
outcome comparison. Do not pool deliberately duplicated/related scenarios into
a misleading overall benefit percentage.

## Private historical workflow

The importer requests **SGV glucose only**, at most 14 days, via explicit HTTPS
read-only authentication and bounded paginated queries. No credentials in CLI
arguments, source, reports, logs or preference files. The dedicated readable
token is entered locally without echo, used in memory and not saved. No
simulator Keychain scraping. The saved simulator credential has not been reused
or extracted. An authorized glucose-only import has now completed through the
standalone tool; private data and results are not copied into repository docs.

All downloaded inputs, timing metadata, split manifests and derived reports
stay in a new ignored private folder with restricted permissions. The downloader
checks Git exclusion, rejects redirects and bad/conflicting data, and never
uploads Ate/Exercise or requests treatments/profiles. The upstream auth endpoint
puts the readable token in an HTTPS request path; server-side access logging is
outside this tool's control. Mocked API tests are not confirmation of compatibility
with the user's hosted instance. The first authenticated import subsequently
succeeded after the hosted date-filter correction documented below.

Freeze chronological development/validation/holdout windows before examining
values: 60/20/20 of requested time. The launcher runs development only. Receipt
times and treatment/context are unknown in this glucose-only import; assumed
observation-time delivery is stated in its manifest. The API is not a transactional
snapshot. No claim of exact past app/alert replay is possible.

## Next work, in order

1. Completed: first authenticated import, private development comparison and
   initial coverage/gap/duplicate review. The private manifest and report contain
   the observations and results; no clinical validation is implied.
2. Review development episodes for useful versus redundant interruption
   hypotheses. Do not label a prompt useful or unnecessary from glucose alone.
3. Add candidate-independent reference-event windows and explicit timing /
   unprompted-worsening metrics. Current first-prompt timing is descriptive;
   it is not a sensitivity/specificity or clinical missed-event estimate.
4. Freeze candidates, compare validation, then evaluate the untouched holdout.
   Changes after inspecting holdout require a new holdout, not repeated tuning.
5. Bring the same tested library into **V7 Review shadow mode**, with treatment
   and local context adapters, persistence/reconciliation and prospective review.
   Build/run that app in the existing simulator when app integration changes.
6. Only then consider opt-in experimental attention delivery alongside Zukka,
   with explicit safety/UX review. This work does not enable that delivery.

No app build/run was required for this standalone batch: it was compiled and
executed on the Mac. The existing V7 simulator installation was left untouched.

Verification: 26 Swift regression tests and 17 Python importer/CLI checks passed
(43 total). The CLI checks execute the compiled tool against invented files in
disposable repositories, including Git exclusion, no public historical output,
restricted file permissions, no overwrite, redacted errors and repeatable reports.
The synthetic report was regenerated from the tested executable. No authenticated
Nightscout download or personal-data comparison is claimed by these checks.

### Hosted importer compatibility follow-up

The first user-run import failed before creating a completed dataset. Its
generic error did not distinguish authentication from connection failures.
A token-free public-version request reproduced HTTP 403 with Python's default
client identity and HTTP 200 with an explicit, honest `AttentionReplay/0.1`
identity. The importer now sends that identity; its actual patched transport
successfully retrieved public version JSON without credentials or health data.
This establishes public endpoint compatibility, not authenticated access.

Added sanitized stage-specific errors and a private per-attempt status file so
future failures can be diagnosed without Terminal access or sharing credentials.
The launcher now clearly pauses on failure. New regression checks cover the
request identity/method, error redaction, TLS verification, redirect refusal,
private no-overwrite status, and the launcher's failure path. No host settings,
token permissions, certificate checks, app UI or alert policies were changed.
At that stage the authenticated download remained unverified; the later
successful run is recorded below. No credential was retained from the failed run.

### Date-filter fix and completed private import

The user subsequently supplied a dedicated readable token for the agreed
download. Credentials were passed through hidden process input, not command
arguments, source files or Git. A bounded diagnostic reproduced the next failure:
the hosted API effectively kept only the last date operator supplied for one
field. Lower-then-upper returned pre-window records; upper-then-lower and a
single lower bound returned in-window records. This was a filtering issue, not
a reason to coerce or accept malformed glucose data.

The importer now uses one server-side lower bound, ascending paginated results
and a frozen local upper bound. It continues until an empty page or that end
boundary, excludes newly arriving records from this snapshot, and still rejects
old pre-window records, ordering violations, invalid values and conflicts.
Tests reproduce an API that overwrites same-field operators and check exact
end exclusion, continued short-page pagination and ordering across the cutoff.
All 28 importer/CLI tests pass after the correction; the engine was unchanged.

The complete authorized import and development report have now succeeded.
Only the development partition was replayed. Initial aggregate coverage and
prompt-count review is complete; validation/holdout contents remain unopened.
No candidate was retuned or selected using this first report. The detailed
private summary, manifest and report are under `PrivateHealthData/`, verified
Git-ignored with no tracked private files. No private measurements, timing
metadata or personal result counts are included in this document.
