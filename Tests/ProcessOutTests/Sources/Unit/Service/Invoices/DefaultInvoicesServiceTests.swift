//
//  DefaultInvoicesServiceTests.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 27.12.2026.
//

import Foundation
import Testing
@testable @_spi(PO) import ProcessOut

struct DefaultInvoicesServiceTests {

    init() {
        repository = MockInvoicesRepository()
        customerActionsService = MockCustomerActionsService()
        customerActionsService.canRecoverFromClosure = { _, _ in true }
        sut = DefaultInvoicesService(
            repository: repository,
            customerActionsService: customerActionsService,
            eventEmitter: LocalEventEmitter(logger: .stub),
            logger: .stub
        )
    }

    // MARK: - Web Authentication Cancellation

    @Test
    func authorizeInvoice_whenWebAuthenticationIsCancelledAfterCompletion_succeeds() async throws {
        // Given
        setResponses(first: .action(.redirect), second: .outcome(.success))
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }

        // When
        let response = try await authorize()

        // Then
        #expect(response.outcome == .success)
        #expect(repository.requests.map(\.source) == ["card_test", ""])
    }

    @Test
    func authorizeInvoice_whenWebChallengeIsCancelledAfterFingerprint_doesNotSendFingerprintAgain() async throws {
        // Given
        repository.authorizeInvoiceFromClosure = { request in
            switch request.source {
            case "card_test":
                return .action(.fingerprint)
            case "gway_req_fingerprint":
                return .action(.redirect)
            default:
                return .outcome(.success)
            }
        }
        customerActionsService.handleFromClosure = { request, _ in
            guard request.customerAction.type == .fingerprint else {
                throw Self.cancellation
            }
            return "gway_req_fingerprint"
        }

        // When
        _ = try await authorize()

        // Then
        #expect(repository.requests.map(\.source) == ["card_test", "gway_req_fingerprint", ""])
    }

    @Test(arguments: [_CustomerAction.ActionType.redirect, .fingerprint])
    func authorizeInvoice_whenBackendRequiresActionAfterCancellation_failsWithCancellation(
        nextActionType: _CustomerAction.ActionType
    ) async {
        // Given
        setResponses(first: .action(.redirect), second: .action(nextActionType))
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }

        // When
        let failure = await #expect(throws: POFailure.self) { try await authorize() }

        // Then
        #expect(failure?.failureCode == .Mobile.cancelled)
        #expect(repository.requests.count == 2)
    }

    @Test
    func authorizeInvoice_whenCheckAfterCancellationFails_failsWithCancellation() async {
        // Given
        repository.authorizeInvoiceFromClosure = { request in
            guard request.source.isEmpty else {
                return .action(.redirect)
            }
            throw POFailure(code: .init(rawValue: "card.failed-3ds"))
        }
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }

        // When
        let failure = await #expect(throws: POFailure.self) { try await authorize() }

        // Then
        #expect(failure?.failureCode == .Mobile.cancelled)
        #expect(repository.requests.count == 2)
    }

    @Test
    func authorizeInvoice_whenFailureIsNotRecoverable_doesNotCheckBackend() async {
        // Given
        setResponses(first: .action(.redirect), second: .outcome(.success))
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }
        customerActionsService.canRecoverFromClosure = { _, _ in false }

        // When
        let failure = await #expect(throws: POFailure.self) { try await authorize() }

        // Then
        #expect(failure?.failureCode == .Mobile.cancelled)
        #expect(repository.requests.count == 1)
    }

    @Test
    func authorizeInvoice_whenGatewaySourceIsCancelled_doesNotSendGatewaySourceAgain() async throws {
        // Given
        setResponses(first: .action(.redirect), second: .outcome(.success))
        customerActionsService.handleFromClosure = { _, _ in throw Self.cancellation }

        // When
        _ = try await authorize(source: "gway_conf_test")

        // Then
        #expect(repository.requests.map(\.source) == ["gway_conf_test", ""])
    }

    // MARK: - Private Properties

    private static let cancellation = POFailure(code: .Mobile.cancelled)

    private let repository: MockInvoicesRepository
    private let customerActionsService: MockCustomerActionsService
    private let sut: DefaultInvoicesService

    // MARK: - Private Methods

    private func setResponses(first: InvoiceAuthorizationResponse, second: InvoiceAuthorizationResponse) {
        repository.authorizeInvoiceFromClosure = { request in
            request.source.isEmpty ? second : first
        }
    }

    private func authorize(source: String = "card_test") async throws -> POInvoiceAuthorizationResponse {
        try await sut.authorizeInvoice(
            request: .init(invoiceId: "iv_test", source: source), threeDSService: Mock3DS2Service()
        )
    }
}

private extension InvoiceAuthorizationResponse { // swiftlint:disable:this no_extension_access_modifier

    static func action(_ type: _CustomerAction.ActionType) -> Self {
        .init(customerAction: .init(type: type, value: "https://example.com"), customerTokenId: nil, outcome: .pending)
    }

    static func outcome(_ outcome: POInvoiceAuthorizationOutcome) -> Self {
        .init(customerAction: nil, customerTokenId: nil, outcome: outcome)
    }
}
