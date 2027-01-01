# V7 Attention Trial build

> Product docs: [PRD](../../docs/attention/PRD.md) · [Roadmap](../../docs/attention/ROADMAP.md) ·
> [Decisions](../../docs/attention/DECISIONS.md) · [Process](../../docs/attention/PROCESS.md).
> This file is the build guide and the dated evidence log for each build.

Build tooling for a separate personal companion with **Attention prompts off by
default**, not a Zukka replacement. This checkout retains the V7 logging/UI work. Ordinary builds keep
their existing identity; these commands explicitly select the trial configuration.

## Build and checks

From the repository root:

```sh
bash Tools/AttentionTrial/build.sh simulator
ATTENTION_TRIAL_SIMULATOR=<existing-simulator-udid> bash Tools/AttentionTrial/build.sh test
bash Tools/AttentionTrial/build.sh unsigned-device
ATTENTION_TRIAL_TEAM=<your-development-team> bash Tools/AttentionTrial/build.sh device
python3 Tools/AttentionTrial/verify_bundle.py /path/to/xdrip.app
```

Use the existing Xcode installation. Build output defaults to
`/private/tmp/xdripswift-attention-trial`; override `ATTENTION_TRIAL_BUILD_DIR`
to use a separate phone build directory. An unsigned device build only checks
compilation: it **cannot be installed**. The signed command does not create
certificates/profiles, register devices, change account permissions or install.
Do not assume the repository's default developer team belongs to this user.

## Free Apple account variant

The user selected trying a Personal Team installation before deciding on paid
membership. Select the free variant explicitly; normal V7 and standard trial
builds are unchanged:

```sh
ATTENTION_TRIAL_VARIANT=free bash Tools/AttentionTrial/build.sh simulator
ATTENTION_TRIAL_VARIANT=free ATTENTION_TRIAL_SIMULATOR=<existing-simulator-udid> bash Tools/AttentionTrial/build.sh test
ATTENTION_TRIAL_VARIANT=free ATTENTION_TRIAL_BUILD_DIR=/private/tmp/attention-trial-free-device bash Tools/AttentionTrial/build.sh unsigned-device
ATTENTION_TRIAL_VARIANT=free ATTENTION_TRIAL_TEAM=<your-personal-team-id> bash Tools/AttentionTrial/build.sh device
```

This uses `Config/AttentionTrialFree.xcconfig`, overriding only the main app's
entitlements to remove NFC. NFC session creation is also guarded in code, with
an explanatory message instead of implying that the phone lacks NFC hardware.
HealthKit, isolated App Groups, both iOS extensions, V7 logging and the
frozen engine remain. The free phone trial excludes the Watch app and its
complication using Xcode's explicit dependency and build-phase filename filters;
the standard trial and normal V7 retain their Watch targets. This avoids requiring
a registered Watch for the phone trial. Verify free products with:

```sh
python3 Tools/AttentionTrial/verify_bundle.py /path/to/xdrip.app --phone-only
```

The free/standard trial identity is the same for a given
team. The build label does not prove the actual signing account or readiness.
Changing Apple teams later can change identity/storage and needs a deliberate
data-preserving migration; do not delete the trial to renew it.

Apple's [current capability table](https://developer.apple.com/help/account/reference/supported-capabilities-ios)
lists HealthKit and App Groups for free accounts, but not NFC, APNs push or Time
Sensitive Notifications. Those latter notification entitlements are not in this
trial. Ordinary local notifications/actions do not require an APNs server; the
frozen engine has no delivery side effects; the optional trial adapter handles
notifications only after explicit opt-in. Background modes being
available is not proof of reliable background execution.

