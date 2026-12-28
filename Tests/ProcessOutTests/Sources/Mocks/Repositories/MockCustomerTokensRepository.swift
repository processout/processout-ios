//
//  MockCustomerTokensRepository.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 27.12.2026.
//

@testable @_spi(PO) import ProcessOut

/// A mock that supports only `assignCustomerToken`. Other methods throw a generic failure.
final class MockCustomerTokensRepository: CustomerTokensRepository {

    typealias Closure = @Sendable (AssignCustomerTokenRequest) throws -> AssignCustomerTokenResponse

    var requests: [AssignCustomerTokenRequest] {
        lock.withLock { _requests }
    }

    var assignCustomerTokenFromClosure: Closure! {
        get { lock.withLock { _assignCustomerTokenFromClosure } }
        set { lock.withLock { _assignCustomerTokenFromClosure = newValue } }
    }

    // MARK: - CustomerTokensRepository

    func assignCustomerToken(
        request: AssignCustomerTokenRequest
    ) async throws(POFailure) -> AssignCustomerTokenResponse {
        let closure = lock.withLock {
            _requests.append(request)
            return _assignCustomerTokenFromClosure
        }
        do {
            return try closure!(request)
        } catch let failure as POFailure {
            throw failure
        } catch {
            throw POFailure(code: .Mobile.internal, underlyingError: error)
        }
    }

    func createCustomerToken(
        request: POCreateCustomerTokenRequest
    ) async throws(POFailure) -> POCustomerToken {
        throw POFailure(code: .Mobile.generic)
    }

    func tokenize(
        request: PONativeAlternativePaymentTokenizationRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentTokenizationResponseV2 {
        throw POFailure(code: .Mobile.generic)
    }

    func delete(
        request: PODeleteCustomerTokenRequest
    ) async throws(POFailure) {
        throw POFailure(code: .Mobile.generic)
    }

    // MARK: - Private Properties

    private let lock = POUnfairlyLocked()

    private nonisolated(unsafe) var _requests: [AssignCustomerTokenRequest] = []
    private nonisolated(unsafe) var _assignCustomerTokenFromClosure: Closure!
}
