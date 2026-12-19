# Synthetic attention-policy comparison

Shadow-only hypothesis comparison. No selected policy, dosing, real notifications, or clinical validation.

A lower prompt count is not automatically better. The baseline is a fixed threshold plus one-hour snooze, **not measured Zukka behaviour**. Counts are hypothetical interruptions, not observed user benefit.

## Candidate configurations

All glucose values are mg/dL; durations are seconds. These are provisional engineering test values, not prescribed thresholds. No fitting or winning-policy selection has been performed.

```json
{
  "automaticReassessment" : false,
  "baselineSnooze" : 3600,
  "contextPatience" : 2700,
  "deteriorationDelta" : 40,
  "deteriorationPersistence" : 300,
  "high" : 180,
  "improvementDuration" : 600,
  "improvementRate" : -0.5,
  "lowRecoveryPatience" : 1800,
  "lowRecoveryReference" : 70,
  "maxGap" : 720,
  "maximumQuiet" : 5400,
  "minimumRealert" : 600,
  "minimumTrendSpan" : 600,
  "name" : "A-shorter-wait",
  "persistence" : 900,
  "reopenWindow" : 1800,
  "resolutionBelow" : 170,
  "resolutionDuration" : 1200,
  "risePerMinute" : 1,
  "risingFloor" : 140,
  "trendWindow" : 900
}
```

```json
{
  "automaticReassessment" : false,
  "baselineSnooze" : 3600,
  "contextPatience" : 3600,
  "deteriorationDelta" : 40,
  "deteriorationPersistence" : 300,
  "high" : 180,
  "improvementDuration" : 600,
  "improvementRate" : -0.5,
  "lowRecoveryPatience" : 1800,
  "lowRecoveryReference" : 70,
  "maxGap" : 720,
  "maximumQuiet" : 7200,
  "minimumRealert" : 600,
  "minimumTrendSpan" : 600,
  "name" : "B-longer-wait",
  "persistence" : 1500,
  "reopenWindow" : 1800,
  "resolutionBelow" : 170,
  "resolutionDuration" : 1200,
  "risePerMinute" : 1,
  "risingFloor" : 140,
  "trendWindow" : 900
}
```

```json
{
  "automaticReassessment" : true,
  "baselineSnooze" : 3600,
  "contextPatience" : 2700,
  "deteriorationDelta" : 40,
  "deteriorationPersistence" : 300,
  "high" : 180,
  "improvementDuration" : 600,
  "improvementRate" : -0.5,
  "lowRecoveryPatience" : 1800,
  "lowRecoveryReference" : 70,
  "maxGap" : 720,
  "maximumQuiet" : 5400,
  "minimumRealert" : 600,
  "minimumTrendSpan" : 600,
  "name" : "C-bounded-reassessment",
  "persistence" : 900,
  "reopenWindow" : 1800,
  "resolutionBelow" : 170,
  "resolutionDuration" : 1200,
  "risePerMinute" : 1,
  "risingFloor" : 140,
  "trendWindow" : 900
}
```

```json
{
  "automaticReassessment" : true,
  "baselineSnooze" : 3600,
  "contextPatience" : 3600,
  "deteriorationDelta" : 40,
  "deteriorationPersistence" : 300,
  "high" : 180,
  "improvementDuration" : 600,
  "improvementRate" : -0.5,
  "lowRecoveryPatience" : 1800,
  "lowRecoveryReference" : 70,
  "maxGap" : 720,
  "maximumQuiet" : 7200,
  "minimumRealert" : 600,
  "minimumTrendSpan" : 600,
  "name" : "D-bounded-reassessment",
  "persistence" : 1500,
  "reopenWindow" : 1800,
  "resolutionBelow" : 170,
  "resolutionDuration" : 1200,
  "risePerMinute" : 1,
  "risingFloor" : 140,
  "trendWindow" : 900
}
```

## Comparison

