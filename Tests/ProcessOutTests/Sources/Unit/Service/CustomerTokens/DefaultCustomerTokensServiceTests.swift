//
//  DefaultCustomerTokensServiceTests.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 27.12.2026.
//

import Foundation
import Testing
@testable @_spi(PO) import ProcessOut

struct DefaultCustomerTokensServiceTests {

    init() {
        repository = MockCustomerTokensRepository()
        customerActionsService = MockCustomerActionsService()
        customerActionsService.canRecoverFromClosure = { _, _ in true }
        sut = DefaultCustomerTokensService(
            repository: repository,
            customerActionsService: customerActionsService,
            eventEmitter: LocalEventEmitter(logger: .stub),
            logger: .stub
        )
    }

    // MARK: - Web Authentication Cancellation

    @Test
    func assignCustomerToken_whenWebAuthenticationIsCancelledAfterCompletion_succeeds() async throws {
        // Given
        setResponses(first: .action(.redirect), second: .token(.success))
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }

        // When
        let response = try await assign()

        // Then
        #expect(response.verificationStatus == .success)
        #expect(repository.requests.map(\.source) == ["card_test", ""])
    }

    @Test
    func assignCustomerToken_whenWebChallengeIsCancelledAfterFingerprint_doesNotSendFingerprintAgain() async throws {
        // Given
        repository.assignCustomerTokenFromClosure = { request in
            switch request.source {
            case "card_test":
                return .action(.fingerprint)
            case "gway_req_fingerprint":
                return .action(.redirect)
            default:
                return .token(.success)
            }
        }
        customerActionsService.handleFromClosure = { request, _ in
            guard request.customerAction.type == .fingerprint else {
                throw Self.cancellation
            }
            return "gway_req_fingerprint"
        }

        // When
        _ = try await assign()

        // Then
        #expect(repository.requests.map(\.source) == ["card_test", "gway_req_fingerprint", ""])
    }

    @Test(arguments: [_CustomerAction.ActionType.redirect, .fingerprint])
    func assignCustomerToken_whenBackendRequiresActionAfterCancellation_failsWithCancellation(
        nextActionType: _CustomerAction.ActionType
    ) async {
        // Given
        setResponses(first: .action(.redirect), second: .action(nextActionType))
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }

        // When
        let failure = await #expect(throws: POFailure.self) { try await assign() }

        // Then
        #expect(failure?.failureCode == .Mobile.cancelled)
        #expect(repository.requests.count == 2)
    }

    @Test
    func assignCustomerToken_whenCheckAfterCancellationFails_failsWithCancellation() async {
        // Given
        repository.assignCustomerTokenFromClosure = { request in
            guard request.source.isEmpty else {
                return .action(.redirect)
            }
            throw POFailure(code: .init(rawValue: "card.failed-3ds"))
        }
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }

        // When
        let failure = await #expect(throws: POFailure.self) { try await assign() }

        // Then
        #expect(failure?.failureCode == .Mobile.cancelled)
        #expect(repository.requests.count == 2)
    }

    @Test
    func assignCustomerToken_whenFailureIsNotRecoverable_doesNotCheckBackend() async {
        // Given
        setResponses(first: .action(.redirect), second: .token(.success))
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }
        customerActionsService.canRecoverFromClosure = { _, _ in false }

        // When
        let failure = await #expect(throws: POFailure.self) { try await assign() }

        // Then
        #expect(failure?.failureCode == .Mobile.cancelled)
        #expect(repository.requests.count == 1)
    }

    // MARK: - Private Properties

    private static let cancellation = POFailure(code: .Mobile.cancelled)

    private let repository: MockCustomerTokensRepository
    private let customerActionsService: MockCustomerActionsService
    private let sut: DefaultCustomerTokensService

    // MARK: - Private Methods

    private func setResponses(first: AssignCustomerTokenResponse, second: AssignCustomerTokenResponse) {
        repository.assignCustomerTokenFromClosure = { request in
            request.source.isEmpty ? second : first
        }
    }

    private func assign() async throws -> POCustomerToken {
        try await sut.assignCustomerToken(
            request: .init(customerId: "cust_test", tokenId: "tok_test", source: "card_test", verify: true),
            threeDSService: Mock3DS2Service()
        )
    }
}

private extension AssignCustomerTokenResponse { // swiftlint:disable:this no_extension_access_modifier

    static func action(_ type: _CustomerAction.ActionType) -> Self {
        .init(customerAction: .init(type: type, value: "https://example.com"), token: nil)
    }

    static func token(_ status: POCustomerToken.VerificationStatus) -> Self {
        let token = POCustomerToken(
            id: "tok_test",
            customerId: "cust_test",
            gatewayConfigurationId: nil,
            cardId: "card_test",
            invoiceId: nil,
            type: .init("card"),
            description: nil,
            verificationStatus: status,
            isDefault: false,
            returnUrl: nil,
            cancelUrl: nil,
            metadata: [:],
            createdAt: .now,
            summary: nil,
            isChargeable: true,
            manualInvoiceCancellation: nil,
            canGetBalance: nil
        )
        return .init(customerAction: nil, token: token)
    }
}
