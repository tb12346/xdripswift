# Bounded reassessment and existing xDrip IOB reuse

**2026-10-04 — offline revision implemented and development comparison run.
Shadow-only; no app changes or selected live policy.**

## IOB: reuse the released provider

The user reports IOB already working in their phone's newer xDrip/Zukka build.
Confirmed upstream: xDrip **7.1.0** introduced local IOB and **7.1.1** retains it.
The old research assumption that a new local calculator must be built is
superseded. Do not port the old unmerged IOB PR or create an Attention-owned
insulin-action formula.

Sources reviewed read-only:

- [7.1.0 release notes](https://github.com/JohanDegraeve/xdripswift/releases/tag/7.1.0)
- [Treatment settings](https://xdrip4ios.readthedocs.io/en/latest/use/treatmentSettings/)
- [TherapyMetrics at 7.1.1](https://github.com/JohanDegraeve/xdripswift/blob/c268542e64626c564e626658fa9a6b90a059ada4/xDrip/Constants/TherapyMetrics.swift)
- [TherapyMetricsManager at 7.1.1](https://github.com/JohanDegraeve/xdripswift/blob/c268542e64626c564e626658fa9a6b90a059ada4/xDrip/Managers/Therapy/TherapyMetricsManager.swift)

The integration seam is `TherapyMetricsManager.snapshot(at:external:)` and its
`TherapyMetricsSnapshot.iob` / `TherapyMetricState`. Consume the provider's value
at the evaluation time, source, reference date, expiry and unavailability reason.
Respect configured external ownership: missing external data must not silently
switch to a local estimate. Missing, stale, failed or unavailable IOB is unknown,
never zero. IOB is contextual evidence, not proof a high is handled or a dose is
appropriate. Do not derive a dose recommendation or glucose forecast from it.

The current `review/v7-ui` base is the older V7 PR revision
`af80a17b3c335a6f00bdb2ec14394d6762489642`. It has external status IOB and history
but not the later TherapyMetrics provider. An integration pass must reconcile
released upstream therapy support with the preserved local V7 UX/logging work;
do not reset/rebase away that work or install the research checkout's old UI.
Neither app checkout was upgraded in this offline slice.

Local computed IOB is deliberately **not exported as AID status** upstream.
Consequently the Nightscout treatment/glucose dataset is not an IOB history.
The separate read-only device-status check covered only the existing development
window; private diagnostic findings remain outside Git. No profiles, doses for
model reconstruction, or new IOB estimates were added in this slice.

For later historical use, either consume genuinely recorded IOB with causal
availability, or invoke the exact upstream provider with confirmed model
settings and as-known-at-the-time treatment inputs. Label reconstructed IOB
separately from contemporaneous observations. Do not use a historical chart's
interpolation/current revisions as if they were prospective evidence, and do
not silently assume today's insulin setting applied to the entire history.

## Candidate rule revision

A and B remain controls with identical decision timelines. C and D use the same
numeric settings as A and B respectively; only `automaticReassessment` changes.
All constants remain provisional engineering hypotheses.

Before an **automatic** first/maximum-quiet prompt, a qualifying emerging fall
or very recent recorded insulin occurrence may start one non-renewable
reassessment budget. It reuses the existing improvement-confirmation duration
(currently 10 minutes) as an observation budget, **not insulin action duration**.
Fresh evaluations continue; this is not a scheduled notification or blind snooze.

- Sustained improvement keeps the episode quiet/resolving, not resolved while high.
- Without convincing recovery, the spent budget cannot renew. A due automatic
  prompt is reconsidered at the next eligible fresh evaluation.
- Flat high without new qualifying evidence still reaches its existing ceiling.
- Repeated/backdated context cannot extend the budget or move the worsening
  reference. C/D compare worsening to episode opening/last prompt, not every log.
- Material worsening is evaluated before reassessment and can override it.
- Explicit reminders retain their stronger semantics; tentative improvement
  does not cancel them.
- Gaps break trajectory evidence but do not reset the spent budget. Stale data
  cannot prompt or establish recovery; the separate safety path is untouched.

This tests a product hypothesis, not clinical effectiveness. Fixed timers still
exist as bounded observation safeguards, but expiry is no longer by itself
sufficient to interrupt during a newly emerging fall.

## Evidence and replay

Synthetic counterexamples were added before changing the reducer. They failed
on the old behavior and pass with the revision: emerging fall at ceiling/first
attention, recent action near ceiling, repeated logs, dip then flat high,
worsening during a wait, expired backdated logs, reminder, and interrupted data.
Both revised policies are tested for determinism and prefix invariance.

`attention-replay audit-reassessment` exports A/B/C/D and the existing fixed
baseline. `reassessment_review.py` verifies that original A/B/baseline timelines
remain identical before generating a private comparison. It records exact
policy configurations and source fingerprints. It compares falling-at-prompt,
escalations, reference-window coverage and timing, not only total interruptions.
Personal measurements and findings remain under ignored `PrivateHealthData/`.

Development findings support continued investigation of bounded reassessment;
they do not select the quietest policy or establish safety. One bounded-wait
candidate can increase total prompts while reducing falling-trend prompts,
illustrating why raw counts are not the objective. Reference-window matches are
review aids, not measured sensitivity or actual Zukka alert history.

Validation and holdout remain unopened. The next evidence step is to freeze a
candidate and evaluation criteria before evaluating validation, with any change
requiring a new version. Keep the final holdout unused until candidate selection.
IOB-aware prospective integration remains a separate, explicit step using the
upstream provider above. Do not call the current timing-only comparison IOB-aware.

## Verification and isolation

38 Swift tests and 48 Python tests passed. The standalone executable was built
and exercised on synthetic traces and private development observations. No app
target, simulator installation, alerts, notifications, Live Activities, lock
screen behavior, Nightscout writes, treatment records or UX files changed.
No simulator validation is claimed for this offline-only milestone.
