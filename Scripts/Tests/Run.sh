#!/bin/bash

# Runs the tests of every module on the dedicated test simulator. See Simulator.sh.
#
# Environment variables:
# - TEST_IOS_VERSION: iOS version of the simulator, for example 16.4.
# - TEST_DEPLOYMENT_TARGET: Overrides the iOS deployment target of every target, for example 15.0. Set it to test on
#   an iOS version older than the deployment target of the test targets in project.yml.

set -euo pipefail

PROJECT='ProcessOut.xcodeproj'
DESTINATION="platform=iOS Simulator,arch=$(uname -m),id=$(./Scripts/Tests/Simulator.sh "${TEST_IOS_VERSION:-}")"

# On GitHub Actions, xcbeautify also reports failures and warnings as annotations.
RENDERER='terminal'
if [ "${GITHUB_ACTIONS:-}" = 'true' ]; then
    RENDERER='github-actions'
fi

# Run Tests. xcbeautify keeps the lines that it cannot format, for example printed test output.
for PRODUCT in "ProcessOut" "ProcessOutUI" "ProcessOutCheckout3DS" "ProcessOutNetcetera3DS"; do
    xcodebuild clean test \
        -destination "$DESTINATION" \
        -project $PROJECT \
        -scheme $PRODUCT \
        -enableCodeCoverage NO \
        ${TEST_DEPLOYMENT_TARGET:+IPHONEOS_DEPLOYMENT_TARGET=$TEST_DEPLOYMENT_TARGET} 2>&1 |
        xcbeautify --renderer "$RENDERER" --preserve-unbeautified
done
