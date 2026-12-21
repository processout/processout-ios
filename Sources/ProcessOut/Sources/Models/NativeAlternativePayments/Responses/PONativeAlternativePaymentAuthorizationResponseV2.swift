//
//  PONativeAlternativePaymentAuthorizationResponseV2.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 13.05.2025.
//

import Foundation

public struct PONativeAlternativePaymentAuthorizationResponseV2: Sendable, Decodable {

    /// Payment state.
    public let state: PONativeAlternativePaymentStateV2

    /// The unique identifier of the customer action that the payment waits for, if any.
    ///
    /// The identifier stays the same while the payment waits for the same action, for example when another redirect
    /// of that action is shown. A new or absent identifier means that the payment has left that action.
    public let actionId: String?

    /// Payment method information.
    public let paymentMethod: PONativeAlternativePaymentMethodV2

    /// Invoice information.
    public let invoice: PONativeAlternativePaymentInvoiceV2

    /// UI elements to display to user.
    public let elements: [PONativeAlternativePaymentElementV2]?

    /// Redirect details.
    public let redirect: PONativeAlternativePaymentRedirectV2?

    /// The other redirects of the customer action that did not fail, in the order to try them.
    public let alternativeRedirects: [PONativeAlternativePaymentRedirectV2]?

    /// Currently available actions to advance payment.
    public let availableActions: [PONativeAlternativePaymentAvailableActionV2]?
}
