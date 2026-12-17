//
//  ProcessOut+Shared.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 17.12.2026.
//

// swiftlint:disable force_unwrapping

extension ProcessOut {

    /// A Boolean value that indicates whether the shared instance is configured.
    public static var isConfigured: Bool {
        _shared.wrappedValue != nil
    }

    /// The shared instance.
    ///
    /// You must call ``configure(configuration:force:)`` before you access this property.
    public static var shared: ProcessOut {
        precondition(isConfigured, "ProcessOut must be configured before the shared instance is accessed.")
        return _shared.wrappedValue!
    }

    /// Configures the shared instance.
    ///
    /// - Parameters:
    ///   - configuration: The configuration of the shared instance.
    ///   - force: A Boolean value that indicates whether to replace the configuration of an existing shared
    ///     instance. If `false`, the default, only the first call takes effect and the SDK ignores later calls.
    @MainActor
    @preconcurrency
    public static func configure(configuration: ProcessOutConfiguration, force: Bool = false) {
        if isConfigured {
            if force {
                shared.replace(configuration: configuration)
                shared.logger.debug("Did change ProcessOut configuration")
            } else {
                shared.logger.debug("ProcessOut can be configured only once, ignored")
            }
        } else {
            Self.prewarm()
            _shared.withLock { instance in
                instance = ProcessOut(configuration: configuration)
            }
            shared.logger.debug("Did complete ProcessOut configuration")
        }
    }

    // MARK: - Private Properties

    private static let _shared = POUnfairlyLocked<ProcessOut?>(wrappedValue: nil)

    // MARK: - Private Methods

    private static func prewarm() {
        FontFamily.registerAllCustomFonts()
        PODefaultPhoneNumberMetadataProvider.shared.prewarm()
    }
}

// swiftlint:enable force_unwrapping
