//
//  POCustomerTokensServiceType.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 02.11.2022.
//

@available(*, deprecated, renamed: "POCustomerTokensService")
public typealias POCustomerTokensServiceType = POCustomerTokensService

/// Provides an ability to interact with customer tokens.
///
/// You can only use a card or APM token once but you can make payments as many times as necessary with a customer
/// token. This is a useful way to store payment details for a customer as a convenience but it is also essential
/// for Merchant Initiated Transactions (MITs).
public protocol POCustomerTokensService: POService { // sourcery: AutoCompletion

    /// Creates customer token using given request.
    @_spi(PO)
    func createCustomerToken(request: POCreateCustomerTokenRequest) async throws(POFailure) -> POCustomerToken

    /// Assigns new source to existing customer token and optionally verifies it.
    func assignCustomerToken(
        request: POAssignCustomerTokenRequest, threeDSService: PO3DS2Service
    ) async throws(POFailure) -> POCustomerToken

    /// Tokenize alternative payment.
    func tokenize( // sourcery:completion: skip
        request: PONativeAlternativePaymentTokenizationRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentTokenizationResponseV2

    /// Deletes customer token.
    func deleteCustomerToken(request: PODeleteCustomerTokenRequest) async throws(POFailure)

    /// Adds the given delegate. If the service already has the delegate, the method does nothing.
    ///
    /// The service holds the delegate weakly.
    @_spi(PO)
    func add(delegate: POCustomerTokensServiceDelegate)

    /// Removes the given delegate. If the service does not have the delegate, the method does nothing.
    @_spi(PO)
    func remove(delegate: POCustomerTokensServiceDelegate)
}

extension POCustomerTokensService {

    @_spi(PO)
    public func createCustomerToken(request: POCreateCustomerTokenRequest) async throws(POFailure) -> POCustomerToken {
        throw POFailure(code: .Mobile.generic)
    }

    @_spi(PO)
    public func add(delegate: POCustomerTokensServiceDelegate) {
        // Ignored by default.
    }

    @_spi(PO)
    public func remove(delegate: POCustomerTokensServiceDelegate) {
        // Ignored by default.
    }
}
