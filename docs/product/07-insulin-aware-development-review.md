# Insulin-aware, multi-factor historical review

**Status: 2026-10-04 — authorized development-only enrichment and review
implemented and run. No candidate selected, no live behavior changed.**

## Scope update

The user explicitly requested including Nightscout insulin records and a more
holistic analysis. The earlier glucose-only restriction remains the default of
`fetch_history.py`, but no longer limits this separately authorized analysis.
Food/exercise are not routinely logged and remain unknown. Their absence must
not be translated into a negative fact or fabricated meal/exercise labels.

The prior prompt-count comparison is an incomplete baseline, not a sufficient
evaluation of useful attention. The expanded analysis includes glucose position,
trajectory/recovery, recorded bolus timing, record availability, gaps, repeat
prompts, clock-time night and candidate-independent high-band windows.

## Insulin import and interpretation

`Tools/AttentionReplay/insulin_context.py` reads the existing import's fixed
development boundary; it does not inspect validation or holdout. It requests
positive-insulin treatment records using `created_at` filtering/ordering. This
was verified against the hosted instance: treatment records use `created_at`,
not the glucose `date` field. One lower bound and a local frozen upper bound
retain the already-tested hosted API date-filter workaround.

The request projects event timestamps, event type, positive insulin quantity,
source identity for in-memory deduplication, validity and server version times.
It does not request notes, food, exercise, profiles or device status. Quantity
is used only to establish a positive recorded event and detect conflicting
duplicates, then discarded. It is not persisted, totaled, modeled or recommended.
Source IDs are replaced with deterministic local IDs. Credentials remain in
memory/hidden process input, never command arguments, files or Git.

Recognized ordinary bolus event labels can provide recorded-insulin timing
context. Long-acting, basal, extended and ambiguous labels are not silently
treated as rapid boluses. A Bolus label does not establish a particular insulin
product or action curve. No IOB estimate or dose calculation exists in this
milestone; using a generic waiting period is an explicit remaining limitation.

Two replay arms separate timing uncertainty:

- **Server-availability arm:** current record version is visible only after
  max(event occurrence, server creation, server modification). Unknown creation
  time means no causal-context claim. This is a conservative proxy, not actual
  app delivery or complete historical edit reconstruction.
- **Event-time sensitivity:** assume the current record was visible at the
  reported event time. This is explicitly optimistic and cannot be used as
  evidence that backdated information was available prospectively.

## Analysis, separate from policy

The new private `attention-replay audit` command serializes exact evaluations
from the existing pure Swift engine and candidate configurations. Python
`context_analysis.py` computes descriptive review metrics from those outputs;
it does not duplicate or retune the live decision algorithm.

The metrics include:

- total/repeated/escalated hypothetical prompts;
- prompts 0–30, 30–60 and 60–120 minutes after known bolus records;
- prompts while the existing engine observes a falling trajectory;
- clock-time 00:00–06:00 Europe/London (not inferred sleep);
- candidate-independent sustained ≥180 and ≥250 mg/dL reference windows, their
  related prompt timing and unmatched-window review flags;
- descriptive one-hour observed changes after prompts/recorded boluses, with
  gapped or incomplete follow-up marked unknown rather than imputed.

All review constants are disclosed, provisional engineering/reporting choices,
not clinical interruption thresholds: 15-minute reference persistence, a
12-minute gap rule, 30-minute prior-prompt association and ±30 mg/dL one-hour
change buckets. Reference windows cannot bridge below-band readings or gaps.
End-of-data and gaps censor windows rather than imply recovery. The later
trajectory is used only for retrospective evaluation, never as policy input.

An unmatched reference window is not a proven clinical miss. A fall after a
recorded dose is not proof of causation, dose adequacy or appropriateness.
Counterfactual user behavior and clinical benefit cannot be inferred from these
traces. Hypothetical baseline counts are not measured Zukka alert history.

## Findings and next product work

Personal findings and all measurements remain in the ignored private import
folder, in `multi-factor-findings.md`, `multi-factor-review.md` / `.json`, and
the engine audit files. No personal result counts or health values are copied
into Git documentation.

The review identifies timer-expiry/ceiling prompts during falling trajectories
as a specific candidate failure mode to investigate, and highlights the need
to distinguish delayed prompts from genuinely avoided interruptions. Recorded
insulin should trigger contextual reassessment, not imply physiological success
or create an unconditional mute. Quiet recovery and meaningful deterioration
must be evaluated together before selecting a policy.

Next: turn the observed product failure patterns into synthetic counterexamples,
compare revisions on development, freeze a candidate, then evaluate untouched
validation/holdout. Do not keep optimizing total prompt count alone.

## Verification and isolation

The authenticated development insulin enrichment and both replay arms completed.
26 Swift tests and 44 Python importer/CLI/analysis tests passed in this slice.
Coverage includes backdated/current-version availability, missing timestamps,
type separation, duplicate conflicts, frozen boundaries, no future-knowledge
classification, independent-window gaps, incomplete follow-up and private
outputs. The existing policy code, V7 UI, app alerts and simulator installation
were not changed. No credentials or private health files were added to Git.
