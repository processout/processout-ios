//
//  CustomerActionsService.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 02.11.2022.
//

protocol CustomerActionsService: POService {

    /// Implementation should attempt to handle given customer action.
    /// - Parameters:
    ///   - request: customer action request.
    ///   - threeDSService: delegate that would perform 3DS2 handling
    func handle(request: CustomerActionRequest, threeDSService: PO3DS2Service) async throws(POFailure) -> String

    /// Returns a Boolean value that indicates whether the payment could continue after the failure.
    ///
    /// The customer can close the web page after authentication completes but before the page redirects to the app. In
    /// this case, the backend could already have the result of the action.
    ///
    /// - Parameters:
    ///   - failure: The failure that `handle(request:threeDSService:)` threw.
    ///   - customerAction: The customer action that the service failed to handle.
    func canRecover(from failure: POFailure, whileHandling customerAction: _CustomerAction) -> Bool
}
