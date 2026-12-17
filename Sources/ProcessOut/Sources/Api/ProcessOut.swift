//
//  ProcessOut.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 14.10.2024.
//

// swiftlint:disable force_unwrapping

import Foundation
import UIKit

@available(*, deprecated, renamed: "ProcessOut")
public typealias ProcessOutApi = ProcessOut

/// Provides access to shared api instance and a way to configure it.
public final class ProcessOut: @unchecked Sendable {

    @MainActor
    public init(configuration: ProcessOutConfiguration) {
        unsafeConfiguration = configuration
        initialSessionId = UUID().uuidString
        deviceMetadataProvider = DefaultDeviceMetadataProvider(
            screen: .main, device: .current, bundle: .main, keychain: Keychain(service: Constants.bundleIdentifier)
        )
        instantiateLazyProperties()
    }

    /// Current configuration.
    public var configuration: ProcessOutConfiguration {
        lock.withLock { unsafeConfiguration }
    }

    /// Returns gateway configurations repository.
    public private(set) lazy var gatewayConfigurations: POGatewayConfigurationsRepository = {
        HttpGatewayConfigurationsRepository(connector: httpConnector)
    }()

    /// Invoices service.
    public private(set) lazy var invoices: POInvoicesService = {
        DefaultInvoicesService(
            repository: HttpInvoicesRepository(connector: httpConnector),
            customerActionsService: customerActions,
            eventEmitter: eventEmitter,
            logger: serviceLogger
        )
    }()

    /// Alternative payments service.
    public var alternativePayments: POAlternativePaymentsService {
        _alternativePayments
    }

    /// Cards service.
    public private(set) lazy var cards: POCardsService = {
        let contactMapper = DefaultPassKitContactMapper(logger: serviceLogger)
        let requestMapper = DefaultApplePayCardTokenizationRequestMapper(
            contactMapper: contactMapper, decoder: JSONDecoder(), logger: serviceLogger
        )
        return DefaultCardsService(
            repository: HttpCardsRepository(connector: httpConnector),
            applePayAuthorizationSession: DefaultApplePayAuthorizationSession(),
            applePayCardTokenizationRequestMapper: requestMapper,
            applePayErrorMapper: PODefaultPassKitPaymentErrorMapper(logger: serviceLogger)
        )
    }()

    /// Returns customer tokens service.
    public private(set) lazy var customerTokens: POCustomerTokensService = {
        DefaultCustomerTokensService(
            repository: HttpCustomerTokensRepository(connector: httpConnector),
            customerActionsService: customerActions,
            eventEmitter: eventEmitter,
            logger: serviceLogger
        )
    }()

    /// Call this method in your app or scene delegate whenever your implementation receives incoming URL. Only deep
    /// links are supported.
    ///
    /// - Returns: `true` if the URL is expected and will be handled by SDK. `false` otherwise.
    @discardableResult
    public func processDeepLink(url: URL) -> Bool {
        logger.debug("Will process deep link: \(url)")
        return eventEmitter.emit(event: PODeepLinkReceivedEvent(url: url))
    }

    // MARK: - SPI

    /// Customer service.
    @_spi(PO)
    public private(set) lazy var customers: POCustomersService = {
        DefaultCustomersService(repository: HttpCustomersRepository(connector: httpConnector))
    }()

    /// Images repository.
    @_spi(PO)
    public private(set) lazy var images: POImagesRepository = {
        UrlSessionImagesRepository(session: .shared)
    }()

    /// Logger with application category.
    @_spi(PO)
    public private(set) lazy var logger: POLogger = {
        Self.createLogger(
            for: Constants.applicationLoggerCategory,
            configuration: unsafeConfiguration,
            additionalDestinations: telemetryService
        )
    }()

    /// Event emitter to use for events exchange.
    @_spi(PO)
    public private(set) lazy var eventEmitter: POEventEmitter = {
        LocalEventEmitter(logger: serviceLogger)
    }()

    /// Web authentication session.
    @_spi(PO)
    public private(set) lazy var webAuthenticationSession: POWebAuthenticationSession = {
        ThrottledWebAuthenticationSessionDecorator(
            session: DefaultWebAuthenticationSession(eventEmitter: eventEmitter)
        )
    }()