Personal Team profiles [expire after seven days](https://developer.apple.com/help/account/basics/about-your-developer-account),
requiring rebuilding/reinstalling from the Mac. No TestFlight distribution. The
existing Zukka App Store installation and its settings are independent.

Builds never enroll an account, purchase membership or enable automatic
provisioning. Signed builds now require an explicit team even for the standard
variant. Actual Personal Team provisioning and each embedded extension must be
verified with the user's signed-in Apple Account and connected phone before
claiming a working phone installation.

The app links `Packages/AttentionReplay`, an immutable fingerprint-checked
distribution of frozen C-v1. The original research checkout is not a build
dependency. Hash checks run on every app build, including builds from Xcode.
Package tests and trial packaging tests use only synthetic/public fixtures.

## Isolation

- App: `com.<team>.xdripswift.attentiontrial`, labelled **Attention Trial**.
- Widgets, Watch app and notification extension have that app's identity prefix.
- App groups are trial-specific, not the original Loop/Trio groups. Entitlements
  use the same build-selected group values as Info.plist.
- The URL scheme is `xdrip-attention-trial`, including the existing widget link.
- Existing `DISABLE_LOOP_SHARE` support blocks outward OS-AID sharing.
- No credentials/settings/backups are copied from another installation.
- No sensor pairing, live source, uploads or notifications are enabled by these
  scripts. The phone's existing Zukka install is never modified.

The app still contains upstream xDrip alert machinery. "Attention notifications
off" means the experimental engine is silent, **not** that every existing xDrip
alert is disabled. Review both apps' settings explicitly before connecting live
data. No settings are silently changed to avoid duplicates.

## Before one-app logging or a daily-use trial

1. Resolve signing/install with the user's Apple development setup; connect and
   trust the physical phone. Verify signed entitlements and actual bundle identity.
2. Keep Zukka's current sensor connection and safety alerts. Select a verified
   follower source for this companion, not a second direct sensor pairing.
   The historical replay connection is not a live follower configuration.
3. Confirm readings are fresh in the foreground, while locked/backgrounded, and
   after restart/network interruption. Do not claim reliable background delivery
   from simulator tests. The current shadow journal uses complete file protection;
   locked-device access/failure recovery must be checked before a continuous trial.
   The recorder now buffers observations in memory while protected data is
   unavailable and flushes after unlock. It preserves complete file protection;
   pending observations are not durable and can be lost if the process ends.
4. Confirm treatment write access separately. The historical read-only token is
   unsuitable for uploads. Preserve the approved Ate/Exercise sync work, but prove
   upload/round-trip identity and retry/edit behaviour before asking the user to
   rely on logging solely here. Do not submit fake health events to real Nightscout.
5. Confirm the existing upstream IOB model where applicable; do not guess it.
6. The optional Attention notification adapter and Open-to-logging action are
   implemented; visible OS interaction verification remains pending. Short
   reminders are roadmap M2. Existing alert settings stay untouched.

## Optional Attention delivery — 2026-10-28

Treatments → waveform exposes the default-off opt-in and scheduling/permission
status. An explicit **Send clearly labelled setup test** action exercises iOS
notifications without enabling live prompts or adding health records. Open uses
authentication and enters the existing quick logger; it never records treatment
automatically. Live notifications contain no glucose, dose or context payload.

`AttentionNotificationDelivery.swift` owns isolated request IDs, opt-in, attempt
deduplication, permission checks and cancellation. The runtime publishes new live
evidence only; journal restore has no delivery side effects. Narrow upstream hooks
register the category alongside core alerts and route only Attention identifiers.
No global notification removal, policy changes or core-alert settings changes.

39 targeted simulator tests and 11 packaging checks passed. Signed phone install,
launch, history preservation and continued recording were verified. The Mac lock
blocked visual banner/Open validation; do not mark this device interaction verified
until that check passes. Live opt-in remains off. Scheduling success means submitted
to iOS, not confirmed display; cancellation needs the app to be running. An attempted
decision is not retried automatically, even on a scheduling error, to avoid replay
duplicates; a later new decision can try again. Current plan and gates:
[docs/attention/ROADMAP.md](../../docs/attention/ROADMAP.md).

## Reminders (roadmap M2) — 2026-12-19

A live Attention prompt now offers **Remind in 10 min** beside Open. It runs in the
background (no unlock, no foreground launch), records nothing and creates no health
event. It schedules one OS-owned 10 minute notification, so the backstop holds while
the app is suspended. The 10 minutes is the existing UX choice, not a clinical threshold.

- **Bounded:** reminder notifications offer Open only. A reminder cannot be re-reminded.
  Setup tests and superseded prompts cannot create reminders.
- **Wording:** generic and explicit that it is not a fresh assessment, because a pending
  reminder cannot be cancelled while iOS has the app suspended.
- **Cancelled only by fresh, reliable evidence of convincing recovery** (resolved, resolve
  decision or no episode) while the app runs. Tentative improvement does not cancel it,
  and stale or unreliable data is unknown, never recovery.
- **Superseded** by any newer engine prompt, which covers worsening during the wait.
  The frozen engine is unchanged and unaware of reminders.
- **Persisted:** the pending reminder survives app restarts; an expired one is cleared at launch.
  Opting out of Attention notifications cancels it.

Verified with fake-clock/fake-transport tests only (26 delivery tests). Real iOS behaviour
(the background action running while locked, banner display, firing after 10 minutes) needs a
physical-phone check and is **not yet verified**. Reminders stay off unless the existing
opt-in is enabled.

## Alert plan for the phone trial — 2026-12-19 (proposal, nothing changed)

Why this exists: the trial app contains the full upstream xDrip alarm system **and** the
Attention layer, and Zukka runs separately as the safety app. They are three notification
sources with no automatic de-duplication. The roadmap lists "notification overlap checked"
under M4 and an explicit alert-ownership decision under M5. This plan is the interim
arrangement for the trial. It is a proposal for the user to approve; no setting has been changed.

### What can actually overlap

The frozen C-v1 engine opens an Attention episode only on a **persistent high or sustained
rise** (named engineering hypotheses, not clinical policy: above 180 for 15 minutes, or a rise
of 1 mg/dL/min from above 140; the longer-wait variant uses 25 minutes). It never prompts on a
low; it only remembers a recent low so a recovering high is not called resolved too early.

| xDrip alert in the trial app | Overlap with Attention prompts |
| --- | --- |
| Very low, Low | None. Attention is silent on lows. Duplicates Zukka only. |
| High | **Yes.** Fires at the threshold; an Attention prompt can follow 15+ minutes into the same episode. |
| Very high | **Yes**, same situation at a higher threshold. |
| Fast rise | **Yes.** Close to the engine's sustained-rise trigger. |
| Fast drop | None with Attention. Duplicates Zukka only. |
| Missed reading, sensor/transmitter, battery, calibration, sensor ending | None. |

Note a pending Attention reminder (roadmap M2) is a further notification about the same episode.

### Proposed arrangement while Zukka is the safety app

1. **Zukka keeps everything:** sensor connection, low/urgent-low, high and missed-reading alarms.
2. **In the Attention Trial app, turn off High, Very high and Fast rise.** Otherwise one high
   produces an alarm, a prompt and a reminder, and the trial cannot show whether Attention
   reduces interruptions, which is its purpose.
3. **Low, Very low and Fast drop in the trial:** the user's choice. They cannot clash with
   Attention but would duplicate Zukka's alarms.
4. **Leave sensor/transmitter, battery, calibration, and missed-reading alerts** off or on as
   the user prefers; they are independent of Attention.
5. **Do not rely on the trial for high-glucose alarms until M5.** Switching the trial's high
   alarms off means Attention prompts, which are delayed by design, are the only high-related
   notification there. Zukka's High alarm still covers the user.
6. Record each change made, and when, in the roadmap so M4's usefulness review knows which
   notifications existed during the trial.

### Later (M5)

If the trial succeeds and the user decides to retire Zukka, Attention should become a proper
alert type inside xDrip's alert system, with one snooze, one set of thresholds and the existing
branded alarm notification. That is a deliberate change to the core alert code and needs its own
safety review. It is not part of the trial.

## One-app logging and reliable sync (roadmap M3) — 2026-12-21

Treatment upload already existed upstream (create, update, delete through the
main Nightscout settings). M3 fixes the cases where it could leave Nightscout
wrong, and says honestly whether a logged treatment has arrived.

Fixed in `NightscoutSyncManager` with `TreatmentSyncReliability.swift`:

- **Edit during an upload.** Upstream matched the reply against the edited
  record, found nothing and posted it again (a duplicate). The reply is now
  matched against what was sent; the server ID is kept and the edit is sent as
  an update.
- **Undo during an upload.** Upstream marked the deleted record as uploaded, so
  the DELETE was never sent and the record stayed on Nightscout. It now keeps
  the server ID and sends the deletion.
- **Edit during an update.** A second edit made while a PUT is in flight is no
  longer marked as sent.
- **Lost reply.** A POST without a usable reply is recorded in a persisted
  ledger and never posted blindly again. The next sync asks Nightscout for a
  record at that time (±1 s): if it is there, its ID is adopted; only if
  Nightscout confirms it is missing is it posted again. A failed lookup leaves
  it waiting. An undo is applied to the found record; an undo of a record that
  never arrived needs nothing.
- New treatments get permanent Core Data IDs at save (the same fix upstream
  already uses for Bluetooth peripherals), so the ledger can recognise them.

Quick logger: Long insulin is stored as upstream's basal injection, which needs
the insulin's name. The rebase left this out, so a long-insulin log failed
silently. There is now a name field (prefilled with the last one), and every
entry is checked before anything is saved, so a log is never half-written.

Status line (quick logger after Log, and the Attention screen): one of *upload
off*, *nothing waiting*, *confirmed by Nightscout*, *n waiting*, *last attempt
failed, will retry*, or *refused: the token needs write access* (HTTP 401/403).
No glucose, dose or advice.

Evidence: `TreatmentSyncReliabilityTests` (21 tests) runs create, edit, undo,
lost-request, lost-reply, retry, restart and duplicate cases against an
in-memory Nightscout that stores the real upload body and answers in
Nightscout's JSON shape. It drives the reconciler in the sync manager's order,
not the manager's networking itself. The trial suite (`build.sh test`, now
including these tests) passes; normal and trial simulator builds succeed; the
frozen engine and packaging checks pass. In the simulator a long-insulin log
with a name saved and showed "Nightscout upload is off".
`BasalInjectionTests` has two upstream BG Check date failures that also fail on
the previous commit; they are not part of the trial suite.

