#!/bin/sh
set -eu
trial_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
cd "$trial_root/Packages/AttentionReplay"
/usr/bin/shasum -a 256 -c FrozenSources.sha256
# A new unlisted source file could also change the policy. Reject it.
actual_sources=$(/usr/bin/find Sources -type f -name '*.swift' | LC_ALL=C /usr/bin/sort)
frozen_sources=$(/usr/bin/awk '$2 ~ /^Sources\// { print $2 }' FrozenSources.sha256 | LC_ALL=C /usr/bin/sort)
if [ "$actual_sources" != "$frozen_sources" ]; then
    echo 'error: Frozen Attention source inventory changed. Use a new reviewed policy version.' >&2
    exit 1
fi
echo 'Frozen C-v1 engine verified; no private history accessed.'
