//
//  POAssignCustomerTokenRequest.swift
//  ProcessOut
//
//  Created by Julien.Rodrigues on 27/10/2022.
//

import Foundation

/// Request to use to assign new source to existing customer token and potentially verify it.
public struct POAssignCustomerTokenRequest: Codable, Sendable { // sourcery: AutoCodingKeys

    /// Id of the customer who token belongs to.
    @POExcludedEncodable
    public private(set) var customerId: String

    /// Tokens that belong to the customer.
    @POExcludedEncodable
    public private(set) var tokenId: String

    /// Payment source to associate with token. The source can be a card, an APM or a gateway request. For the source
    /// to be valid, you must not have used it for any previous payment or to create any other customer tokens.
    public internal(set) var source: String

    /// Card scheme or co-scheme that should get priority if it is available.
    @available(*, deprecated, message: "Use $preferredScheme.typed instead.")
    @POTypedRepresentation<String?, POCardScheme>
    public private(set) var preferredScheme: String?

    /// Boolean value that indicates whether token should be verified. Make sure to also pass valid
    /// ``POAssignCustomerTokenRequest/invoiceId`` if you want verification to happen. Default value
    /// is `false`.
    public let verify: Bool

    /// Invoice identifier that will be used for token verification.
    public let invoiceId: String?

    /// Boolean value used as flag that when set to `true` indicates that a request is coming directly
    /// from the frontend.  It is used to understand if we can instantly step-up to 3DS or not.
    ///
    /// Value is hardcoded to `true`.
    @available(*, deprecated, message: "Property is an implementation detail and shouldn't be used.")
    public let enableThreeDS2 = true // sourcery:coding: key="enable_three_d_s_2"

    /// Can be used for a 3DS2 request to indicate which third party SDK is used for the call.
    @available(*, deprecated, message: "Implement PO3DS2Service.version instead.")
    public private(set) var thirdPartySdkVersion: String?

    /// Additional metadata.
    public let metadata: [String: String]?

    /// An object used to evaluate navigation events in a web authentication session.
    @POExcludedEncodable
    public private(set) var webAuthenticationCallback: POWebAuthenticationCallback? // sourcery:coding:skip

    /// A boolean value that indicates whether the web authentication session should ask the browser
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
    @POExcludedEncodable
    public private(set) var localeIdentifier: String?

    /// Creates request instance.
    public init(
        customerId: String,
        tokenId: String,
        source: String,
        preferredScheme: String? = nil,
        verify: Bool = false,
        invoiceId: String? = nil,
        metadata: [String: String]? = nil,
        webAuthenticationCallback: POWebAuthenticationCallback? = nil,
        prefersEphemeralWebAuthenticationSession: Bool = true,
        localeIdentifier: String? = nil
    ) {
        self.customerId = customerId
        self.tokenId = tokenId
        self.source = source
        self._preferredScheme = .init(wrappedValue: preferredScheme)
        self.verify = verify
        self.invoiceId = invoiceId
        self.metadata = metadata
        self.webAuthenticationCallback = webAuthenticationCallback
        self.prefersEphemeralWebAuthenticationSession = prefersEphemeralWebAuthenticationSession
        self.localeIdentifier = localeIdentifier
    }
}

extension POAssignCustomerTokenRequest {

    @available(*, deprecated, message: "Remove the deprecated arguments.")
    @_disfavoredOverload
    public init(
        customerId: String,
        tokenId: String,
        source: String,
        preferredScheme: String? = nil,
        verify: Bool = false,
        invoiceId: String? = nil,
        enableThreeDS2 _: Bool = true,
        thirdPartySdkVersion: String? = nil,
        metadata: [String: String]? = nil,
        webAuthenticationCallback: POWebAuthenticationCallback? = nil,
        prefersEphemeralWebAuthenticationSession: Bool = true,
        localeIdentifier: String? = nil
    ) {
        self.customerId = customerId
        self.tokenId = tokenId
        self.source = source
        self._preferredScheme = .init(wrappedValue: preferredScheme)
        self.verify = verify
        self.invoiceId = invoiceId
        self.thirdPartySdkVersion = thirdPartySdkVersion
        self.metadata = metadata
        self.webAuthenticationCallback = webAuthenticationCallback
        self.prefersEphemeralWebAuthenticationSession = prefersEphemeralWebAuthenticationSession
        self.localeIdentifier = localeIdentifier
    }
}