Not verified: a real Nightscout round trip. That needs a write-enabled token and
the user's explicit go-ahead, and must use a real treatment, never a fake one.
Ate/Exercise context mirroring is unchanged.

## Phone install on the new Mac — 2026-12-21

Installed over the existing Attention Trial on the user's iPhone (6.3.1 → 7.3.0,
same bundle ID, so the journal is kept). Free Personal Team signing; the profile
expires 2026-12-28. The new Mac needed Apple's WWDR G3 intermediate certificate
before the development certificate was valid. `build.sh device` now takes
`ATTENTION_TRIAL_DEVICE=<phone UDID>` and passes `-allowProvisioningUpdates`, so
Xcode registers the phone and creates the free profile. The user trusted the new
developer certificate on the phone; the app launches. Notifications, alert
changes and a Nightscout round trip are not yet verified on the phone.

Alert decision (user, 2026-12-21): every xDrip alarm in the trial app is
disabled, lows included. Zukka owns all glucose alarms. Attention prompts are
separate from xDrip alarms and are unaffected; they remain opt-in.

## Phone provisioning — 2026-10-28

The phone is paired with Developer Mode enabled. With explicit user authorization,
Xcode created an Apple Development identity for their Personal Team. The initial
signed build was blocked by Watch complication provisioning because there was no
registered Watch. The free variant now packages only the phone and its two iOS
extensions. The 11 packaging checks pass, including rejection of a missing iOS
extension or an accidentally embedded Watch in phone-only mode. Phone build and
installation results are recorded in the product milestone document. The signed
phone build subsequently passed, with signature and isolated entitlement checks
for the app and both iOS extensions. Installation on the connected phone
succeeded. First launch was denied by iOS; after the user completed developer
trust, the retry launched successfully and a subsequent device process check
confirmed the installed app and widget were running. The user subsequently
configured the Nightscout follower; private journal checks verified live glucose,
recorded-insulin context, and history preservation after an app restart.

