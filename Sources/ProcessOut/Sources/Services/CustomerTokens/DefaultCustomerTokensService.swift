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
        delegates = .init()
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
        for delegate in delegates.delegates {
            await delegate.customerTokensService(
                self, didDeleteCustomerToken: request.tokenId, customerId: request.customerId
            )
        }
    }

    func add(delegate: POCustomerTokensServiceDelegate) {
        delegates.add(delegate)
    }

    func remove(delegate: POCustomerTokensServiceDelegate) {
        delegates.remove(delegate)
    }

    // MARK: - Private Properties

    private let repository: CustomerTokensRepository
    private let customerActionsService: CustomerActionsService
    private let eventEmitter: POEventEmitter
    private let logger: POLogger
    private let delegates: MulticastDelegate<POCustomerTokensServiceDelegate>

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
                var attributes: [POLogAttributeKey: String] = [
                    .customerId: request.customerId, .customerTokenId: request.tokenId
                ]
                attributes[.invoiceId] = request.invoiceId
                logger.warn("Did fail to assign customer token: \(error)", attributes: attributes)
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