    @_spi(PO)
    public func replace(configuration newConfiguration: ProcessOutConfiguration) {
        lock.withLock {
            replaceLoggersConfiguration(with: newConfiguration)
            replaceConnectorsConfiguration(with: newConfiguration, sessionId: UUID().uuidString)
            replaceServicesConfiguration(with: newConfiguration)
            unsafeConfiguration = newConfiguration
        }
    }

    // MARK: - Private Nested Types

    private enum Constants {
        static let applicationLoggerCategory = "Application"
        static let serviceLoggerCategory = "Service"
        static let connectorLoggerCategory = "Connector"
        static let bundleIdentifier = "com.processout.processout-ios"
    }

    // MARK: - Private Properties

    private let lock = POUnfairlyLocked<Void>()
    private let initialSessionId: String
    private let deviceMetadataProvider: DeviceMetadataProvider
    private var unsafeConfiguration: ProcessOutConfiguration

    // MARK: - Private Services

    private lazy var _alternativePayments: DefaultAlternativePaymentsService = {
        DefaultAlternativePaymentsService(
            configuration: Self.alternativePaymentsConfiguration(with: unsafeConfiguration),
            webSession: webAuthenticationSession,
            logger: serviceLogger
        )
    }()

    private lazy var customerActions: CustomerActionsService = {
        let service = DefaultCustomerActionsService(
            decoder: JSONDecoder(), encoder: JSONEncoder(), webSession: webAuthenticationSession, logger: serviceLogger
        )
        return SerialCustomerActionsServiceDecorator(service: service)
    }()

    // MARK: - Telemetry

    private lazy var telemetryService: TelemetryService = {
        DefaultTelemetryService(
            configuration: Self.telemetryConfiguration(with: unsafeConfiguration),
            repository: DefaultTelemetryRepository(connector: telemetryHttpConnector),
            deviceMetadataProvider: deviceMetadataProvider
        )
    }()

    private lazy var telemetryHttpConnector: any HttpConnector<POFailure> = {
        Self.createConnector(
            configuration: unsafeConfiguration,
            sessionId: initialSessionId,
            deviceMetadataProvider: deviceMetadataProvider,
            logger: telemetryConnectorLogger
        )
    }()

    // MARK: - Connectors

    private lazy var httpConnector: any HttpConnector<POFailure> = {
        Self.createConnector(
            configuration: unsafeConfiguration,
            sessionId: initialSessionId,
            deviceMetadataProvider: deviceMetadataProvider,
            logger: connectorLogger
        )
    }()

    // MARK: - Loggers

    /// The connector logger of the telemetry connector. It does not send logs to telemetry, to avoid recursion.
    private lazy var telemetryConnectorLogger: POLogger = {
        Self.createLogger(for: Constants.connectorLoggerCategory, configuration: unsafeConfiguration)
    }()

    private lazy var serviceLogger: POLogger = {
        Self.createLogger(
            for: Constants.serviceLoggerCategory,
            configuration: unsafeConfiguration,
            additionalDestinations: telemetryService
        )
    }()

    private lazy var connectorLogger: POLogger = {
        Self.createLogger(
            for: Constants.connectorLoggerCategory,
            configuration: unsafeConfiguration,
            additionalDestinations: telemetryService
        )
    }()

    // MARK: - Private Methods

    /// Instantiates every lazy property.
    ///
    /// Lazy properties are not thread safe. The instance is `Sendable`, so every lazy property must have a value
    /// before the initializer returns. If you add a lazy property, access it in this method.
    private func instantiateLazyProperties() {
        _ = telemetryConnectorLogger
        _ = telemetryHttpConnector
        _ = telemetryService
        _ = serviceLogger
        _ = connectorLogger
        _ = httpConnector
        _ = eventEmitter
        _ = webAuthenticationSession
        _ = customerActions
        _ = gatewayConfigurations
        _ = invoices
        _ = _alternativePayments
        _ = cards
        _ = customerTokens
        _ = customers
        _ = images
        _ = logger
    }

    // MARK: - Configurations

