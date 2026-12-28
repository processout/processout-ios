//
//  DefaultCustomerTokensService.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 02.11.2022.
//

final class DefaultCustomerTokensService: POCustomerTokensService {

    init(
        repository: CustomerTokensRepository,
        customerActionsService: CustomerActionsService,
        eventEmitter: POEventEmitter,
        logger: POLogger
    ) {
        self.repository = repository
        self.customerActionsService = customerActionsService
        self.eventEmitter = eventEmitter
        self.logger = logger
    }

    // MARK: - POCustomerTokensService

    func createCustomerToken(request: POCreateCustomerTokenRequest) async throws(POFailure) -> POCustomerToken {
        try await repository.createCustomerToken(request: request)
    }

    func assignCustomerToken(
        request: POAssignCustomerTokenRequest, threeDSService: PO3DS2Service
    ) async throws(POFailure) -> POCustomerToken {
        do throws(POFailure) {
            let customerToken = try await _assignCustomerToken(request: request, threeDSService: threeDSService)
            await threeDSService.clean()
            return customerToken
        } catch {
            await threeDSService.clean()
            throw error
        }
    }

    func tokenize(
        request: PONativeAlternativePaymentTokenizationRequestV2
    ) async throws(POFailure) -> PONativeAlternativePaymentTokenizationResponseV2 {
        try await repository.tokenize(request: request)
    }

    func deleteCustomerToken(request: PODeleteCustomerTokenRequest) async throws(POFailure) {
        try await repository.delete(request: request)
        eventEmitter.emit(event: POCustomerTokenDeletedEvent(customerId: request.customerId, tokenId: request.tokenId))
    }

    // MARK: - Private Properties

    private let repository: CustomerTokensRepository
    private let customerActionsService: CustomerActionsService
    private let eventEmitter: POEventEmitter
    private let logger: POLogger

    // MARK: - Private Methods

    private func _assignCustomerToken(
        request: POAssignCustomerTokenRequest, threeDSService: PO3DS2Service
    ) async throws(POFailure) -> POCustomerToken {
        let response = try await repository.assignCustomerToken(
            request: .init(request: request, threeDSServiceVersion: threeDSService.version)
        )
        if let customerAction = response.customerAction {
            let newRequest: POAssignCustomerTokenRequest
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
                let recoveredToken = await recoverCustomerTokenAssignment(
                    from: error, whileHandling: customerAction, lastRequest: request, threeDSService: threeDSService
                )
                if let recoveredToken {
                    return recoveredToken
                }
                logger.warn("Did fail to assign customer token: \(error)", attributes: logAttributes(for: request))
                throw error
            }
            return try await _assignCustomerToken(request: newRequest, threeDSService: threeDSService)
        }
        if let token = response.token {
            return token
        }
        logger.error("Unexpected response, either token or action should be set.")
        throw POFailure(message: "Unable to assign customer token.", code: .Mobile.internal)
    }

    /// Attempts to continue the assignment if the customer closed the web page.
    ///
    /// - Returns: The token that the backend returned if it doesn't require another action. If the failure isn't
    /// recoverable or the backend doesn't complete the assignment, returns `nil`.
    private func recoverCustomerTokenAssignment(
        from failure: POFailure,
        whileHandling customerAction: _CustomerAction,
        lastRequest: POAssignCustomerTokenRequest,
        threeDSService: PO3DS2Service
    ) async -> POCustomerToken? {
        guard customerActionsService.canRecover(from: failure, whileHandling: customerAction) else {
            return nil
        }
        // Empty source continues the started verification, whereas the last source could be an already used fingerprint.
        let newRequest = lastRequest.replacing(source: "")
        do throws(POFailure) {
            let response = try await repository.assignCustomerToken(
                request: .init(request: newRequest, threeDSServiceVersion: threeDSService.version)
            )
            if response.customerAction == nil, let token = response.token {
                return token
            }
            logger.info(
                "Unable to recover customer token assignment, customer action is still required.",
                attributes: logAttributes(for: lastRequest)
            )
        } catch {
            logger.info(
                "Did fail to recover customer token assignment: \(error)", attributes: logAttributes(for: lastRequest)
            )
        }
        return nil
    }

    private func logAttributes(for request: POAssignCustomerTokenRequest) -> [POLogAttributeKey: String] {
        var attributes: [POLogAttributeKey: String] = [
            .customerId: request.customerId, .customerTokenId: request.tokenId
        ]
        attributes[.invoiceId] = request.invoiceId
        return attributes
    }
}

private extension POAssignCustomerTokenRequest { // swiftlint:disable:this no_extension_access_modifier

    func replacing(source newSource: String) -> Self {
        var updatedRequest = self
        updatedRequest.source = newSource
        return updatedRequest
    }
}

private extension AssignCustomerTokenRequest { // swiftlint:disable:this no_extension_access_modifier

    // Bridges the deprecated properties, which the SDK still sends.
    #if hasAttribute(diagnose)
    @diagnose(DeprecatedDeclaration, as: ignored)
    #endif
    init(request: POAssignCustomerTokenRequest, threeDSServiceVersion: String?) {
        self.init(
            customerId: request.customerId,
            tokenId: request.tokenId,
            source: request.source,
            preferredScheme: request.$preferredScheme.typed,
            verify: request.verify,
            invoiceId: request.invoiceId,
            thirdPartySdkVersion: request.thirdPartySdkVersion ?? threeDSServiceVersion,
            metadata: request.metadata,
            localeIdentifier: request.localeIdentifier
        )
    }
}
