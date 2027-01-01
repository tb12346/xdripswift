# Attention Trial (personal fork of xDrip4iOS)

Start with `docs/attention/ROADMAP.md` ("Next step"), then the latest file in `docs/attention/trials/`.
Follow `docs/attention/PROCESS.md`: update ROADMAP, DECISIONS and the build README's evidence log with each
milestone commit, and write a trial plan before any change the user will experience goes on the phone.

Non-negotiable (PRD §6):
- Never recommend, calculate or automate insulin doses. Prompts never suggest taking insulin.
- Zukka is the safety app; never modify it. Attention does not own low, urgent or stale alarms.
- `Packages/AttentionReplay` (C-v1) stays fingerprint-identical. Policy changes ship as a new named version.
- No credentials, raw health data or signing/device identifiers in Git. Personal data lives in `~/AttentionTrialData`.
- The trial is a read-only Nightscout follower. Notifications carry no glucose, dose or context.
- Install over the existing phone app; never delete it. Push only when the user says so.

Build, test and install: `Tools/AttentionTrial/README.md`.
