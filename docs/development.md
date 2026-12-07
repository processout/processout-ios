# Development setup

This document describes how to set up, build and test the SDK on a Mac.

## Requirements

| Tool                  | Version       | Purpose                                                                       |
| --------------------- | ------------- | ----------------------------------------------------------------------------- |
| Xcode                 | 26.6 or later | Builds the SDK.                                                               |
| iOS simulator runtime | iOS 26        | Runs the tests. For other iOS versions, see [iOS versions](#ios-versions).    |
| [Homebrew][homebrew]  | Latest        | Installs the command-line tools that the project needs.                       |
| [jq][jq]              | Any           | Reads the simulator lists in the test scripts. macOS 15 and later include it. |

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

The tests run on a dedicated test simulator for each iOS version. `./Scripts/Tests/Simulator.sh` creates the simulator
on first use and prints its ID. To remove the simulator, run `xcrun simctl delete` with that ID.

To test each module separately from the command line, run the following commands. To test one module, keep only its
scheme in the list.

```bash
DESTINATION="platform=iOS Simulator,arch=$(uname -m),id=$(./Scripts/Tests/Simulator.sh)" &&
for SCHEME in ProcessOut ProcessOutUI ProcessOutCheckout3DS ProcessOutNetcetera3DS; do
  xcodebuild test -project ProcessOut.xcodeproj -scheme "$SCHEME" -destination "$DESTINATION" -enableCodeCoverage NO
done
```

To test one module in Xcode, select the scheme of that module and choose **Product > Test**.

Without credentials, the integration tests of `ProcessOut` and `ProcessOutUI` fail. `Run.sh` stops at the first module
that fails, so it does not test the other modules. In that case, test each module separately with the commands above.
Then check the unit test results of each module.

### iOS versions

`Run.sh` reads these environment variables:

| Variable                 | Description                                                                                                                                                                  |
| ------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `TEST_IOS_VERSION`       | iOS version of the simulator, for example `16.4` or `26`. A major version selects its newest installed runtime. The default is the runtime in [Requirements](#requirements). |
| `TEST_DEPLOYMENT_TARGET` | Deployment target of every target, for example `15.0`.                                                                                                                       |

To test on a different iOS version:

1. Select the Xcode version that CI uses for that iOS version. The `matrix` in `.github/workflows/test.yml` lists the
   pairs. Xcode 27 cannot run iOS 15 to iOS 17, for example. To select an Xcode version in the current shell only,
   set `DEVELOPER_DIR` to the `Contents/Developer` folder of that Xcode:

   ```bash
   export DEVELOPER_DIR=/Applications/Xcode_26.6.app/Contents/Developer
   ```

2. Install the simulator runtime of that version:

   ```bash
   ./Scripts/Tests/InstallRuntime.sh 16.4
   ```

   If `xcodebuild` cannot download the runtime, for example iOS 15 with Xcode 26, the script installs it with
   [xcodes][xcodes] as root. To install `xcodes`, run `brew install xcodes`.
3. Run the tests. If the iOS version is older than the deployment target of the test targets in `project.yml`, also
   set `TEST_DEPLOYMENT_TARGET`:

   ```bash
   TEST_IOS_VERSION=16.4 TEST_DEPLOYMENT_TARGET=16.0 ./Scripts/Tests/Run.sh
   ```

To test each module on a different iOS version, give the version to `Simulator.sh` in [Running tests](#running-tests).
Add the deployment target to the `xcodebuild` command, for example `IPHONEOS_DEPLOYMENT_TARGET=16.0`.

To remove a runtime that you no longer need, run `xcrun simctl runtime delete` with the ID that
`xcrun simctl runtime list` shows.

### CI

The `Test` workflow in `.github/workflows/test.yml` runs `Run.sh` on each iOS version in its `matrix`. Jobs on an iOS
version older than the deployment target of the test targets also set `TEST_DEPLOYMENT_TARGET`. The `run-tests` check
passes only if every job passes.

To reproduce a failed job, follow [iOS versions](#ios-versions) with the Xcode version, iOS version and deployment
target of that job. Test only the module that failed.

## Linting

To lint without a build, run `./Scripts/Lint.sh`.

[homebrew]: https://brew.sh
[jq]: https://jqlang.org
[xcodes]: https://github.com/XcodesOrg/xcodes
