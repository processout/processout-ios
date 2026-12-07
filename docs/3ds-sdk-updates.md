# 3DS SDK updates

`ProcessOutCheckout3DS` and `ProcessOutNetcetera3DS` wrap third-party 3DS SDKs. This document describes how to update
the version of each SDK.

## Versions

Both SDKs are pinned to an exact version. To change a version, edit these files:

| File                                                                          | Checkout               | Netcetera              |
| ----------------------------------------------------------------------------- | ---------------------- | ---------------------- |
| `Package.swift`                                                               | `checkout-3ds-sdk-ios` | `ios-3ds-sdk-spm`      |
| `project.yml`                                                                 | `Checkout3DSPackages`  | `ThreeDS_SDK`          |
| `Sources/ProcessOutNetcetera3DS/Sources/Service/PONetcetera3DS2Service.swift` | Not applicable         | The `version` property |

The SDK sends the version of the 3DS SDK as `thirdPartySdkVersion` when it authorizes an invoice or assigns a customer
token. `POCheckout3DSService` reads the version from the Checkout SDK. `PONetcetera3DS2Service` returns a fixed value,
so you must update the value by hand.

## Update

1. Read the release notes of the new SDK version. Look for changes to the API, the minimum iOS version and the
   supported architectures. If the new version raises the minimum iOS version above the minimum of our SDK, do not
   update. Discuss the change with the maintainers first.
2. Change the version in `Package.swift` and `project.yml`. Use the same exact version in both files.
3. For a Netcetera update, change the value of `PONetcetera3DS2Service.version` to the new version.
4. Update `Package.resolved`:

   ```bash
   swift package resolve
   ```

5. Run `./Scripts/BootstrapProject.sh` to generate `ProcessOut.xcodeproj` with the new version.
6. Update the `Package.resolved` of the example app:

   ```bash
   ./Example/Scripts/BootstrapProject.sh
   xcodebuild -resolvePackageDependencies -project Example/Example.xcodeproj -scheme Example
   ```

7. Run the tests of the module that wraps the SDK, as [Development setup](development.md) describes. The schemes are
   `ProcessOutCheckout3DS` and `ProcessOutNetcetera3DS`.
8. Commit the files that you changed and the files that the previous steps updated.

## Checkout

The Checkout SDK does not support the `x86_64` architecture. Thus, `project.yml` excludes `x86_64` from
`ProcessOutCheckout3DS`.

## Netcetera

`ProcessOutNetcetera3DS` also depends on `Vendor/NetceteraShim.xcframework`, a prebuilt framework that links
`ThreeDS_SDK` dynamically. A Netcetera update usually does not need a new shim.

If `ProcessOutNetcetera3DS` does not build or crashes after an update, the SDK maintainers rebuild the shim. Do not edit
`NetceteraShim.xcframework` by hand.
