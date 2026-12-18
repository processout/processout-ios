//
//  POCustomerTokensServiceDelegate.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 17.12.2026.
//

/// A delegate that receives events of a customer tokens service.
@_spi(PO)
public protocol POCustomerTokensServiceDelegate: AnyObject, Sendable {

    /// Tells the delegate that the service deleted a customer token.
    ///
    /// - Parameters:
    ///   - service: The service that deleted the customer token.
    ///   - tokenId: The unique identifier of the deleted customer token.
    ///   - customerId: The unique identifier of the customer that the token belonged to.
    @MainActor
    func customerTokensService(
        _ service: POCustomerTokensService, didDeleteCustomerToken tokenId: String, customerId: String
    )
}
