//
//  DefaultInvoicesService.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 02.11.2022.
//

import Foundation

final class DefaultInvoicesService: POInvoicesService {

    init(
        repository: InvoicesRepository,
        customerActionsService: CustomerActionsService,
        eventEmitter: POEventEmitter,
        logger: POLogger,
    ) {
        self.repository = repository
        self.customerActionsService = customerActionsService
        self.eventEmitter = eventEmitter
        self.logger = logger
    }

    // MARK: - POInvoicesService

    func createInvoice(request: POInvoiceCreationRequest) async throws(POFailure) -> POInvoice {
        try await repository.createInvoice(request: request)
    }

    func invoice(request: POInvoiceRequest) async throws(POFailure) -> POInvoice {
        try await repository.invoice(request: request)
    }

    func authorizeInvoice(
        request: POInvoiceAuthorizationRequest, threeDSService: PO3DS2Service
    ) async throws(POFailure) -> POInvoiceAuthorizationResponse {
        do throws(POFailure) {
            let response = try await _authorizeInvoice(request: request, threeDSService: threeDSService)
            await threeDSService.clean()
            return response
        } catch {
            await threeDSService.clean()
            throw error
        }
    }

    func authorizeInvoice(
        request: PONativeAlternativePaymentAuthorizationRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentAuthorizationResponseV2 {
        try await repository.authorizeInvoice(request: request)
    }

    func resolveUrl(
        request: PONativeAlternativePaymentUrlResolutionRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentUrlResolutionResponseV2 {
        try await repository.resolveUrl(request: request)
    }

    func captureInvoice(request: POInvoiceCaptureRequest) async throws(POFailure) {
        try await repository.captureInvoice(request: request)
    }

    // MARK: - Deprecated

    func nativeAlternativePaymentMethodTransactionDetails(
        request: PONativeAlternativePaymentMethodTransactionDetailsRequest
    ) async throws(POFailure) -> PONativeAlternativePaymentMethodTransactionDetails {
        try await repository.nativeAlternativePaymentMethodTransactionDetails(request: request)
    }

    func initiatePayment(
        request: PONativeAlternativePaymentMethodRequest
    ) async throws(POFailure) -> PONativeAlternativePaymentMethodResponse {
        try await repository.initiatePayment(request: request)
    }

    func captureNativeAlternativePayment(request: PONativeAlternativePaymentCaptureRequest) async throws(POFailure) {
        _ = try await retry(
            operation: { [repository] () async throws(POFailure) in
                let request = NativeAlternativePaymentCaptureRequest(
                    invoiceId: request.invoiceId, source: request.gatewayConfigurationId
                )
                let response = try await repository.captureNativeAlternativePayment(request: request)
                return response.state == .captured ? response : nil
            },
            shouldRetry: { failure in
                let retriableCodes: [POFailureCode] = [
                    .Mobile.networkUnreachable, .Mobile.timeout, .Mobile.internal
                ]
                return retriableCodes.contains(failure.failureCode)
            },
            timeout: min(request.timeout ?? .greatestFiniteMagnitude, Constants.maximumCaptureTimeout),
            timeoutError: POFailure(
                message: "Unable to capture alternative payment within the expected time.", code: .Mobile.timeout
            ),
            cancellationError: POFailure(
                message: "Alternative payment capture was cancelled.", code: .Mobile.cancelled
            ),
            retryStrategy: .init(function: .exponential(interval: 0.15, rate: 1.45), minimum: 3, maximum: 90)
        )
    }

    // MARK: - Private Nested Types

    private enum Constants {
        static let maximumCaptureTimeout: TimeInterval = 60 * 15 // 15 minutes
    }

    // MARK: - Private Properties

    private let repository: InvoicesRepository
    private let customerActionsService: CustomerActionsService
    private let eventEmitter: POEventEmitter
    private let logger: POLogger

    // MARK: - Private Methods

    private func _authorizeInvoice(
        request: POInvoiceAuthorizationRequest, threeDSService: PO3DS2Service
    ) async throws(POFailure) -> POInvoiceAuthorizationResponse {
        let request = request.replacing(
            thirdPartySdkVersion: request.thirdPartySdkVersion ?? threeDSService.version
        )
        let response = try await repository.authorizeInvoice(request: .init(request: request))
        guard let customerAction = response.customerAction else {
            return .init(customerTokenId: response.customerTokenId, outcome: response.outcome)
        }
        let newRequest: POInvoiceAuthorizationRequest
        do throws(POFailure) {
            let customerActionRequest = CustomerActionRequest(
                customerAction: customerAction,
                webAuthenticationCallback: request.webAuthenticationCallback,
                prefersEphemeralWebAuthenticationSession: request.prefersEphemeralWebAuthenticationSession
            )
            let newSource = try await customerActionsService.handle(
                request: customerActionRequest, threeDSService: threeDSService
            )
            newRequest = request.replacing(source: newSource)
        } catch {
            logger.warn("Did fail to authorize invoice: \(error)", attributes: [.invoiceId: request.invoiceId])
            throw error
        }
        return try await _authorizeInvoice(request: newRequest, threeDSService: threeDSService)
    }
}

private extension POInvoiceAuthorizationRequest { // swiftlint:disable:this no_extension_access_modifier

    func replacing(source newSource: String? = nil, thirdPartySdkVersion newSdkVersion: String? = nil) -> Self {
        let updatedRequest = POInvoiceAuthorizationRequest(
            invoiceId: invoiceId,
            source: newSource ?? source,
            saveSource: saveSource,
            incremental: incremental,
            preferredScheme: $preferredScheme.typed,
            thirdPartySdkVersion: newSdkVersion ?? thirdPartySdkVersion,
            overrideMacBlocking: overrideMacBlocking,
            initialSchemeTransactionId: initialSchemeTransactionId,
            autoCaptureAt: autoCaptureAt,
            captureAmount: captureAmount,
            allowFallbackToSale: allowFallbackToSale,
            clientSecret: clientSecret,
            metadata: metadata,
            webAuthenticationCallback: webAuthenticationCallback,
            prefersEphemeralWebAuthenticationSession: prefersEphemeralWebAuthenticationSession,
            localeIdentifier: localeIdentifier
        )
        return updatedRequest
    }
}

private extension InvoiceAuthorizationRequest { // swiftlint:disable:this no_extension_access_modifier

    init(request: POInvoiceAuthorizationRequest) {
        self.init(
            invoiceId: request.invoiceId,
            source: request.source,
            saveSource: request.saveSource,
            incremental: request.incremental,
            preferredScheme: request.$preferredScheme.typed,
            thirdPartySdkVersion: request.thirdPartySdkVersion,
            overrideMacBlocking: request.overrideMacBlocking,
            initialSchemeTransactionId: request.initialSchemeTransactionId,
            autoCaptureAt: request.autoCaptureAt,
            captureAmount: request.captureAmount,
            allowFallbackToSale: request.allowFallbackToSale,
            clientSecret: request.clientSecret,
            metadata: request.metadata,
            localeIdentifier: request.localeIdentifier
        )
    }
}