An initial lock/unlock check exposed stalled recording. The recovery fix keeps
complete file protection, buffers available observations in memory while locked,
and flushes after unlock. All 16 targeted runtime tests and 11 packaging checks
pass. A second physical cycle confirmed the journal remained unreadable while
locked, background glucose observations were saved after unlock, the previous
history was retained, and recording resumed in the same process. This is one
verified cycle, not proof of sustained background reliability. Pending memory
observations can be lost if iOS terminates the app before unlock.
Profiles expire on 4 November 2026. A fresh phone-only simulator build was
installed, launched and visually verified with the Free-account trial and
shadow-only labels. No live data or alerts were enabled.

Automatic provisioning was invoked explicitly for this authorized setup; the
reusable build script still does not register devices or manage accounts.

## Previous installation limitation — 2026-10-20

On 2026-10-20 the free variant passed 38 frozen engine tests, 10 packaging checks
and 85 focused simulator tests (no failures or skips). Its app and four embedded
bundles passed metadata isolation checks. The normal V7 build still resolves to
its original `.v7review` identity/entitlements and DEBUG flag. The free build was
installed/launched on the existing simulator and visually checked: V7 Treatments,
Free-account trial label, seven-day/NFC guidance, silent engine, retained history,
unavailable glucose and unknown IOB. No health records or source/alert settings
were changed. A free-profile phone installation has **not** yet been verified.

