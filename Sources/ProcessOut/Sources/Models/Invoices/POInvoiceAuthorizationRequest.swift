//
//  POInvoiceAuthorizationRequest.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 18.10.2022.
//

import Foundation

public struct POInvoiceAuthorizationRequest: Codable, Sendable { // sourcery: AutoCodingKeys

    /// Invoice identifier to to perform authorization for.
    @POExcludedEncodable
    public private(set) var invoiceId: String

    /// Payment source to use for authorization.
    public internal(set) var source: String

    /// If you want us to save the payment source by creating a customer token during the authorization.
    public let saveSource: Bool

    /// Boolean value indicating if authorization is incremental. Default value is `false`.
    public let incremental: Bool

    /// Boolean value used as flag that when set to `true` indicates that a request is coming directly
    /// from the frontend.  It is used to understand if we can instantly step-up to 3DS or not.
    ///
    /// Value is hardcoded to `true`.
    @available(*, deprecated, message: "Property is an implementation detail and shouldn't be used.")
    public let enableThreeDS2 = true // sourcery:coding: key="enable_three_d_s_2"

    /// Card scheme or co-scheme that should get priority if it is available.
    @available(*, deprecated, message: "Use $preferredScheme.typed instead.")
    @POTypedRepresentation<String?, POCardScheme>
    public private(set) var preferredScheme: String?

    /// Can be used for a 3DS2 request to indicate which third party SDK is used for the call.
    @available(*, deprecated, message: "Implement PO3DS2Service.version instead.")
    public private(set) var thirdPartySdkVersion: String?

    /// Can be used to to provide specific ids to indicate which of items provided in invoice details list
    /// are subject to capture.
    @available(*, deprecated, message: "Only available when capturing invoice.")
    public let invoiceDetailIds: [String]? = nil // sourcery:coding: skip

    /// Allows to specify if transaction blocking due to MasterCard Merchant Advice Code should be applied or not.
    /// Default is `false`.
    @available(*, deprecated, message: "The API ignores this value. It applies only to server-side payments.")
    public private(set) var overrideMacBlocking = false

    /// Allows to specify which scheme ID to use for subsequent CIT/MITs if applicable.
    @available(*, deprecated, message: "The API ignores this value. It applies only to server-side payments.")
    public private(set) var initialSchemeTransactionId: String?

    /// You can set this property to arrange for the payment to be captured automatically after a time delay.
    /// - NOTE: Instead of using this property set invoice auto capture date instead.
    @available(*, deprecated, message: "The API ignores this value. Set auto_capture_at on the invoice.")
    public private(set) var autoCaptureAt: Date?

    /// Amount of money to capture when partial captures are available.
    /// - NOTE: The API never used this value for authorization-only requests. Capture the invoice on your server
    /// instead.
    @available(*, deprecated, message: "The API ignores this value. Capture the invoice on your server instead.")
    @POImmutableStringCodableOptionalDecimal
    public var captureAmount: Decimal?

    /// Set to true if you want to authorize payment without capturing. Note that you must capture the payment on
    /// the server if you use this option. Value is always `true`.
    @available(*, deprecated, message: "Only available when capturing invoice.")
    public let authorizeOnly = true // sourcery:coding: skip

    /// Setting this property to `true` allows to prefer doing an authorization, but to fall back to
    /// a sale payment if separation between authorization and capture is not available. Default
    /// value is `false`.
    public let allowFallbackToSale: Bool

    /// A secret key associated with the client making the request.
    @POExcludedEncodable
    public private(set) var clientSecret: String?

    /// Operation metadata.
    @available(*, deprecated, message: "The API ignores this value. Set metadata on the invoice.")
    public private(set) var metadata: [String: String]?

    /// An object used to evaluate navigation events in a web authentication session.
    @POExcludedEncodable
    public private(set) var webAuthenticationCallback: POWebAuthenticationCallback?

    /// A boolean value that indicates whether the web authentication session should ask the browse
    /// for a private authentication session.
    ///
    /// Set `prefersEphemeralWebAuthenticationSession` to true to request that the browser
    /// doesn’t share cookies or other browsing data between the authentication session
    /// and the user’s normal browser session.
    ///
    /// The value of this property is `true` by default.
    @POExcludedEncodable
    public private(set) var prefersEphemeralWebAuthenticationSession: Bool

    /// Customer's locale identifier override.
    public private(set) var localeIdentifier: String? // sourcery:coding: skip

