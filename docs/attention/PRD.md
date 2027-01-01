# Attention — product requirements (PRD)

Status: **living document**. Updated: 2027-01-01. Owner: Tom (product decisions), Claude (upkeep).
Replaces `docs/product/PRODUCT_SPEC.md` on the research branch, which stopped at "chunk 1 of 7" on
2026-10-28 and is now history. Decisions and their reasons: [DECISIONS.md](DECISIONS.md). Plan and
status: [ROADMAP.md](ROADMAP.md). How we work: [PROCESS.md](PROCESS.md).

## 1. Problem

A CGM alarm fires on every reading that crosses a line. For rising and high glucose that means the
same situation is announced again and again, including while insulin that was already taken is working,
and it goes quiet on a slow drift that nobody has dealt with. The user ends up doing the remembering:
"have I handled this already?", "is this still a problem?".

## 2. Goal and core test

Help long-term outcomes while lowering the mental load of diabetes, by prompting when a high genuinely
needs attention and staying quiet when it does not.

> **Compared with the current setup, can the user safely think about diabetes less?**

Both halves must hold. Fewer interruptions is not success if highs go unnoticed for longer, and
better awareness is not success if it costs more nagging.

## 3. User

One person (the owner), type 1, CGM through Zukka, data on Nightscout. Not a public product. There
is no distribution plan and no clinical claim.

## 4. Scope

### In scope (the product)

- Recognise a persistent rising/high situation as one **episode**, not a stream of alarms.
- Use what the user has logged (insulin *time*, Ate, Exercise) to decide whether to prompt, stay quiet,
  repeat, escalate or resolve.
- Give logged insulin time to work; prompt again if it is not working or things materially worsen.
- Keep prompting an untreated high until something changes.
- Let the user respond from the notification: **Open** (to the quick logger) or **Remind in 10 min**.
- Be honest about gaps: unmonitored time is unknown, never "fine".

### Out of scope (non-goals)

- Any insulin dose advice, calculation or automation. The app never suggests taking insulin.
- Low, urgent-low and stale-data alarms. Zukka owns all glucose alarms.
- Writing to Nightscout. The trial is a read-only follower.
- Carb counting, COB, meal recognition, ML or learned prediction, Apple Health physiology, Watch app,
  public distribution, an xDrip redesign.

## 5. Requirements

Status key: **done** (built and tested), **on phone** (installed), **verified** (seen working on the
phone), **open**.

| ID | Requirement | Status |
| --- | --- | --- |
| R1 | Episode detection for persistent high / sustained rise | verified (C-v1, then C-v2) |
| R2 | Prompt timing uses logged insulin time, never amount or IOB | on phone (C-v2) |
| R3 | Untreated high repeats until it resolves | on phone (C-v2: every 45 min) |
| R4 | Quiet hold after logged insulin; one check later if still high and not falling | on phone (C-v2: 45 min hold, 2 h check) |
| R5 | Material worsening overrides any quiet period, apart from the insulin hold | on phone |
| R6 | Notifications carry no glucose, dose or context | verified |
| R7 | Open → authenticated quick logger; records nothing by itself | verified (setup test) |
| R8 | Remind in 10 min, bounded (no re-remind), cancelled only by clear recovery | on phone; live use not yet verified |
| R9 | Prompt outcome log (sent, opened, dismissed, reminded) with no health values | on phone |
| R10 | Daily review: coverage, gaps, prompts, old-vs-new policy comparison | on phone |
| R11 | Renewal warning before the free signing profile expires | on phone |
| R12 | Journal survives updates, restarts, lock/unlock | verified |
| R13 | Reliable background running over days | **open**: the trial's main question |
| R14 | Quick reactions: "No insulin needed", "Waiting for recovery" | open (in the original spec, not built) |
| R15 | Exercise changes how urgent a high is | open (logged, not yet used by the policy) |
| R16 | Insulin logged elsewhere reaches the app within minutes, including in the background | done: follower readings now trigger the treatment sync; to be verified on the day-1 check |
| R17 | The app does not crash or hang when context is logged or synced | done (deadlock fix 2027-01-01, regression test) |

## 6. Safety requirements (never traded off)

1. No dose advice, anywhere: copy, logic or notifications.
2. Zukka stays the safety app and is never modified. Attention does not replace low, urgent or stale alarms.
3. Silence never means glucose is safe. Missing data and missing logs are unknown.
4. A prompt policy, once it has been trialled, is frozen. Changes ship as a new named version (see PROCESS §4).
5. No credentials, raw health data or device/signing identifiers in Git.
6. The installed trial is updated over the top, never deleted, so the journal is kept.

## 7. Success metrics

Defined per trial in a trial plan (see [trials/](trials/)), agreed before the data is looked at.
The standing measures:

- **Burden:** prompts per day and per night (23:00–07:00); prompts within the insulin hold (target: none
  apart from worsening or an explicit reminder); repeats while glucose is already clearly falling.
- **Awareness:** longest silence during an untreated high; highs that were never prompted.
- **Reliability:** hours per day the engine was demonstrably running; longest gap; live prompts match
  a replay of the same journal.
- **Usefulness (the user's view):** would you have wanted this prompt? Did you miss one?

Personal baselines and results stay in `~/AttentionTrialData`, not in Git.

## 8. Open questions

- Is a 45 min repeat for untreated highs right in real life, particularly overnight?
- Should exercise lengthen the quiet time, and by how much? This needs its own replay evidence.
- What is the replacement bar for Zukka (M5), and who owns alarms if it happens?
- Is a paid developer account worth it to end weekly re-signing?
