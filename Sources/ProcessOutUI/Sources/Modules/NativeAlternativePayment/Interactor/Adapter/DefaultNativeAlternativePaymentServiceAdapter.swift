//
//  DefaultNativeAlternativePaymentServiceAdapter.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 10.06.2025.
//

import Foundation
@_spi(PO) import ProcessOut

final class DefaultNativeAlternativePaymentServiceAdapter: NativeAlternativePaymentServiceAdapter {

    init(
        invoicesService: POInvoicesService,
        tokensService: POCustomerTokensService,
        paymentConfirmationTimeout: TimeInterval
    ) {
        self.invoicesService = invoicesService
        self.tokensService = tokensService
        self.paymentConfirmationTimeout = paymentConfirmationTimeout
    }

    // MARK: - NativeAlternativePaymentAdapter

    func continuePayment(
        with request: NativeAlternativePaymentServiceAdapterRequest
    ) async throws(POFailure) -> NativeAlternativePaymentServiceAdapterResponse {
        switch request.flow {
        case .authorization(let flow):
            let authorizationRequest = PONativeAlternativePaymentAuthorizationRequestV2(
                invoiceId: flow.invoiceId,
                gatewayConfigurationId: flow.gatewayConfigurationId,
                configuration: flow.configuration,
                source: flow.customerTokenId,
                submitData: request.submitData,
                redirect: request.redirect,
                localeIdentifier: request.localeIdentifier
            )
            let authorizationResponse = try await invoicesService.authorizeInvoice(request: authorizationRequest)
            return .init(authorizationResponse: authorizationResponse)
        case .tokenization(let flow):
            let tokenizationRequest = PONativeAlternativePaymentTokenizationRequestV2(
                customerId: flow.customerId,
                customerTokenId: flow.customerTokenId,
                gatewayConfigurationId: flow.gatewayConfigurationId,
                configuration: flow.configuration,
                submitData: request.submitData,
                redirect: request.redirect,
                localeIdentifier: request.localeIdentifier
            )
            let tokenizationResponse = try await tokensService.tokenize(request: tokenizationRequest)
            return .init(tokenizationResponse: tokenizationResponse)
        }
    }

    func expectPaymentCompletion(
        with request: NativeAlternativePaymentServiceAdapterRequest
    ) async throws(POFailure) -> NativeAlternativePaymentServiceAdapterResponse {
        try await retry(
            operation: { () async throws(POFailure) in
                let response = try await self.continuePayment(with: request)
                let pendingStates: [PONativeAlternativePaymentStateV2] = [.pending, .authorizationPending]
                return pendingStates.contains(response.state) ? nil : response // Any other state is handled by caller
            },
            shouldRetry: { failure in
                let retriableCodes: [POFailureCode] = [
                    .Mobile.networkUnreachable, .Mobile.timeout, .Mobile.internal
                ]
                return retriableCodes.contains(failure.failureCode)
            },
            timeout: min(paymentConfirmationTimeout, 15 * 60),
            timeoutError: POFailure(
                message: "Unable to confirm payment completion within the expected time.", code: .Mobile.timeout
            ),
            cancellationError: POFailure(
                message: "Payment completion expectation was cancelled.", code: .Mobile.cancelled
            ),
            retryStrategy: .init(function: .exponential(interval: 0.15, rate: 1.45), minimum: 3, maximum: 90)
        )
    }

    func resolveUrl(
        with request: PONativeAlternativePaymentUrlResolutionRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentUrlResolutionResponseV2 {
        try await invoicesService.resolveUrl(request: request)
    }

    // MARK: - Private Properties

    private let invoicesService: POInvoicesService
    private let tokensService: POCustomerTokensService
    private let paymentConfirmationTimeout: TimeInterval
}