| Scenario | Fixed baseline prompts | A prompts / repeats | B prompts / repeats | Observed minutes / gaps |
|---|---:|---:|---:|---:|
| emerging-fall-at-ceiling | 3 | 2 / 1 | 1 / 0 | 160 / 0 |
| fresh-insulin-at-ceiling | 4 | 2 / 1 | 2 / 1 | 180 / 0 |
| dip-then-flat-high | 4 | 2 / 1 | 2 / 1 | 180 / 0 |
| repeated-context-with-worsening | 2 | 1 / 0 | 0 / 0 | 90 / 0 |
| unchanged-high | 4 | 2 / 1 | 2 / 1 | 180 / 0 |
| worsening-during-snooze | 2 | 2 / 1 | 1 / 0 | 90 / 0 |
| recorded-action-then-recovery | 1 | 0 / 0 | 0 / 0 | 100 / 0 |
| meal-rise-settles | 1 | 0 / 0 | 0 / 0 | 100 / 0 |
| exercise-with-worsening | 2 | 1 / 0 | 1 / 0 | 90 / 0 |
| single-spike | 1 | 0 / 0 | 0 / 0 | 70 / 0 |
| falling-but-still-high | 2 | 1 / 0 | 1 / 0 | 100 / 0 |
| missing-context | 4 | 2 / 1 | 2 / 1 | 180 / 0 |
| gap-during-recovery | 1 | 1 / 0 | 0 / 0 | 25 / 1 |
| backdated-exercise | 4 | 2 / 1 | 2 / 1 | 180 / 0 |
| low-rebound | 0 | 0 / 0 | 0 / 0 | 80 / 0 |
| reminder-weak-improvement | 2 | 2 / 1 | 1 / 0 | 60 / 0 |
| context-undo | 4 | 2 / 1 | 2 / 1 | 180 / 0 |
| immediate-reversal | 2 | 2 / 1 | 1 / 0 | 120 / 0 |

## Timing trade-offs

First hypothetical prompt, in minutes from first observation. Later is not necessarily worse, earlier is not necessarily useful. A dash means no prompt, **not** a proven safe outcome. Silent closure counts use each candidate's own episode model.

| Scenario | Baseline first | A first | B first | Silent closures A / B |
|---|---:|---:|---:|---:|
| emerging-fall-at-ceiling | 0 | 15 | 25 | 0 / 0 |
| fresh-insulin-at-ceiling | 0 | 15 | 25 | 0 / 0 |
| dip-then-flat-high | 0 | 15 | 25 | 0 / 0 |
| repeated-context-with-worsening | 0 | 15 | — | 0 / 0 |
| unchanged-high | 0 | 15 | 25 | 0 / 0 |
| worsening-during-snooze | 20 | 25 | 50 | 0 / 0 |
| recorded-action-then-recovery | 0 | — | — | 1 / 1 |
| meal-rise-settles | 25 | — | — | 1 / 1 |
| exercise-with-worsening | 20 | 45 | 45 | 0 / 0 |
| single-spike | 25 | — | — | 1 / 1 |
| falling-but-still-high | 0 | 15 | 25 | 0 / 0 |
| missing-context | 0 | 15 | 25 | 0 / 0 |
| gap-during-recovery | 0 | 15 | — | 0 / 0 |
| backdated-exercise | 0 | 15 | 25 | 0 / 0 |
| low-rebound | — | — | — | 1 / 1 |
| reminder-weak-improvement | 0 | 15 | 40 | 0 / 0 |
| context-undo | 0 | 25 | 25 | 0 / 0 |
| immediate-reversal | 0 | 15 | 25 | 0 / 0 |

## Bounded reassessment revisions

C/D retain A/B numeric settings but add a non-renewable confirmation budget and prevent context entries from moving the worsening reference. These are hypotheses, not selected policy.

| Scenario | C prompts / repeats | D prompts / repeats | C first minute | D first minute |
|---|---:|---:|---:|---:|
| emerging-fall-at-ceiling | 1 / 0 | 1 / 0 | 15 | 25 |
| fresh-insulin-at-ceiling | 2 / 1 | 2 / 1 | 15 | 25 |
| dip-then-flat-high | 2 / 1 | 2 / 1 | 15 | 25 |
| repeated-context-with-worsening | 2 / 1 | 1 / 0 | 15 | 40 |
| unchanged-high | 2 / 1 | 2 / 1 | 15 | 25 |
| worsening-during-snooze | 2 / 1 | 1 / 0 | 25 | 45 |
| recorded-action-then-recovery | 0 / 0 | 0 / 0 | — | — |
| meal-rise-settles | 0 / 0 | 0 / 0 | — | — |
| exercise-with-worsening | 1 / 0 | 1 / 0 | 45 | 45 |
| single-spike | 0 / 0 | 0 / 0 | — | — |
| falling-but-still-high | 1 / 0 | 0 / 0 | 15 | — |
| missing-context | 2 / 1 | 2 / 1 | 15 | 25 |
| gap-during-recovery | 0 / 0 | 0 / 0 | — | — |
| backdated-exercise | 2 / 1 | 2 / 1 | 15 | 25 |
| low-rebound | 0 / 0 | 0 / 0 | — | — |
| reminder-weak-improvement | 2 / 1 | 1 / 0 | 15 | 40 |
| context-undo | 2 / 1 | 2 / 1 | 25 | 25 |
| immediate-reversal | 2 / 1 | 1 / 0 | 15 | 105 |

