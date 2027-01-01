# Roadmap

Updated: 2027-01-01. Replaces `docs/product/11-delivery-roadmap.md` on the research branch (last
updated 2026-10-28). Requirements: [PRD.md](PRD.md). Evidence per build: `Tools/AttentionTrial/README.md`.

## Destination

Useful Attention prompts on the phone that the user can act on from the notification. Fewer
unnecessary interruptions, no highs going unnoticed, no dose advice. Replacing Zukka is a separate
decision (M5), made after real use.

## Next step

1. **Re-sign the phone.** The free profile expired on 2026-12-28 21:43 UTC, so the app will not open and
   is not recording. Plug the phone in, unlock it, and install over the top (never delete). The journal is kept.
2. **Pull the data** with `review/review-phone.sh` and check the C-v2 trial against
   [trials/2026-12-c-v2.md](trials/2026-12-c-v2.md). The user answers the usefulness questions.
3. **Decide** keep, change (as C-v3) or drop, and record it in DECISIONS.

## Milestones

Status facts are kept separate: implemented, tested, on phone, verified on phone, enabled.

| ID | Outcome | Status | Left to do |
| --- | --- | --- | --- |
| M0 | Isolated live companion on the phone | verified | — |
| M1 | Attention notifications + Open to the quick logger | verified with the setup test | Confirm a real engine prompt displayed, from the prompt log |
| M2 | Remind in 10 min | on phone | Confirm a live reminder fired while locked |
| M3 | Reliable logging sync | implemented, tested with mocks | Real round trip descoped: the trial is a read-only follower (DECISIONS 2026-12-21) |
| M4 | Reliable daily companion + usefulness review | in progress | Prompt log, daily review, renewal warning and C-v2 are on the phone. Still to do: multi-day background reliability, reboot, battery, the C-v2 trial review |
| M5 | Everyday use / possible Zukka replacement | todo | M1–M4 evidence reviewed; alarm ownership decided; Attention merged into xDrip alerts with a safety review; signing plan (paid account?) |

## Later, not committed

Quick reactions "No insulin needed" and "Waiting for recovery" (R14), exercise-aware quiet time (R15),
Lock Screen and Live Activity actions, Watch, paid membership. Priority follows what the trial shows.

## Change history

- 2027-01-01: moved the roadmap to the app branch; statuses brought up to date; process adopted.
- 2026-12-22: C-v2 on the phone (commit abe090ca). M4 part one (c5e6be63).
- 2026-12-21: M3 implemented; trial app alarms off; follower-only decision.
- 2026-12-19: M2 implemented.
- 2026-10-28: roadmap accepted; M1 implemented and installed.