    private static func alternativePaymentsConfiguration(
        with configuration: ProcessOutConfiguration
    ) -> AlternativePaymentsServiceConfiguration {
        .init(projectId: configuration.projectId, baseUrl: configuration.environment.checkoutBaseUrl)
    }

    private static func telemetryConfiguration(
        with configuration: ProcessOutConfiguration
    ) -> TelemetryServiceConfiguration {
        .init(
            isTelemetryEnabled: configuration.isTelemetryEnabled,
            applicationVersion: configuration.application?.version,
            applicationName: configuration.application?.name
        )
    }

    // MARK: - Connector Utils

    private static func createConnector(
        configuration: ProcessOutConfiguration,
        sessionId: String,
        deviceMetadataProvider: DeviceMetadataProvider,
        logger: POLogger
    ) -> any HttpConnector<POFailure> {
        let connectorConfiguration = Self.connectorConfiguration(with: configuration, sessionId: sessionId)
        let connector = ProcessOutHttpConnectorBuilder().build(
            configuration: connectorConfiguration,
            deviceMetadataProvider: deviceMetadataProvider,
            logger: logger
        )
        return connector
    }

    private static func connectorConfiguration(
        with configuration: ProcessOutConfiguration, sessionId: String
    ) -> HttpConnectorConfiguration {
        .init(
            baseUrl: configuration.environment.apiBaseUrl,
            projectId: configuration.projectId,
            privateKey: configuration.privateKey,
            sessionId: sessionId,
            version: ProcessOut.version
        )
    }

    // MARK: - Logger Utils

    private static func createLogger(
        for category: String, configuration: ProcessOutConfiguration, additionalDestinations: LoggerDestination?...
    ) -> POLogger {
        var destinations: [LoggerDestination] = [
            SystemLoggerDestination(subsystem: Constants.bundleIdentifier)
        ]
        destinations.append(
            contentsOf: additionalDestinations.compactMap { $0 }
        )
        let minimumLevel = minimumLogLevel(with: configuration)
        return POLogger(destinations: destinations, category: category, minimumLevel: minimumLevel)
    }

    private static func minimumLogLevel(with configuration: ProcessOutConfiguration) -> LogLevel {
        configuration.isDebug ? .debug : .info
    }

    // MARK: - Configuration Update

    private func replaceServicesConfiguration(with configuration: ProcessOutConfiguration) {
        _alternativePayments.replace(
            configuration: Self.alternativePaymentsConfiguration(with: configuration)
        )
        telemetryService.replace(configuration: Self.telemetryConfiguration(with: configuration))
    }

    private func replaceLoggersConfiguration(with configuration: ProcessOutConfiguration) {
        let logLevel = Self.minimumLogLevel(with: configuration)
        telemetryConnectorLogger.replace(minimumLevel: logLevel)
        connectorLogger.replace(minimumLevel: logLevel)
        serviceLogger.replace(minimumLevel: logLevel)
        logger.replace(minimumLevel: logLevel)
    }

    private func replaceConnectorsConfiguration(with configuration: ProcessOutConfiguration, sessionId: String) {
        let connectorConfiguration = Self.connectorConfiguration(with: configuration, sessionId: sessionId)
        httpConnector.replace(configuration: connectorConfiguration)
        telemetryHttpConnector.replace(configuration: connectorConfiguration)
    }
}

extension ProcessOut {

    /// Returns alternative payment methods service.
    @available(*, deprecated, renamed: "alternativePayments")
    public var alternativePaymentMethods: POAlternativePaymentsService {
        alternativePayments
    }
}

// MARK: - Singleton

extension ProcessOut {

    /// Returns boolean value indicating whether SDK is configured and operational.
    public static var isConfigured: Bool {
        _shared.wrappedValue != nil
    }

    /// Shared instance.
    public static var shared: ProcessOut {
        precondition(isConfigured, "ProcessOut must be configured before the shared instance is accessed.")
        return _shared.wrappedValue!
    }

    /// Configures ``ProcessOut/shared`` instance.
    /// - Parameters:
    ///   - configuration: configuration.
    ///   - force: When set to `false` (the default) only the first invocation takes effect, all
    /// subsequent calls to this method are ignored. Pass `true` to allow existing shared instance
    /// reconfiguration (if any).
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