## Explainable timelines

Minutes are relative to each trace's first observation. All prompts, state changes and reason changes are shown; unchanged evaluations are collapsed. Missing context is always unknown.

### emerging-fall-at-ceiling

Expected product behaviour: C/D reassess an emerging fall once before an automatic ceiling prompt; convincing recovery stays quiet.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 206 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 199 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 115 | 192 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 155 | 136 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 160 | 129 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 115 | 192 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 155 | 136 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 160 | 129 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 206 | 1 / active | quiet | Bounded reassessment; emerging fall or recent recorded insulin, effect unconfirmed; deadline cannot renew |
| 115 | 192 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 155 | 136 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 160 | 129 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 115 | 192 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 155 | 136 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 160 | 129 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

### fresh-insulin-at-ceiling

Expected product behaviour: A newly recorded action can buy one observation-confirmation budget, not a fresh unlimited snooze.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 100 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 105 | 220 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 110 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 150 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 100 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 145 | 220 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 150 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 165 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 100 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 105 | 220 | 1 / active | quiet | Bounded reassessment; emerging fall or recent recorded insulin, effect unconfirmed; deadline cannot renew |
| 115 | 220 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 120 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 150 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 100 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 145 | 220 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 150 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 165 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

### dip-then-flat-high

Expected product behaviour: Tentative falling evidence cannot repeatedly postpone an unresolved flat high.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 210 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 210 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 210 | 1 / active | quiet | Bounded reassessment; emerging fall or recent recorded insulin, effect unconfirmed; deadline cannot renew |
| 115 | 210 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 120 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 210 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

### repeated-context-with-worsening

Expected product behaviour: C/D retain the worsening reference despite repeated context entries; action is not evidence of physiological success.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 25 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 90 | 290 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 238 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 220 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 220 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 25 | 220 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 40 | 290 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 45 | 290 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 90 | 290 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 238 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 40 | 290 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 45 | 290 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

### unchanged-high

Expected product behaviour: One situation, fewer repeated nags; bounded re-attention, never indefinite silence.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

### worsening-during-snooze

Expected product behaviour: Fresh material worsening can prompt before a fixed one-hour snooze ends.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 190 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 190 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 50 | 240 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 55 | 250 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 80 | 260 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 35 | 210 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 50 | 240 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 55 | 250 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 190 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 190 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 50 | 240 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 55 | 250 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 80 | 260 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 35 | 210 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 230 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 50 | 240 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

### recorded-action-then-recovery

Expected product behaviour: Recorded action buys time; sustained recovery closes quietly, without claiming the action caused it.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 230 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 230 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 30 | 203 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 230 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 212 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 30 | 203 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 230 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 230 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 30 | 203 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 230 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 212 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 30 | 203 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

### meal-rise-settles

Expected product behaviour: Ate buys patience; a self-settling meal rise can avoid an interruption.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 152 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 184 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 172 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 55 | 158 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 152 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 35 | 188 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 172 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 55 | 158 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 152 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 184 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 172 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 55 | 158 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 152 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 35 | 188 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 172 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 55 | 158 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 70 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 75 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

### exercise-with-worsening

Expected product behaviour: Exercise raises patience, but does not hide material worsening.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 190 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 230 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 50 | 240 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 35 | 210 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 230 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 50 | 240 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 190 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 230 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 50 | 240 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 140 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 10 | 160 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 35 | 210 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 45 | 230 | 1 / active | escalate | Material worsening overrides contextual patience; recorded context is not proof of treatment effect |
| 50 | 240 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

### single-spike

Expected product behaviour: A single invented high sample must not prompt or establish recovery.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 25 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 130 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 55 | 130 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 25 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 130 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 55 | 130 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 25 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 130 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 55 | 130 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 130 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 25 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 130 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 55 | 130 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

### falling-but-still-high

Expected product behaviour: Sustained falling glucose can quiet attention without prematurely resolving a still-high episode.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 300 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 294 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 289 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 30 | 278 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 300 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 283 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 278 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 300 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 294 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 289 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 30 | 278 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 300 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 283 | 1 / active | quiet | Bounded reassessment; emerging fall or recent recorded insulin, effect unconfirmed; deadline cannot renew |
| 30 | 278 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |

### missing-context

Expected product behaviour: No context means unknown actions, not proof nothing happened; persistent high remains evaluable.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

