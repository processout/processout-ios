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
    ///
    /// - Note: If the customer cancels during a web redirect, the SDK validates the cancellation with the backend.
    func assignCustomerToken(
        request: POAssignCustomerTokenRequest, threeDSService: PO3DS2Service
    ) async throws(POFailure) -> POCustomerToken

    /// Tokenize alternative payment.
    func tokenize( // sourcery:completion: skip
        request: PONativeAlternativePaymentTokenizationRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentTokenizationResponseV2

    /// Deletes customer token.
    func deleteCustomerToken(request: PODeleteCustomerTokenRequest) async throws(POFailure)
}

extension POCustomerTokensService {

    @_spi(PO)
    public func createCustomerToken(request: POCreateCustomerTokenRequest) async throws(POFailure) -> POCustomerToken {
        throw POFailure(code: .Mobile.generic)
    }
}