The initial device build failed because the disk ran out of space. Only its
temporary, regenerable 42 MB build folder was removed. Once available space
recovered, simulator validation and the sequential unsigned-device retry both
succeeded. The unsigned iPhone app and four embedded bundles also passed the
metadata isolation check; this does not verify signing or phone operation.
The user's physical phone is not yet discoverable, and an Apple Development
signing identity is not available. Connect/trust the phone and sign into the
user's own Apple Account in Xcode before provisioning; the repository's default
team is not evidence of user signing access. No enrollment or paid purchase is
needed for the proposed free route.

### Previous standard-trial verification (2026-10-05)

Simulator and unsigned iPhone compilation passed, as did the focused trial app,
frozen-package and packaging tests. The observer's cross-queue deadlock found
during the expanded test pass is fixed and regression-tested. Normal V7 build
identity/group values were also checked. After unlocking, the final trial build
was relaunched and visually checked: companion guidance, unknown/missing-input
state, all 18 synthetic results and retained history were present. No live
data source, model setting, treatment writes or alert delivery was enabled.

On 2026-10-05 no physical phone was discoverable and signing failed because local
development profiles for the trial app/extensions were absent. No automatic
provisioning was attempted. Build/test completion does not remove that blocker.
The user confirmed their separate Zukka app comes from the App Store. Its
publisher's signing access is not available to this project; the trial needs
its own authorized development setup, without altering that Zukka installation.

## Daily review and renewal warning (roadmap M4, first part) — 2026-12-22

The trial is a follower on a read-only Nightscout token. Treatments logged in the trial stay
on the phone as Attention context; treatments logged elsewhere reach it through Nightscout.
A Nightscout write round trip is not part of the trial.

What this adds:

- **Prompt outcome log.** Each Attention notification now records what happened to it: sent
  (notify or escalate), could not send, withdrawn because the episode ended, opened, swiped
  away, reminder scheduled, reminder cancelled, reminder opened, setup test. Times and outcomes
  only, with no glucose, dose or context. Kept in UserDefaults (`attentionPromptLog.v1`, bounded
  to 2,000 entries) so outcomes that arrive while the phone is locked are kept. Live prompt and
  reminder categories now use `customDismissAction`, so a swipe-away is reported.
- **Daily review screen** (Attention Engine → Daily review). For each of the last 14 days:
  hours the engine was demonstrably running (inputs no more than 15 minutes apart), longest
  gap, readings received, episodes started, how often the engine wanted to prompt (and how
  many overnight, 23:00–07:00), and what happened to prompts actually sent. Decisions are
  recomputed by replaying the retained journal through the frozen engine, so no second record
  of decisions is stored. Days with no observations say so; unmonitored time is unknown, never
  shown as fine.
- **Setup test offers Open only.** It used to show a Remind button that could never schedule
  a reminder.
- **Renewal warning.** The app reads its own provisioning profile's expiry, shows it in the
  Attention screens and schedules notifications two days and one day before. No effect in
  builds without a profile.
- **`review/review-phone.sh`.** Copies the trial's data off a connected, unlocked phone into
  `~/AttentionTrialData/pull-<time>` (owner-only, outside Git), replays it through the frozen
  engine and writes `replay.txt` and `prompt-log.json` there. It refuses to write inside the
  repository. Findings from those files stay in local notes, not in Git.

Checks: trial suite 156 passed, 2 skipped, 0 failed (13 new tests in
`AttentionDailyReviewTests`); frozen engine verified; packaging and phone bundle checks pass;
free-account device build signed for JGG6DFVUTW and installed over the existing app (profile
still expires 2026-12-28 21:43 UTC). Review screen checked in the simulator with a copy of the
phone's journal.

