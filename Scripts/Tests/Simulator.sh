#!/bin/bash

# Prints the ID of the dedicated test simulator for the given iOS version, for example 16.4. The default is 26. If
# the simulator does not exist, the script creates it. The script does not install simulator runtimes.

set -euo pipefail

IOS_VERSION="${1:-26}"
DEVICE_TYPE=$("$(dirname "$0")/DeviceType.sh")

# Wake up CoreSimulator, which lists late on first use.
xcrun simctl list > /dev/null

# Runtimes that support the device type, oldest first.
RUNTIMES=$(
    xcrun simctl list runtimes available -j |
        jq -r --arg type "$DEVICE_TYPE" '.runtimes[] | select(any(.supportedDeviceTypes[]; .identifier == $type))
            | "\(.identifier) \(.version)"'
)

# Newest runtime of the version, for example 26.5 for 26.
RUNTIME=$(grep -E " $IOS_VERSION(\.|$)" <<< "$RUNTIMES" | tail -1) || {
    echo "The iOS $IOS_VERSION runtime is not installed. Run ./Scripts/Tests/InstallRuntime.sh $IOS_VERSION" 1>&2
    exit 1
}
RUNTIME_ID="${RUNTIME% *}"
RUNTIME_VERSION="${RUNTIME#* }"

# Existing test simulator.
SIMULATOR_NAME="ProcessOut Tests (iOS $RUNTIME_VERSION)"
SIMULATOR_ID=$(
    xcrun simctl list devices available -j |
        jq -r --arg name "$SIMULATOR_NAME" '.devices[][] | select(.name == $name) | .udid' |
        head -1
)

# New test simulator, if none exists.
if [ -z "$SIMULATOR_ID" ]; then
    SIMULATOR_ID=$(xcrun simctl create "$SIMULATOR_NAME" "$DEVICE_TYPE" "$RUNTIME_ID")
fi

echo "$SIMULATOR_ID"
