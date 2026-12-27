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
        let response = try await repository.authorizeInvoice(
            request: .init(request: request, threeDSServiceVersion: threeDSService.version)
        )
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
            let recoveredResponse = await recoverInvoiceAuthorization(
                from: error, whileHandling: customerAction, lastRequest: request, threeDSService: threeDSService
            )
            if let recoveredResponse {
                return recoveredResponse
            }
            logger.warn("Did fail to authorize invoice: \(error)", attributes: [.invoiceId: request.invoiceId])
            throw error
        }
        return try await _authorizeInvoice(request: newRequest, threeDSService: threeDSService)
    }

    /// Attempts to continue the authorization if the customer closed the web page.
    ///
    /// - Returns: The response of the backend if it doesn't require another action. If the failure isn't recoverable
    /// or the backend doesn't complete the authorization, returns `nil`.
    private func recoverInvoiceAuthorization(
        from failure: POFailure,
        whileHandling customerAction: _CustomerAction,
        lastRequest: POInvoiceAuthorizationRequest,
        threeDSService: PO3DS2Service
    ) async -> POInvoiceAuthorizationResponse? {
        guard customerActionsService.canRecover(from: failure, whileHandling: customerAction) else {
            return nil
        }
        // Empty source continues the started payment, whereas the last source could be an already used fingerprint.
        let newRequest = lastRequest.replacing(source: "")
        do throws(POFailure) {
            let response = try await repository.authorizeInvoice(
                request: .init(request: newRequest, threeDSServiceVersion: threeDSService.version)
            )
            if response.customerAction == nil {
                return .init(customerTokenId: response.customerTokenId, outcome: response.outcome)
            }
            logger.info(
                "Unable to recover invoice authorization, customer action is still required.",
                attributes: [.invoiceId: lastRequest.invoiceId]
            )
        } catch {
            logger.info(
                "Did fail to recover invoice authorization: \(error)",
                attributes: [.invoiceId: lastRequest.invoiceId]
            )
        }
        return nil
    }
}

private extension POInvoiceAuthorizationRequest { // swiftlint:disable:this no_extension_access_modifier

    func replacing(source newSource: String) -> Self {
        var updatedRequest = self
        updatedRequest.source = newSource
        return updatedRequest
    }
}

private extension InvoiceAuthorizationRequest { // swiftlint:disable:this no_extension_access_modifier

    // Bridges the deprecated properties, which the SDK still sends.
    #if hasAttribute(diagnose)
    @diagnose(DeprecatedDeclaration, as: ignored)
    #endif
    init(request: POInvoiceAuthorizationRequest, threeDSServiceVersion: String?) {
        self.init(
            invoiceId: request.invoiceId,
            source: request.source,
            saveSource: request.saveSource,
            incremental: request.incremental,
            preferredScheme: request.$preferredScheme.typed,
            thirdPartySdkVersion: request.thirdPartySdkVersion ?? threeDSServiceVersion,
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
