# Decision log

Newest first. Each entry says who decided, the decision, why, and what else was considered.
Entries before 2027-01-01 were rebuilt from the research docs, the build README and chat history.

### 2027-01-01 — 3-day trials with a day-1 check
**Who:** user proposed, Claude agreed and added the day-1 check. **Decision:** trials default to 3 days, with
a quick pull at about 24 h that checks only the plumbing (alive, covered, insulin arriving). 7 days only when a
question needs it. **Why:** the first trial's crash and late insulin would have shown up on day 1 and cost one
day, not six. **Considered:** keeping 7 days (finds problems late); 1-day trials (too few highs to judge prompts).

### 2027-01-01 — R16 fix: follower readings trigger the treatment sync
**Who:** Claude (bug fix). **Decision:** each new follower reading forces the Nightscout treatment sync, as
sensor-mode readings already did upstream. **Why:** in follower mode the sync only ran while the app was open,
so insulin logged elsewhere arrived hours late. This is a read from Nightscout; nothing new is written.

### 2027-01-01 — First C-v2 trial inconclusive; keep C-v2 and rerun after two fixes
**Who:** Claude, from the trial review; the user confirms on reading it. **Decision:** C-v2 is unchanged.
Fix the context-store deadlock (done) and the late arrival of insulin from Nightscout (R16), then rerun
the trial with the same rules. **Why:** the app ran for about a day, and insulin reached it hours late, so the
policy's main feature (holding off after insulin) never saw the inputs it was built for. A replay with insulin
arriving on time shows fewer prompts than C-v1. **Considered:** retuning as C-v3 now (rejected: nothing in
the data points at the policy itself).

### 2027-01-01 — Adopt a lightweight delivery process; one home for the docs
**Who:** user asked, Claude proposed. **Decision:** PRD, roadmap, decision log and trial plans live in
`docs/attention/` on the app branch, next to the code. The research branch's `docs/product/` is kept as history.
**Why:** the old spec and roadmap sat on a different branch, had not been updated since 28 Oct, and
decisions were being recorded only in chat and the build log. Trials had no pass/fail criteria.

### 2026-12-22 — Untreated highs repeat every 45 min
**Who:** user ("I need to be prompted more"). **Decision:** with no insulin logged in 4 h, repeat every
45 min while above the boundary, without needing an unbroken high. **Why:** in replay, C-v1 went long
stretches without a prompt on highs hovering around the boundary. **Considered:** keeping 90 min (too long
for an untreated high).

### 2026-12-22 — Replace the 45 min trend check with one check at 2 h
**Who:** Claude proposed from the year replay, user accepted. **Decision:** after logged insulin, hold 45 min,
then one check at 2 h (still high and not clearly falling → prompt), then 90 min repeats.
**Why:** a trend check at 45 min raised mostly false alarms, because most treated highs were still on their way
down at that point. The 2 h check caught most highs that really stayed up, with far fewer false alarms.
**Considered:** 60 and 90 min trend checks.

### 2026-12-22 — Declined: "prompt for more insulin"
**Who:** Claude declined; recorded here as a standing boundary. **Decision:** prompts ask for attention and
never suggest taking insulin. **Why:** dose advice is out of scope (PRD §6). A "not on track" prompt
is allowed; a "take more" prompt is not.

### 2026-12-22 — 45 min quiet hold after logged insulin
**Who:** user ("45 sounds good"). **Why:** replay showed repeated nags and escalations shortly after insulin was taken.
Material worsening is held during those 45 min; an explicit Remind in 10 still fires.

### 2026-12-22 — Do not use IOB to suppress prompts
**Who:** Claude advised, user agreed. **Decision:** the policy uses *when* insulin was logged, never the amount or IOB.
**Why:** IOB is only as good as the logs, and a missing log must stay unknown. Silencing a high because
of estimated IOB risks false reassurance. **Considered:** IOB-based "enough insulin on board" suppression.

### 2026-12-22 — New named policy C-v2; C-v1 stays frozen
**Who:** user ("why not just update this version"), agreed as a new named version. **Decision:** C-v2 sends
the prompts. C-v1 is replayed beside it in the daily review. **Why:** a frozen baseline keeps comparisons honest
and keeps the journal loading.

### 2026-12-22 — No "quieter highs" option
**Who:** user ("if I'm high I want to know"). **Decision:** reducing burden means not nagging while a
high is already being dealt with; it never means hiding a high.

### 2026-12-22 — Use a year of Nightscout history for replay, locally
**Who:** user. **Decision:** a read-only download; the user types the address and token into a hidden prompt.
Readings and rapid-insulin times only, saved to `~/AttentionTrialData`, never to Git.

### 2026-12-21 — The trial is a read-only follower
**Who:** user ("the trial app is just supposed to be a follower"). **Decision:** no Nightscout write token, no
real round-trip test. M3's upload work stays in the code but is not part of the trial.

### 2026-12-21 — All xDrip alarms off in the trial; Zukka owns alarms
**Who:** user. **Decision:** every xDrip alarm in the trial app is disabled, lows included. Attention prompts
are separate and opt-in. **Considered:** turning off only High, Very high and Fast rise.

### 2026-12-19 — Attention stays separate from xDrip's alarm system until M5
**Who:** user questioned running two alarm systems; both agreed. **Decision:** during the trial, Attention
is its own notification type. Merging it into xDrip's alerts (one snooze, one set of thresholds) is an
M5 change with its own safety review.

### 2026-12-19 — Remind in 10 min, bounded
**Who:** user ("remind should just be a shorter snooze"). **Decision:** one OS-scheduled reminder, no
re-remind, cancelled only by clear recovery. 10 min is a UX choice, not a clinical threshold.

### 2026-10-28 — Roadmap M0–M5 accepted; notifications off by default
**Who:** user. **Decision:** build towards a usable companion. Prompts are opt-in; Zukka keeps safety.

### 2026-10-20 — Free Apple Personal Team before paid membership
**Who:** user. **Consequence:** 7-day signing, so the phone must be re-signed weekly from the Mac; no NFC, no Watch.

### 2026-10-05 — Freeze C-v1 after its pre-registered replay gates
**Who:** research phase. C-v1 passed validation and holdout replay gates (research evidence, not clinical).
It is fingerprint-checked on every build.
