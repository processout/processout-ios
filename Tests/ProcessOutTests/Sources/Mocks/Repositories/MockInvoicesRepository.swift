//
//  MockInvoicesRepository.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 27.12.2026.
//

@testable @_spi(PO) import ProcessOut

/// A mock that supports only `authorizeInvoice`. Other methods throw a generic failure.
final class MockInvoicesRepository: InvoicesRepository {

    typealias Closure = @Sendable (InvoiceAuthorizationRequest) throws -> InvoiceAuthorizationResponse

    var requests: [InvoiceAuthorizationRequest] {
        lock.withLock { _requests }
    }

    var authorizeInvoiceFromClosure: Closure! {
        get { lock.withLock { _authorizeInvoiceFromClosure } }
        set { lock.withLock { _authorizeInvoiceFromClosure = newValue } }
    }

    // MARK: - InvoicesRepository

    func authorizeInvoice(
        request: InvoiceAuthorizationRequest
    ) async throws(POFailure) -> InvoiceAuthorizationResponse {
        let closure = lock.withLock {
            _requests.append(request)
            return _authorizeInvoiceFromClosure
        }
        do {
            return try closure!(request)
        } catch let failure as POFailure {
            throw failure
        } catch {
            throw POFailure(code: .Mobile.internal, underlyingError: error)
        }
    }

    func createInvoice(
        request: POInvoiceCreationRequest
    ) async throws(POFailure) -> POInvoice {
        throw POFailure(code: .Mobile.generic)
    }

    func invoice(
        request: POInvoiceRequest
    ) async throws(POFailure) -> POInvoice {
        throw POFailure(code: .Mobile.generic)
    }

    func authorizeInvoice(
        request: PONativeAlternativePaymentAuthorizationRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentAuthorizationResponseV2 {
        throw POFailure(code: .Mobile.generic)
    }

    func resolveUrl(
        request: PONativeAlternativePaymentUrlResolutionRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentUrlResolutionResponseV2 {
        throw POFailure(code: .Mobile.generic)
    }

    func nativeAlternativePaymentMethodTransactionDetails(
        request: PONativeAlternativePaymentMethodTransactionDetailsRequest
    ) async throws(POFailure) -> PONativeAlternativePaymentMethodTransactionDetails {
        throw POFailure(code: .Mobile.generic)
    }

    func initiatePayment(
        request: PONativeAlternativePaymentMethodRequest
    ) async throws(POFailure) -> PONativeAlternativePaymentMethodResponse {
        throw POFailure(code: .Mobile.generic)
    }

    func captureNativeAlternativePayment(
        request: NativeAlternativePaymentCaptureRequest
    ) async throws(POFailure) -> PONativeAlternativePaymentMethodResponse {
        throw POFailure(code: .Mobile.generic)
    }

    // MARK: - Private Properties

    private let lock = POUnfairlyLocked()

    private nonisolated(unsafe) var _requests: [InvoiceAuthorizationRequest] = []
    private nonisolated(unsafe) var _authorizeInvoiceFromClosure: Closure!
}
