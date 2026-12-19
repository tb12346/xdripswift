# Provisional shadow-policy selection record

**2026-10-03 workflow update:** the user approved standalone offline replay and
private Nightscout history analysis. Explicit candidate configurations in the
versioned replay tool now satisfy the research-entry step; manually entering
them in a Simulator screen is not required. No live policy has been selected.
See [offline replay implementation and evidence](06-offline-attention-replay.md).

Status: research and replay gate only. This document does not authorize a
live Attention policy, a notification, insulin advice, or a change to xDrip's
existing safety alerts.

## What public guidance can anchor

The 2026 ADA Standards describe CGM *reporting* metrics using time above range
over 180 mg/dL and over 250 mg/dL. The International Consensus on Time in
Range uses the same bands. They are useful common language for examining an
invented replay trace.

- [ADA Standards of Care 2026 — Glycemic Goals](https://diabetesjournals.org/care/article/49/Supplement_1/S132/163927/6-Glycemic-Goals-Hypoglycemia-and-Hyperglycemic)
- [International Consensus on Time in Range](https://diabetesjournals.org/care/article/42/8/1593/36184/Clinical-Targets-for-Continuous-Glucose-Monitoring)

The DEBUG policy lab therefore displays `>180` and `>250 mg/dL` as reporting
references. It does not prefill a policy field from either value.

## What public guidance cannot select

Neither source supplies a universal rule for when an app should interrupt a
person about a rising/high situation. In particular, it does not determine:

- episode-open or attention boundaries;
- persistence, recovery or resolution timing;
- material-worsening logic;
- a quiet interval;
- insulin, food or Exercise patience; or
- a dose or treatment action.

CGM trend-arrow conventions are also device-specific. ADA educational material
notes that rate categories differ by CGM brand; they must not be copied into a
cross-device Attention policy without device-aware validation.

- [ADA CGM trend-arrow discussion](https://diabetesjournals.org/compendia/article/2018/1/13/144617/Approaches-for-Successful-Outcomes-with-Continuous)

## Selection gate

No provisional live policy is selected from public reporting bands alone. A
candidate can progress only when all of the following are true:

1. Its values are entered explicitly into the synthetic DEBUG policy lab;
2. its output is compared with authored expected outcomes across the replay
   catalogue, including recorded insulin, Ate, Exercise, recovery, worsening,
   missing local context and conflicting local context;
3. mismatches are explained rather than hidden;
4. it is reviewed as a shadow-only configuration with no notification or
   automatic action path; and
5. prospective local shadow history is reviewed without exporting personal
   health data or committing it to Git.

The DEBUG inspector's prospective-review section makes this fifth gate
auditable without converting it into a clinical threshold. It shows only the
number of manual local captures and how often positively recorded context
categories are represented. It does not store raw glucose values, treatment
amounts, notes or reading timestamps, and it never treats an unrepresented
category as proof that an action did not occur. No capture count establishes
sufficiency; policy selection remains blocked while the live policy is
unconfigured.

The DEBUG policy lab now performs this catalogue comparison in one view. It
shows the combined match/mismatch count and each trace with unresolved
mismatches. A catalogue match is an engineering regression result against
authored synthetic expectations, not clinical validation or authorization to
promote the candidate.

The same DEBUG view provides a temporary mismatch-classification ledger. Its
finite categories make unresolved replay differences visible and reset when a
candidate field changes. Classification is not an explanation, does not retain
health data and cannot mark a policy selected; a separate product/clinical
review is still required before any candidate could progress.

The current product decision is therefore: **retain the built-in live policy as
unconfigured and inert.** The policy lab may be used to compare explicit,
provisional synthetic candidates; its results are product/engineering evidence,
not clinical validation.
