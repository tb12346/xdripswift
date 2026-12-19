# Frozen C-v1 distribution snapshot

This self-contained package is a byte-for-byte distribution of the engine,
CLI and synthetic tests evaluated in `research/v7-readiness` on 2026-10-05.
The research source remains the policy-authoring authority; this is an immutable
release snapshot, not a second independently maintained reducer.

`FrozenSources.sha256` comes from that evaluation's `frozen-c-v1.json`. The app
build verifies every frozen Swift source and Package.swift and rejects extra
Swift sources. Do not patch the snapshot, refresh hashes to bypass a failure,
or retune C-v1 after seeing validation/holdout. A later policy needs a new named
version and reviewed evidence. The original research checkout and its freeze
are preserved, but are no longer needed to build this app.

Only the library product is linked into the app. CLI/tests are included for
reproducibility; no historical data, credentials, download scripts or reports
are bundled. Candidate values remain provisional; this is not clinical validation.

Run `/bin/sh Tools/AttentionTrial/verify-frozen-engine.sh` from the repository
root, then `xcrun swift test --package-path Packages/AttentionReplay` with the
Xcode developer directory selected.
