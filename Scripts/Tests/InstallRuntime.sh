#!/bin/bash

# Installs the iOS simulator runtime of the given version, for example 16.4, unless it is already installed.
# If xcodebuild cannot install it, for example iOS 15 with Xcode 26, xcodes installs it as root.

set -euo pipefail

IOS_VERSION="$1"
DEVICE_TYPE=$("$(dirname "$0")/DeviceType.sh")

# Versions of the installed runtimes that support the device type.
VERSIONS=$(
    xcrun simctl list runtimes available -j |
        jq -r --arg type "$DEVICE_TYPE" '.runtimes[] | select(any(.supportedDeviceTypes[]; .identifier == $type))
            | .version'
)

if grep -qE "^$IOS_VERSION(\.|$)" <<< "$VERSIONS"; then
    echo "The iOS $IOS_VERSION simulator runtime is already installed."
    exit 0
fi

xcodebuild -downloadPlatform iOS -buildVersion "$IOS_VERSION" ||
    sudo xcodes runtimes install "iOS $IOS_VERSION"