Still open for M4: a few more nights of background reliability on the phone; deciding what to
do about repeat overnight prompts (the frozen C-v1 timing cannot be retuned; a change would be
a new named policy with its own evidence); battery and reboot checks.

## C-v2 prompt rules (new named policy) — 2026-12-22

Prompts now come from **C-v2** (`Packages/AttentionPolicyV2`, policy `C-v2-insulin-hold-projection`).
Frozen C-v1 (`Packages/AttentionReplay`) is untouched, still fingerprint-verified on every build,
and is replayed on the same journal in the daily review ("Old rules (C-v1) would have") for comparison
only. C-v1 never sends anything. `AttentionFrozenShadow.swift` is the only app file that imports it.

C-v2 uses only *when* insulin was logged, never the amount, IOB or carbs, and never suggests insulin:

- **Untreated high** (no insulin in 4 h): first prompt after 15 min above the boundary, then repeats every
  45 min while any reading is above it. A brief dip no longer restarts the clock.
- **After logged insulin**: 45 min with no worsening or repeat prompts (an explicit Remind-in-10 still fires).
  After that, worsening prompts resume. One check at 2 h: still above the boundary and not clearly falling
  means a prompt. Then 90 min repeats, back to 45 min once the insulin is over 4 h old.
- A repeat can be deferred while the 30-min trend is clearly heading back below the boundary. The deferral is
  bounded to 60 min and can't be renewed.

The values were chosen by local replay against the owner's history. The history and results stay in
`~/AttentionTrialData` and are not in Git. This is engineering evidence from one person's data, not clinical
validation. The live trial is the next check.

Checks: `swift test --package-path Packages/AttentionPolicyV2` (synthetic cases, run by `build.sh test`), plus
app tests showing the live delivery uses C-v2 repeat timing and that the journal identity is unchanged, so
existing on-device history keeps loading.

Tools:
- `review/fetch-nightscout-history.py`: read-only. You type the address and token yourself, and the token is
  hidden and never saved. It saves glucose and rapid-insulin *times* only to a new owner-only folder outside
  Git.

## Context-store deadlock fix and first trial review — 2027-01-01

The first C-v2 trial ended after about a day. `AttentionContextStore.update` posted
`.attentionContextDidChange` while holding its non-recursive `NSLock`. Observers run
synchronously and read the store (the Exercise banner, and the Nightscout context sync), so
the main thread waited on itself and iOS killed the app: first when Ate was logged from the
quick logger, then on every launch through the pending context sync. The notification is now
posted after the lock is released. `testContextChangeObserverCanReadStoreWithoutDeadlock`
covers it: with the old code it hangs; with the fix it passes.

`review/review-phone.sh` now compiles the replay as `main.swift`; it had stopped before the
replay step.

Checks: trial suite 163 tests, 161 passed, 2 skipped, 0 failed; frozen engine verified; C-v2
package tests pass; phone-only bundle check passes. The free device build was installed over the
existing app (new profile expires 2027-01-08). Trial results and the next steps are in
`docs/attention/trials/2026-12-c-v2.md` and the roadmap.

## Follower treatment sync (R16) and day-1 check — 2027-01-01

In follower mode, insulin logged in another app reached the trial only when the trial was opened.
`syncWithNightscout` aborts while backgrounded unless forced. The CGM reading path forces it on
every new reading (`syncAllWithNightscout`), but the follower path (`followerInfoReceived`) only
uploaded readings. Follower readings now force the same sync, so treatments download with them. This
reads from Nightscout; the existing upload steps are unchanged. There is no unit-test seam for
`followerInfoReceived`; the day-1 check measures the real arrival delay on the phone.

`review/review-phone.sh` now also copies this app's crash logs into `crashes/` and decodes the prompt log
with plistlib (the dotted key broke `plutil`). `review/day1-check.py <pull> <install time>` prints
PASS/WATCH/FAIL for app alive, coverage and insulin arrival. Run against the first trial's pull, it fails
all three, as it should.

Checks: trial suite 163 tests, 161 passed, 2 skipped; frozen engine verified; C-v2 package tests and
11 packaging checks pass; phone-only bundle check passes; installed over the existing app.
