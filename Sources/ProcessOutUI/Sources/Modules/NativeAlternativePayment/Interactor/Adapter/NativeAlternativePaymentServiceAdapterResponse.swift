//
//  NativeAlternativePaymentServiceAdapterResponse.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 10.06.2025.
//

@_spi(PO) import ProcessOut

struct NativeAlternativePaymentServiceAdapterResponse {

    /// Payment state.
    let state: PONativeAlternativePaymentStateV2

    /// The unique identifier of the customer action that the payment waits for, if any.
    let actionId: String?

    /// Payment method information.
    let paymentMethod: PONativeAlternativePaymentMethodV2

    /// Invoice information if available.
    let invoice: PONativeAlternativePaymentInvoiceV2?

    /// UI elements.
    let elements: [PONativeAlternativePaymentElementV2]?

    /// Redirect details.
    let redirect: PONativeAlternativePaymentRedirectV2?

    /// The other redirects of the customer action that did not fail, in the order to try them.
    let alternativeRedirects: [PONativeAlternativePaymentRedirectV2]?

    /// Currently available actions to advance payment.
    let availableActions: [PONativeAlternativePaymentAvailableActionV2]?
}

extension NativeAlternativePaymentServiceAdapterResponse {

    init(authorizationResponse: PONativeAlternativePaymentAuthorizationResponseV2) {
        self.state = authorizationResponse.state
        self.actionId = authorizationResponse.actionId
        self.paymentMethod = authorizationResponse.paymentMethod
        self.invoice = authorizationResponse.invoice
        self.elements = authorizationResponse.elements
        self.redirect = authorizationResponse.redirect
        self.alternativeRedirects = authorizationResponse.alternativeRedirects
        self.availableActions = authorizationResponse.availableActions
    }

    init(tokenizationResponse: PONativeAlternativePaymentTokenizationResponseV2) {
        self.state = tokenizationResponse.state
        self.actionId = tokenizationResponse.actionId
        self.paymentMethod = tokenizationResponse.paymentMethod
        self.invoice = nil
        self.elements = tokenizationResponse.elements
        self.redirect = tokenizationResponse.redirect
        self.alternativeRedirects = tokenizationResponse.alternativeRedirects
        self.availableActions = tokenizationResponse.availableActions
    }
}

extension NativeAlternativePaymentServiceAdapterResponse {

    /// Returns a Boolean value that indicates whether the payment waits for the customer action with the given ID.
    ///
    /// The payment waits for the action while the response has the same action ID. If `actionId` is `nil`, the payment
    /// waits while the response has no action ID and is pending. Responses without action IDs come from APIs that do
    /// not support them.
    func isAwaitingAction(withId actionId: String?) -> Bool {
        if let actionId {
            return self.actionId == actionId
        }
        return self.actionId == nil && state.isPending
    }
}
