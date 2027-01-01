# How we deliver Attention

A lightweight process for a one-person, health-adjacent app. The aim is not ceremony. It is four things:
every change traces back to a requirement, every decision has a recorded reason, every trial has
pass/fail criteria set before the data is looked at, and safety is checked the same way each time.

## 1. Documents and what each one is for

| Doc | Answers | Update when |
| --- | --- | --- |
| [PRD.md](PRD.md) | What and why; scope, requirements, safety, metrics | Scope or a requirement changes |
| [ROADMAP.md](ROADMAP.md) | Milestones, status, the next concrete step | Every milestone commit |
| [DECISIONS.md](DECISIONS.md) | What was decided, by whom, why, what else was considered | Whenever the user decides something, or we decline something |
| [trials/](trials/) | One plan and one result per live trial | Before a trial starts, and after it ends |
| `Tools/AttentionTrial/README.md` | Build, install and the evidence log for each build | Every build that changes behaviour |

Personal numbers (glucose, doses, the owner's replay results) live only in `~/AttentionTrialData`.
The docs in Git describe definitions and designs, never the owner's data.

## 2. Stages for a piece of work

1. **Frame.** Name the requirement (R-number) or add one to the PRD. If it changes scope, the user decides,
   and it goes in DECISIONS.
2. **Design.** A short note of the approach and the alternatives. Policy changes need replay evidence (§4).
3. **Build.** Code plus tests. Stay inside the boundaries in PRD §6.
4. **Verify.** Run the release checklist (§5). Record what was *implemented, tested, installed,
   verified on the phone, enabled*. These are separate facts, and we never merge them into one "done".
5. **Trial.** If behaviour the user experiences changed, it gets a trial plan first (§3).
6. **Decide.** Review the trial against its plan with the user: keep, change (as a new version) or drop.
   Record the outcome in DECISIONS and update the ROADMAP.

Small fixes (typos, tooling, tests) skip 1, 2, 5 and 6.

## 3. Trials

**Length and checkpoints.** The default is a **3-day trial with a day-1 check**. The first trial lost five of its
six days to a crash that a next-day look would have caught.

- **Day 1 (about 24 h after install):** plug in and pull (`review/review-phone.sh`, a few minutes). This checks
  plumbing only: the app is alive (no Attention Trial crash logs), the engine covered the day, and insulin reached
  the journal promptly. If any of these fails, stop, fix and restart the clock. Don't judge prompts yet.
- **Day 3:** full review against the trial's rules, plus the user's usefulness answers.
- Extend to 7 days (one signing period) only when a question needs more nights, such as overnight burden.

Each trial has a file in `trials/` written **before** the data is looked at:

- the hypothesis, in one sentence;
- the version under test (policy name and commit) and the dates;
- the metrics (from PRD §7) with a pass, watch or fail rule for each;
- what would make us stop early (for example, a missed high the user cared about, or the app not running);
- what is *not* being tested.

After the trial, append the results (definitions and pass/fail only in Git; numbers go in local notes)
and the decision.

## 4. Policy change control

- A policy that has been trialled is frozen under its name. C-v1 is fingerprint-checked on every build.
- A change means a new named version (C-v3, …) in its own package, with synthetic tests, a replay of the
  owner's history against the current version, and a trial plan.
- The daily review keeps showing the previous version side by side, so the live trial is a comparison.
- The journal identity (`C-v1-unseen-evaluation`) does not change, so on-device history keeps loading.

## 5. Release checklist (every phone build)

- [ ] `build.sh test`: trial suite, frozen C-v1 verify, C-v2 package tests all pass
- [ ] `test_packaging.py` passes; free device build signs for the personal team
- [ ] Safety review: no dose wording, no glucose/dose in notifications, Zukka untouched,
      no new Nightscout writes, no health data or identifiers in the diff
- [ ] Install **over** the existing app (never delete), then copy the journal and confirm the history
      is kept and new events arrive
- [ ] After opening, logging and syncing on the phone: no new Attention Trial crash logs
      (`xcrun devicectl device copy from --domain-type systemCrashLogs`)
- [ ] README evidence entry; ROADMAP status; DECISIONS if something was decided
- [ ] Commit locally. Push only after the user says "Push it"

## 6. Who decides what

- **The user decides:** scope, safety trade-offs, alert ownership, anything enabled on the phone (opt-in,
  uploads), trial pass/fail, pushes, anything that needs their password, token or phone.
- **Claude does without asking:** implementation, tests, replays on local data, docs, local commits.
- **Claude declines, and records why:** anything that crosses PRD §6 (for example, prompting the user to
  take more insulin).

## 7. Continuity between sessions

Chat sessions get summarised and lose detail, so the docs are the memory. At the start of a session, read
ROADMAP "Next step", then the latest trial file. At the end of a session, update both. The repo's
`CLAUDE.md` points here.
