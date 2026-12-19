# Frozen evaluation and V7 shadow integration

**2026-10-05 — C-v1 evaluated once on validation and holdout; V7 integration
built, automated tests passed, and visual replay/restart checks completed on
the original simulator.**

## Preserve the UX work and reconcile the sync decision

Review of **Attention-management UX** (thread
`01a02b40-804d-79d0-91f9-26d8904ccff9`) confirmed an intentional user decision:
food/exercise should sync where Nightscout supports the representation, followed
by explicit approval to implement it. The user reconfirmed in this engine chat
that they do not want that progress lost and requested review before changes.

The V7 logging/UI and existing configured sync are preserved. Older local-only
wording describes the earlier implementation phase, not the later V7 UX choice.
Food remains a labelled event, not invented numeric carbs; only explicitly
completed exercise has a recorded duration. This does not authorize the engine
to upload research observations or change treatments. It does not authorize
enabling Nightscout, changing credentials, or submitting test health events.
No such setting/write was made by this integration.

## Pre-registration and unseen evaluation

`Tools/AttentionReplay/frozen-c-v1.json` freezes C's exact configuration, source
fingerprints, comparator A, and research regression gates before validation
values were opened. C retains the shorter-wait settings rather than choosing
the smallest development prompt count. No rules/constants were changed after
the freeze. The harness refuses a changed configuration/source or overwriting
a prior partition attempt; holdout requires validation gates to pass first.

The strict server-current-version insulin-availability arm is primary. The
event-time arm is explicitly optimistic sensitivity only. Prior partitions
warm the same engine; only the named partition is scored. Reference matching
can retain prompts in the previous 30 minutes without counting those prompts
as new interruptions. Cold boundary reference windows remain a limitation.

Pre-registered research gates:

1. No newly unmatched sustained higher-band window versus A.
2. No higher-band first-related-prompt delay beyond the existing improvement
   confirmation duration versus A.
3. Falling-at-prompt count does not increase.
4. No newly quiet high-band window censored by gap/end instead of observed exit.

Validation passed, then the unchanged candidate was evaluated on holdout, which
also passed. Counts, exact windows/timing, source snapshots and all personal
findings remain in the ignored private import folder. These are research
regression checks, **not clinical qualification**. Neither cohort supplies
measured user burden, actual Zukka notifications, unlogged actions, or observed
IOB. Do not describe these results as IOB-aware validation. Both partitions are
now spent; later policy fitting must not relabel them as untouched evidence.

## V7 integration architecture

**Packaging update:** milestone [10](10-phone-companion-build.md) replaces the
initial sibling dependency below with a byte-verified immutable V7 distribution
of the same frozen package. The original research freeze is unchanged.

The existing `review/v7-ui` checkout keeps its UI and logging edits. Its app
target references the **same** local Swift package in the research checkout,
not a copied reducer. This sibling checkout dependency is deliberate for local
development; packaging for device distribution must first consolidate the
package into the V7 tree without creating a second source of truth.

`AttentionShadowRuntime` is a read-only adapter and device-local journal:

- C-v1 retains Active/Resolving/Resolved and Quiet/Notify/Escalate/Resolve.
- Current inputs become available when this session observes them. Backdated
  logs/edits do not rewrite earlier hypothetical decisions.
- Canonical positive fast-insulin records supply timing, never quantities to
  the engine. Long-acting records do not become fast-insulin evidence.
- Missing/deleted known recent insulin records are reconciled as retractions
  only after a successful store read. A failed context store pauses inference.
- A dedicated read-only Core Data context fetches persisted inputs; no source
  store is written. A glucose correction pauses the research session for review
  rather than silently recomputing past decisions.
- An append-only event journal restores the deterministic engine across app
  launches, retains at most 10,000 events, and pauses at capacity rather than
  silently changing episode identity. Corruption/wrong policy/storage failure
  preserves the existing file and does not masquerade as empty history.
- The journal is in application support with complete file protection and is
  excluded from backup. The view shows up to 100 decision/reason transitions.
- Debug recording starts at application setup and reacts to saved data,
  context changes, foregrounding and active-app minute checks. It does not add
  background execution, notifications, OS reminder scheduling or alert writes.
- Context notifications defer their read until the existing store releases
  its write lock, avoiding re-entrant reads during logging.

The old observation/debug history is preserved separately. Synthetic scenarios
run in memory without writing fake readings/treatments into any live store.

## Upstream IOB, not a second calculator

Backported the upstream 7.1.1 `TherapyMetrics.swift` and
`TherapyMetricsManager.swift` from
`c268542e64626c564e626658fa9a6b90a059ada4`. Formulas, presets, source ownership,
expiry/unavailability rules and copyright/license text are retained. The unused
chart-coordinate scale type is omitted because this older V7 checkout does not
have its chart constants. New chart curves, COB UI and other upstream changes
are not enabled. The source includes upstream COB support, but the Attention
surface consumes IOB only.

The application coordinator supplies the existing configured external AID
status to the provider. A missing external source must not silently switch to a
local estimate. For local IOB, the debug screen requires explicit confirmation
of the phone's insulin-model preset; it does not guess from imported amounts.

IOB is shown with its source and reference time **alongside**, not as a new input
to, the frozen C-v1 policy. Using its magnitude/phase to change attention would
be a new policy version requiring separate tests/evidence. This integration
does not recommend insulin or infer dose adequacy. It does not reconstruct IOB
into the already-frozen historical comparison.

## Verification

- Before unseen access: 38 Swift engine tests and 54 Python import/evaluation
  tests passed; the freeze was then created and verified for both partitions.
- Six focused app tests passed, covering deterministic synthetic replay,
  journal restore/corruption, mismatched policy and missing/stale upstream IOB.
  Xcode executed these on its test clone of iPhone 17.
- The Debug simulator build succeeded. It was then installed without uninstalling
  or resetting data on the original iPhone 17 simulator
  (`0BDCAEF1-0A84-4BCC-A8F5-A3C89DBDDF75`). Launch succeeded for
  `com.RNX44PP998.xdripswift.v7review` (xDrip V7 Review).
- After the user unlocked the Mac, visual navigation was verified in V7 Review:
  Treatments → blue waveform → Attention Engine. With no fresh CGM observations,
  the surface showed Quiet, no episode, and an explicit unavailable/stale-data
  reason. IOB remained unknown with its model unconfirmed; no model was selected.
- The in-app frozen C-v1 replay rendered results for all 18 synthetic scenarios.
  These were in-memory replays, not fake glucose/treatment writes. The treatments
  list remained empty for the displayed date after replay and restart.
- V7 Review was terminated and relaunched on the same original simulator without
  uninstalling or resetting data. The engine screen reopened, its journal count
  continued rather than resetting, and the original retained Quiet decision
  remained visible. Synthetic result rows did not persist into the live journal.
  These checks complement the automated journal restoration test; they do not
  establish behaviour with a connected CGM or on a physical phone.
- Private input/results remain ignored and untracked; no personal exports or
  credentials were added to Git. Both worktrees retain their existing UX edits.

Remaining before a phone trial: confirm the matching local insulin-model
setting where applicable, consolidate the package for the
V7 device build and verify signing/install. Real notifications stay disabled;
Zukka remains the user's independent safety app.
