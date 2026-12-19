# Product Spec — Chunk 3.3: Attention Context Data

**Status:** Draft — implementation boundary agreed on 2026-08-29  
**Parent spec:** `PRODUCT_SPEC.md`

> **2026-10-05 reconciliation:** The later user-approved V7 UX work includes
> configured Nightscout mirroring of labelled food/completed-exercise events.
> Preserve that work; the original local-only phase below is superseded for the
> V7 logging layer. The Attention Engine itself remains read-only and has no
> upload or treatment-write authority. See
> [current integration and sync decision](09-frozen-evaluation-and-v7-shadow-integration.md).

This section defines the persistence boundary for manual `Ate` and Exercise context. It does not authorise dose recommendations, automatic insulin actions, replacement of xDrip safety alerts, or attention notifications.

## Decision

`Ate` and Exercise are **Attention context events**, not xDrip treatment entries.

- Recorded insulin continues to use xDrip's existing canonical `TreatmentEntry` path.
- Fast and long-acting insulin are distinct treatment records. Long-acting
  injections must never reuse the existing `Basal` record, which means a pump
  temporary basal rate plus duration.
- `Ate` must not be represented as carbohydrate treatment data: the event means that food was eaten, not that a carbohydrate quantity is known.
- Exercise must not be represented as an insulin, carbohydrate or arbitrary-duration treatment entry.
- The Attention Engine may consume these records as context, but must not infer physiological truth or a recommended dose from them.

## Minimum record shape

Each context event needs:

- stable identifier;
- kind: `ate` or `exercise`;
- `occurredAt` and immutable `recordedAt` timestamps;
- optional `updatedAt` and deletion/undo state;
- optional, explicitly user-entered enrichment only.

`Ate` enrichment: meal size and note.

Exercise enrichment: optional activity kind, start time, end time and active/completed state.

The original record remains useful even if none of its optional fields are supplied.

## Correction contract

- Undo and correction are explicit user actions; do not silently deduplicate nearby events.
- Editing `occurredAt`, ending an active exercise, or undoing an event must leave an auditable record of the current state.
- When the Attention Engine exists, each create/edit/undo/end event triggers immediate re-evaluation. Until then, context records are stored only; they do not change alerts.

## Current in-app entry

- Home includes one compact **New treatment** control, which opens the unified
  explicit manual-entry form. It does not record an event by itself.
- Active Ate events appear in the in-app Treatments timeline with a distinct
  food icon. They remain local context, not carbohydrate treatment data, and
  can be removed there without a Nightscout deletion.
- **Fast insulin** requires a manually entered positive amount and an explicit
  **Log** action. That action writes the established canonical
  insulin treatment record and queues its normal Nightscout sync; no quick
  control supplies, calculates or recommends an amount.
- The unified form may offer user-chosen amount shortcuts that only fill the
  editable amount field. They never log, calculate or recommend a dose.
- Fast-insulin product is a user-declared setting with dated local change and
  dose-product histories. It is descriptive context only and currently does
  not alter dose entry, existing safety behaviour, or Nightscout treatments.
- The standard New Treatment screen presents Ate, Exercise, fast insulin,
  long insulin and BG check in one explicit manual-entry form. One shared
  event time applies to food and insulin, and is the Exercise start time.
  Active leaves Exercise active; Done ends the active Exercise or records
  one completed at the time of logging. Food and exercise are never
  converted into numeric carbohydrate or duration fields.
- These context events are currently local-only and do not affect existing
  xDrip/Zukka notifications, alerts or safety behaviour.

## Integration sequence

1. Reuse the existing xDrip insulin form for the only canonical insulin write path.
2. Add a separate local context-event store with migration and focused tests.
3. Connect Ate and Exercise UI to that store, with no attention-notification behaviour yet.
4. Add deterministic episode evaluation and replay validation before enabling experimental attention notifications.

## Foundation architecture — pass 1

The feature is being separated along project-owned seams before its storage or
policy behaviour changes:

- **Domain:** `AttentionContextEvent` and the `AttentionContextRepository`
  contract contain no UIKit, SwiftUI, Core Data, Nightscout or alert behaviour.
- **Application:** `AttentionContextService` owns create, correction, undo and
  query operations. Screens use this service rather than a storage singleton.
- **Infrastructure:** the current `AttentionContextStore` is only the
  UserDefaults-backed repository adapter. It deliberately retains its existing
  on-device format in this pass.

This is a source-level boundary within the existing app target, not yet a
separate framework target. It keeps the current behaviour unchanged while
allowing the next pass to replace persistence behind one interface and test
the application operations with an in-memory repository.

## Data integrity — pass 2

The first on-device implementation now uses a versioned payload (`v2`) rather
than an unversioned array. On first read it migrates the prior local `v1`
array, preserving each event and assigning its immutable `recordedAt` value as
the initial `updatedAt` audit timestamp. The old payload is removed only after
the new version is stored.

Storage health is explicit. Invalid data, a future schema version, migration
failure, or write failure produces an unavailable state through the repository
and application service; it is not silently converted into an empty context
history. The current UI does not yet present that state, but a future policy
must treat it as unknown context rather than as evidence that no event occurred.

Focused tests cover v1 migration, corrupt-data handling, injected in-memory
storage, and the application service's unavailable-storage path. No personal
health data is used in these tests.

## Sync and privacy

The first store is local to xDrip. It must not upload personal context to Nightscout or any other service until an explicit sync contract, retention behaviour and user controls have been agreed.

## Insulin interoperability

- Fast insulin is stored and uploaded with Nightscout's established insulin
  field and `Bolus` event type.
- A manually logged long-acting injection is stored separately and uploaded
  with the insulin amount plus the explicit `Long Acting Insulin` event type.
- xDrip must not put long-acting injections into its fast-insulin chart-marker
  path or describe them as a pump basal rate.
- Nightscout does not define a universal, pump-independent long-acting event
  type. Before treating these records as input to any future attention or
  insulin-activity logic, validate the exact Nightscout/APS consumer setup and
  its interpretation of the custom event type.
