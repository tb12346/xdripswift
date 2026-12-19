# Local historical replay import contract

**Scope update, 2026-10-03:** this document describes the existing in-app preview.
The separately approved offline research workflow can retain private normalized
history and reports locally and does not require CSV or Simulator interaction.
Its current contract is [offline Attention replay](06-offline-attention-replay.md).
This does not change the in-app preview's behavior or enable a live policy.

**Status:** DEBUG-only in-memory local preview. No persisted historical import,
upload, policy selection, treatment recommendation, notification or automatic
action is enabled by this document or the corresponding DEBUG screen.

## Purpose

Historical data can eventually help compare a *previously selected* synthetic
candidate policy with real-world trajectories. It must not be used to infer a
dose, claim clinical validation, change xDrip safety alerts or silently enable
an Attention policy.

The current implementation allows the user to select one local text/CSV file
from the DEBUG screen. It validates the narrow schema in memory and returns
aggregate row/context counts. It does not retain file name, URL or raw text.
Timestamp/value pairs remain in memory only for the lifetime of the open DEBUG
view so that a manually entered provisional candidate can be run locally. They
are never displayed, persisted, uploaded or passed to the live engine.

The user must explicitly press **Run selected candidate locally** after all
candidate fields have been entered. The result is aggregate hypothetical
decision counts and a final lifecycle only; it shows no individual readings,
timestamps or labels. Changing a candidate after a run marks the result stale
until it is rerun. The preview has a visible **Discard preview** control.

## Future local-file boundary

If the user explicitly opts in to a later preview, the file must:

- stay on the device, under `PrivateHealthData/`, which is ignored by Git;
- be selected by the user for that specific preview;
- be read only into memory for the preview, with no Nightscout, network,
  analytics, cloud, notification or Live Activity path;
- be removable by the user after review; and
- never be copied into fixtures, documentation, screenshots or commits.

A failed, unreadable, malformed or schema-incompatible import is unknown data,
not a no-event conclusion. Preview validation rejects the entire file; it does
not retain a partial historical record.

The preview also reports aggregate file-quality facts only: whether rows arrived
in chronological order and how many distinct positive sample intervals occur.
It rejects duplicate instants to avoid ambiguous replay ordering. These checks
never create timing evidence, episode evidence, or a policy value.

## Draft v1 schema

The proposed CSV header is exactly:

`timestamp,glucose_mgdl,recorded_context`

`timestamp` will require an unambiguous ISO-8601 instant. `glucose_mgdl` is a
historical observation only; it does not select a threshold or create an
episode. `recorded_context` will be optional symbolic context only, using
`ate`, `fast_insulin`, or `active_exercise` when positively represented.

Empty, absent, malformed or conflicting context must remain **unknown**. It
must never become “no insulin,” “no food,” “no exercise,” treatment success,
resolution or a reason to interrupt.

The draft explicitly excludes insulin dose, carbohydrate amount, free-text
notes, identifiers, device metadata and all unrelated health fields. A file
with additional columns is rejected at the header preflight rather than
silently accepting more personal data.

## Entry gate for future replay use

Using an imported preview for product review is appropriate only after all of
the following:

1. Synthetic replay includes and passes the missing- and conflicting-context
   counterexamples.
2. A candidate policy has been explicitly entered and its mismatches across
   synthetic traces are explained.
3. The user agrees to a specific local-only file and understands it will not
   be committed or uploaded.
4. The preview has a tested discard control and a visible statement of what it
   retains: aggregate counts and temporary timestamp/value pairs only during
   the open DEBUG view.
5. The resulting review remains shadow-only: no notification, Live Activity,
   lock-screen change, automatic action or insulin advice.

Until then, the built-in Attention policy remains unconfigured and inert.

## Nightscout setup boundary

A future local download may be configured only through a user-entered HTTPS
Nightscout site address and a dedicated `readable` token. The app stores that
pair in the device Keychain, never in source control, preferences, logs or a
URL. Saving the connection does not contact Nightscout. A later download must
remain an explicit user action and request glucose entries only; it must not
request or upload treatments, profiles, device status, notes, or other health
records in this milestone.

An explicit **Test read-only connection** action may authenticate the saved
token only. It does not request or retain glucose entries or any other health
record, and reports only a generic connection result without exposing the site
address, token, request, or response.

### Current limitations

The provisional candidate uses the imported observations in chronological
order but does not yet interpret actual sample spacing. It also does not use
imported context as policy evidence. These omissions are intentional: no
timing or context effect may be invented from a historical file until it has a
separate replay contract and tests. The aggregate result is an engineering
comparison aid, not clinical validation or a recommendation.
