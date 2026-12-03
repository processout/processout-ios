# Development setup

This document describes how to set up, build and test the SDK on a Mac.

## Requirements

| Tool                  | Version       | Purpose                                                                    |
| --------------------- | ------------- | -------------------------------------------------------------------------- |
| Xcode                 | 26.6 or later | Builds the SDK. CI uses Xcode 26.6 and Xcode 27.2.                         |
| iOS simulator runtime | iOS 26        | Runs the tests. For other iOS versions, see [iOS versions](#ios-versions). |
| [Homebrew][homebrew]  | Latest        | Installs the command-line tools that the project needs.                    |
| [jq][jq]              | Any           | Reads the simulator lists in the test scripts. macOS 15 and later have it. |

### Homebrew

Homebrew is required. The bootstrap script installs the tools in `Brewfile` with `brew bundle`, and the Xcode build
phases run these tools.

| Tool         | Use                                                                                      |
| ------------ | ---------------------------------------------------------------------------------------- |
| `xcodegen`   | Generates `ProcessOut.xcodeproj` from `project.yml`.                                     |
| `swiftlint`  | Lints the sources in strict mode in each build. A lint violation fails the build.        |
| `sourcery`   | Generates code in `Sources/ProcessOut/Sources/Generated/` in each build of `ProcessOut`. |
| `xcbeautify` | Formats the output of `./Scripts/Tests/Run.sh`.                                          |

The build phases add `/opt/homebrew/bin`, the default Homebrew location on Apple silicon Macs, to `PATH`. If you
install Homebrew in a different location, the build phases may not find the tools.

## Setup

1. Install the [requirements](#requirements).
2. From the repository root, run `./Scripts/BootstrapProject.sh`. The script installs the tools in `Brewfile` and
   generates `ProcessOut.xcodeproj`.
3. Open `ProcessOut.xcodeproj`.

`ProcessOut.xcodeproj` is generated and not committed. If you change `project.yml` or switch to a branch that changes
it, run `./Scripts/BootstrapProject.sh` again.

## Tests

### Test credentials

Integration tests in `Tests/*/Sources/Integration/` call the ProcessOut API with a test project. Unit tests in
`Tests/*/Sources/Unit/` do not need credentials.

To run integration tests, set the constants in these files to the credentials of your test project:

- `Tests/ProcessOutTests/Sources/Core/Constants.swift`
- `Tests/ProcessOutUITests/Sources/Core/Constants.swift`

```swift
enum Constants {

    /// Project ID.
    static let projectId = "test-proj_your_project_id"

    /// Project private key.
    static let projectPrivateKey = "key_test_your_private_key"

    /// Customer ID.
    static let customerId = "cust_your_customer_id"
}
```

Do not commit the credentials. CI writes the constants from the `TEST_PROJECT_CONSTANTS` repository secret.

### Running tests

To run every test suite, run `./Scripts/Tests/Run.sh`. The script tests `ProcessOut`, `ProcessOutUI`,
`ProcessOutCheckout3DS` and `ProcessOutNetcetera3DS`. `ProcessOutCoreUI` has no tests of its own. The `ProcessOutUI`
tests cover it.

The tests run on a dedicated iPhone 13 simulator, `ProcessOut Tests (iOS <version>)`. `./Scripts/Tests/Simulator.sh`
creates the simulator on first use and prints its ID. To remove the simulator, run `xcrun simctl delete` with that ID.

To test one module from the command line, run the following command with the scheme of that module:

```bash
xcodebuild test -project ProcessOut.xcodeproj -scheme ProcessOut \
  -destination "platform=iOS Simulator,arch=$(uname -m),id=$(./Scripts/Tests/Simulator.sh)"
```

To test one module in Xcode, select the scheme of that module and choose **Product > Test**.

Without credentials, the integration tests of `ProcessOut` and `ProcessOutUI` fail. `Run.sh` stops at the first module
that fails, so it does not test the other modules. In that case, test each module separately with the command above.
Then check the unit test results of each module.

### iOS versions

`Run.sh` tests on iOS 26 by default. These environment variables change the test environment:

| Variable                 | Description                                                                                                     |
| ------------------------ | --------------------------------------------------------------------------------------------------------------- |
| `TEST_IOS_VERSION`       | iOS version of the simulator, for example `16.4` or `26`. A major version selects its newest installed runtime. |
| `TEST_DEPLOYMENT_TARGET` | Deployment target of every target, for example `15.0`. The test targets in `project.yml` have iOS 17.0.         |

To test on a different iOS version:

1. Install the simulator runtime of that version:

   ```bash
   ./Scripts/Tests/InstallRuntime.sh 16.4
   ```

   If `xcodebuild` cannot download the runtime, the script installs it with [xcodes][xcodes] as root. Xcode 26 cannot
   download iOS 15, for example. `Brewfile` does not include `xcodes`. To install it, run `brew install xcodes`.
2. Run the tests. If the iOS version is older than iOS 17, also set `TEST_DEPLOYMENT_TARGET`:

   ```bash
   TEST_IOS_VERSION=16.4 TEST_DEPLOYMENT_TARGET=16.0 ./Scripts/Tests/Run.sh
   ```

To test one module on a different iOS version, give the version to `Simulator.sh`. Then add the deployment target as a
build setting:

```bash
xcodebuild test -project ProcessOut.xcodeproj -scheme ProcessOut \
  -destination "platform=iOS Simulator,arch=$(uname -m),id=$(./Scripts/Tests/Simulator.sh 16.4)" \
  IPHONEOS_DEPLOYMENT_TARGET=16.0
```

A simulator runtime uses several GB of disk space. To remove a runtime, run `xcrun simctl runtime delete`.

### CI

The `Test` workflow in `.github/workflows/test.yml` runs `Run.sh` for each pull request and each push to `master`. The
workflow tests on each iOS version in this table:

| iOS  | Xcode | Runner     | `TEST_DEPLOYMENT_TARGET` |
| ---- | ----- | ---------- | ------------------------ |
| 15.5 | 26.6  | `macos-26` | `15.0`                   |
| 16.4 | 26.6  | `macos-26` | `16.0`                   |
| 17.5 | 26.6  | `macos-26` | Not set                  |
| 18.6 | 26.6  | `macos-26` | Not set                  |
| 26   | 26.6  | `macos-26` | Not set                  |
| 27   | 27.2  | `xcode-27` | Not set                  |

Each job selects its Xcode version and installs its runtime with `InstallRuntime.sh`. The `run-tests` check passes only
if every job passes. To reproduce a failed job, use the same Xcode version and environment variables.

## Linting

To lint without a build, run `./Scripts/Lint.sh`.

[homebrew]: https://brew.sh
[jq]: https://jqlang.org
[xcodes]: https://github.com/XcodesOrg/xcodes
