#!/bin/bash
set -euo pipefail
trial_root=$(cd "$(dirname "$0")/../.." && pwd)
cd "$trial_root"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
mode="${1:-simulator}"
variant="${ATTENTION_TRIAL_VARIANT:-standard}"
case "$variant" in
    standard)
        config=Config/AttentionTrial.xcconfig
        default_build_root=/private/tmp/xdripswift-attention-trial ;;
    free)
        config=Config/AttentionTrialFree.xcconfig
        default_build_root=/private/tmp/xdripswift-attention-trial-free ;;
    *) echo 'ATTENTION_TRIAL_VARIANT must be standard or free' >&2; exit 2 ;;
esac
build_root="${ATTENTION_TRIAL_BUILD_DIR:-$default_build_root}"
args=(-quiet -project xdrip.xcodeproj -scheme xdrip -configuration Debug
      -xcconfig "$config" -derivedDataPath "$build_root"
      "OBJROOT=$build_root/obj" "SYMROOT=$build_root/sym")
if [[ -n "${ATTENTION_TRIAL_TEAM:-}" ]]; then
    args+=("XDRIP_DEVELOPMENT_TEAM=$ATTENTION_TRIAL_TEAM")
fi
case "$mode" in
    simulator) args+=(-destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build) ;;
    unsigned-device) args+=(-destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build) ;;
    device)
        : "${ATTENTION_TRIAL_TEAM:?Set your own development team explicitly; do not use the repository default}"
        # A free Personal Team can only sign for a registered device, so build for the
        # connected phone when its UDID is given; Xcode then registers it and makes the profile.
        if [[ -n "${ATTENTION_TRIAL_DEVICE:-}" ]]; then
            args+=(-destination "platform=iOS,id=$ATTENTION_TRIAL_DEVICE")
        else
            args+=(-destination 'generic/platform=iOS')
        fi
        args+=(-allowProvisioningUpdates build) ;;
    test)
        : "${ATTENTION_TRIAL_SIMULATOR:?Set the existing simulator UDID}"
        args+=(-destination "platform=iOS Simulator,id=$ATTENTION_TRIAL_SIMULATOR"
               -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
               -only-testing:xdripTests/AttentionShadowRuntimeTests
               -only-testing:xdripTests/AttentionNotificationDeliveryTests
               -only-testing:xdripTests/FollowerSettingsTests
               -only-testing:xdripTests/FollowerBackgroundKeepAliveManagerTests
               -only-testing:xdripTests/NightscoutFollowerGapFillTests
               -only-testing:xdripTests/TreatmentSyncReliabilityTests
               -only-testing:xdripTests/AttentionDailyReviewTests
               -only-testing:xdripTests/RootHomeInteractionTests test) ;;
    *) echo 'Usage: bash Tools/AttentionTrial/build.sh simulator|test|unsigned-device|device' >&2; exit 2 ;;
esac
/bin/sh Tools/AttentionTrial/verify-frozen-engine.sh
# C-v2 (the prompt rules) has its own synthetic tests; run them before the app suite.
if [[ "$mode" == test ]]; then /usr/bin/xcrun swift test --package-path Packages/AttentionPolicyV2; fi
# Deliberately no automatic provisioning/account changes and no installation.
exec /usr/bin/xcodebuild "${args[@]}"