    /// Creates a request to authorize an invoice.
    public init(
        invoiceId: String,
        source: String,
        saveSource: Bool = false,
        incremental: Bool = false,
        preferredScheme: POCardScheme? = nil,
        allowFallbackToSale: Bool = false,
        clientSecret: String? = nil,
        webAuthenticationCallback: POWebAuthenticationCallback? = nil,
        prefersEphemeralWebAuthenticationSession: Bool = true,
        localeIdentifier: String? = nil
    ) {
        self.invoiceId = invoiceId
        self.source = source
        self.saveSource = saveSource
        self.incremental = incremental
        self._preferredScheme = .init(wrappedValue: preferredScheme?.rawValue)
        self._captureAmount = .init(wrappedValue: nil)
        self.allowFallbackToSale = allowFallbackToSale
        self.clientSecret = clientSecret
        self.webAuthenticationCallback = webAuthenticationCallback
        self.prefersEphemeralWebAuthenticationSession = prefersEphemeralWebAuthenticationSession
        self.localeIdentifier = localeIdentifier
    }
}

extension POInvoiceAuthorizationRequest {

    @available(*, deprecated, message: "Remove the deprecated arguments. The API ignores them.")
    @_disfavoredOverload
    public init(
        invoiceId: String,
        source: String,
        saveSource: Bool = false,
        incremental: Bool = false,
        preferredScheme: POCardScheme? = nil,
        thirdPartySdkVersion: String? = nil,
        overrideMacBlocking: Bool = false,
        initialSchemeTransactionId: String? = nil,
        autoCaptureAt: Date? = nil,
        captureAmount: Decimal? = nil,
        allowFallbackToSale: Bool = false,
        clientSecret: String? = nil,
        metadata: [String: String]? = nil,
        webAuthenticationCallback: POWebAuthenticationCallback? = nil,
        prefersEphemeralWebAuthenticationSession: Bool = true,
        localeIdentifier: String? = nil
    ) {
        self.invoiceId = invoiceId
        self.source = source
        self.saveSource = saveSource
        self.incremental = incremental
        self._preferredScheme = .init(wrappedValue: preferredScheme?.rawValue)
        self.thirdPartySdkVersion = thirdPartySdkVersion
        self.overrideMacBlocking = overrideMacBlocking
        self.initialSchemeTransactionId = initialSchemeTransactionId
        self.autoCaptureAt = autoCaptureAt
        self._captureAmount = .init(wrappedValue: captureAmount)
        self.allowFallbackToSale = allowFallbackToSale
        self.clientSecret = clientSecret
        self.metadata = metadata
        self.webAuthenticationCallback = webAuthenticationCallback
        self.prefersEphemeralWebAuthenticationSession = prefersEphemeralWebAuthenticationSession
        self.localeIdentifier = localeIdentifier
    }

    @available(*, deprecated)
    @_disfavoredOverload
    public init(
        invoiceId: String,
        source: String,
        saveSource: Bool = false,
        incremental: Bool = false,
        enableThreeDS2 _: Bool = true,
        preferredScheme: String? = nil,
        thirdPartySdkVersion: String? = nil,
        invoiceDetailIds: [String]? = nil,
        overrideMacBlocking: Bool = false,
        initialSchemeTransactionId: String? = nil,
        autoCaptureAt: Date? = nil,
        captureAmount: Decimal? = nil,
        authorizeOnly: Bool = true,
        allowFallbackToSale: Bool = false,
        clientSecret: String? = nil,
        metadata: [String: String]? = nil,
        webAuthenticationCallback: POWebAuthenticationCallback? = nil,
        prefersEphemeralWebAuthenticationSession: Bool = true
    ) {
        self.invoiceId = invoiceId
        self.source = source
        self.saveSource = saveSource
        self.incremental = incremental
        self._preferredScheme = .init(wrappedValue: preferredScheme)
        self.thirdPartySdkVersion = thirdPartySdkVersion
        self.overrideMacBlocking = overrideMacBlocking
        self.initialSchemeTransactionId = initialSchemeTransactionId
        self.autoCaptureAt = autoCaptureAt
        self._captureAmount = .init(value: captureAmount)
        self.allowFallbackToSale = allowFallbackToSale
        self.clientSecret = clientSecret
        self.metadata = metadata
        self.webAuthenticationCallback = webAuthenticationCallback
        self.prefersEphemeralWebAuthenticationSession = prefersEphemeralWebAuthenticationSession
        self.localeIdentifier = nil
    }
}
