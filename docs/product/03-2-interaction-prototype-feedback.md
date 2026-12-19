# Product Spec — Chunk 3.2: Interaction Prototype Feedback

**Status:** Draft — validated in a fake-data simulator prototype on 2026-08-28  
**Parent spec:** `PRODUCT_SPEC.md`

This document captures decisions from direct simulator evaluation. It does not authorise production data writes, notification scheduling, Live Activity changes, or changes to xDrip/Zukka core safety behaviour.

## Confirmed interaction direction

### Surface hierarchy

- The Lock Screen is the preferred routine quick-entry surface.
- The in-app action surface remains available but should be compact and secondary to glucose information.
- Large full-screen action buttons were useful for evaluating flows, but are not the intended everyday in-app layout.

### `Ate`

- One tap records the essential event.
- The immediate follow-up should be a simple green tick and **Recorded**, without repeating `Ate` as a second large heading.
- `Done` belongs at the top-right; `Undo` belongs at the top-left as the less-common correction action.
- `Add details` must open real optional controls, not dismiss the confirmation. The current prototype contains optional size, time and note fields.

### Exercise

- `Earlier` requires editable start and end date/time controls.
- A live Exercise state must show elapsed duration and an explicit `Stop` action.
- Type remains optional: Cardio / Strength / Mixed.

### Recorded insulin

- The amount-entry state may include a **Time** correction.
- Once logged, the amount editor disappears and becomes a read-only green-tick confirmation: **Logged {amount}**.
- The user must select **Edit** before changing an existing logged amount.
- `Undo` remains available as a correction action.

### Attention notification and Live Activity

- Routine quick capture is **Ate**, **Exercise** and **Insulin**. They are distinct user-configurable system controls; their purpose is to open the corresponding safe entry flow, never to silently write a health event.
- The Lock Screen’s fixed control area has room for only two controls. The selected default is **Ate** and **Insulin**; Exercise remains available in Control Center and in the app.
- Keep attention surfaces focused on context. The default action set is **Open** and **Remind 10m**, where Open deep-links into the app's attention/insulin entry flow.
- Put **No insulin** and longer reminder choices behind **More…**.
- The existing Zukka/xDrip notification and Live Activity surfaces are candidate future delivery surfaces, but this remains a UX prototype decision only.
- Any future Lock Screen interaction must follow iOS authentication/privacy constraints and must not permit silent insulin or health-context writes while the device remains locked.

## Open decisions before production wiring

- Which one or two actions should be offered as user-configurable Lock Screen controls.
- Exact behaviour after unlock for `Ate`, Exercise and Insulin.
- Timing vocabulary and backdating details for Exercise.
- The data model, canonical persistence path, Undo semantics and re-evaluation behaviour for all events.
- Replay-based episode rules and notification policy.

## Current implementation boundary

The app contains a DEBUG-only entry called **Attention prototype** in the existing Show/Hide settings screen. It uses fake local view state only and is excluded from release builds.