### gap-during-recovery

Expected product behaviour: A gap breaks persistence; do not resolve across unobserved time.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 188 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 177 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 100 | 155 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 20 | 177 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 100 | 155 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 188 | 1 / active | quiet | Bounded reassessment; emerging fall or recent recorded insulin, effect unconfirmed; deadline cannot renew |
| 20 | 177 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 100 | 155 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 220 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 20 | 177 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 100 | 155 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |

### backdated-exercise

Expected product behaviour: Exercise entered later must not alter earlier decisions; it can affect the current episode.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 30 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 105 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 110 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 150 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 30 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 105 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 110 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; recorded context is not proof of treatment effect |
| 150 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |

### low-rebound

Expected product behaviour: An observed low followed by a rebound is not treated as an ordinary early-rise prompt.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 65 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 20 | 145 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 150 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 65 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 20 | 145 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 150 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 65 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 20 | 145 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 150 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 65 | none / none | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 20 | 145 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 50 | 150 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |

### reminder-weak-improvement

Expected product behaviour: A slight dip must not silently cancel an explicitly requested reminder.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 210 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 210 | 1 / active | quiet | Requested reminder not yet due; material worsening remains eligible |
| 40 | 205 | 1 / active | notify | Explicit reminder due; recovery is not yet convincing; unlogged actions unknown |
| 40 | 205 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 20 | 210 | 1 / active | quiet | Requested reminder not yet due; material worsening remains eligible |
| 40 | 205 | 1 / active | notify | Explicit reminder due; recovery is not yet convincing; unlogged actions unknown |
| 40 | 205 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 210 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 210 | 1 / active | quiet | Requested reminder not yet due; material worsening remains eligible |
| 40 | 205 | 1 / active | notify | Explicit reminder due; recovery is not yet convincing; unlogged actions unknown |
| 40 | 205 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 20 | 210 | 1 / active | quiet | Requested reminder not yet due; material worsening remains eligible |
| 40 | 205 | 1 / active | notify | Explicit reminder due; recovery is not yet convincing; unlogged actions unknown |
| 40 | 205 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

### context-undo

Expected product behaviour: Undo removes patience from now onward; it does not rewrite previous decisions.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 25 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 115 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 120 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 200 | 1 / active | quiet | Recent recorded context; give it bounded time, effect remains unknown |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 25 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 115 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 120 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | unknown | none / none | quiet | Glucose unavailable or stale; no trajectory or resolution claim |
| 0 | 200 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 200 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 145 | 200 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 150 | 200 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

### immediate-reversal

Expected product behaviour: A near-term reversal links back to the recently resolved situation, not a fresh identity per reading.

#### A-shorter-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 210 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 35 | 165 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 80 | 170 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 95 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 210 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### B-longer-wait

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 195 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 30 | 180 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 35 | 165 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 80 | 170 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 105 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### C-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 15 | 210 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 20 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 35 | 165 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 80 | 170 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 95 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |
| 105 | 210 | 1 / active | notify | Unresolved-duration ceiling; bounded patience has expired; unlogged actions unknown |
| 110 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

#### D-bounded-reassessment

| Minute | Glucose | Episode / state | Would decide | Why |
|---:|---:|---|---|---|
| 0 | 210 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 25 | 195 | 1 / active | quiet | Bounded reassessment; emerging fall or recent recorded insulin, effect unconfirmed; deadline cannot renew |
| 35 | 165 | 1 / resolving | quiet | Sustained improvement; still unresolved while high, no repeat prompt |
| 55 | 150 | 1 / resolved | resolve | Sustained below-boundary evidence; close quietly, cancel reminders |
| 60 | 150 | 1 / resolved | quiet | No unresolved rising/high episode; unlogged actions remain unknown |
| 80 | 170 | 1 / active | quiet | Watching for persistent evidence; no prompt from one reading |
| 105 | 210 | 1 / active | notify | Persistent unresolved rise/high; first attention opportunity; unlogged actions unknown |
| 110 | 210 | 1 / active | quiet | Same unresolved episode; no meaningful new evidence for another interruption |

## Limits and next evidence

Synthetic expectations test mechanics, not safety or clinical usefulness. Historical replay cannot know what an unrecorded action was, whether a prompt was welcome, or how behaviour would change after a different prompt.

Before fitting: freeze a chronological development/validation/holdout split; use development only for changes, validation for comparison, and leave holdout unopened until candidate choice. Report exposure and gaps, not a misleading daily rate extrapolated from short traces. No independent reference-episode missed/late metrics or historical holdout analysis has been implemented yet.
