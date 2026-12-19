#!/bin/zsh
set -eu
umask 077
TRAPEXIT() {
    replay_exit_status=$?
    if (( replay_exit_status != 0 )); then
        print "Import/comparison did NOT finish. The message above explains where it stopped."
        read -r "replay_failed?Press Return to close. " || true
    fi
}
replay_directory="${0:A:h}"
replay_root="${replay_directory:h:h}"
replay_destination="${replay_root}/PrivateHealthData/nightscout-$(date -u +%Y%m%dT%H%M%SZ)"
cd "$replay_directory"
print "Private Nightscout replay import — no simulator required."
print "This requests up to 14 days of glucose only. No uploads or treatment requests."
print "Your token will be hidden and will not be saved. Do not paste it into chat."
python3 fetch_history.py --days 14 --output "$replay_destination"
print "Preparing the offline comparison tool..."
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift build
.build/debug/attention-replay history "$replay_destination/development.json" "$replay_destination/development-report.md"
print "Done. The development comparison is ready; validation and holdout were not analysed."
print "You can now tell the project chat: import finished. No files or token need to be pasted."
read -r "replay_finished?Press Return to close. "
