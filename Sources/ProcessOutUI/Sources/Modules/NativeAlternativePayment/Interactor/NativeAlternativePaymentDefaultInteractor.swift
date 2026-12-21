//
//  NativeAlternativePaymentDefaultInteractor.swift
//  ProcessOutUI
//
//  Created by Andrii Vysotskyi on 29.02.2024.
//

// swiftlint:disable file_length type_body_length

import Foundation
import SwiftUI
import Combine
@_spi(PO) import ProcessOut

final class NativeAlternativePaymentDefaultInteractor:
    BaseInteractor<NativeAlternativePaymentInteractorState>, NativeAlternativePaymentInteractor {

    init(
        configuration: PONativeAlternativePaymentConfiguration,
        serviceAdapter: NativeAlternativePaymentServiceAdapter,
        webAuthenticationSession: WebAuthenticationSessionShim,
        imagesRepository: POImagesRepository,
        barcodeImageProvider: BarcodeImageProvider,
        eventEmitter: POEventEmitter,
        logger: POLogger,
        completion: @escaping (Result<Void, POFailure>) -> Void
    ) {
        self.configuration = configuration
        self.serviceAdapter = serviceAdapter
        self.webAuthenticationSession = webAuthenticationSession
        self.imagesRepository = imagesRepository
        self.barcodeImageProvider = barcodeImageProvider
        self.eventEmitter = eventEmitter
        self.logger = logger
        self.completion = completion
        super.init(state: .idle)
    }

    // MARK: - Interactor

    let configuration: PONativeAlternativePaymentConfiguration
    weak var delegate: PONativeAlternativePaymentDelegateV2?

    override func start() {
        Task {
            await start()
        }
    }

    func start() async {
        guard case .idle = state else {
            return
        }
        logger.info("Starting native alternative payment.")
        send(event: .willStart)
        let task = Task { @MainActor in
            do throws(POFailure) {
                let request = NativeAlternativePaymentServiceAdapterRequest(
                    flow: configuration.flow,
                    localeIdentifier: configuration.localization.localeOverride?.identifier
                )
                let payment = try await serviceAdapter.continuePayment(with: request)
                await setState(with: payment)
            } catch {
                setFailureState(error: error, paymentState: nil)
            }
        }
        state = .starting(.init(task: task))
        observeEvents()
        _ = await task.result
    }

    func updateValue(_ value: PONativeAlternativePaymentParameterValue, for key: String) {
        guard case var .started(newState) = state else {
            logger.debug("Unable to update value in unsupported state: \(state).")
            return
        }
        guard let parameter = newState.parameters[key], parameter.value != value else {
            logger.info("No value to update for key \(key).")
            return
        }
        var updatedParameter = parameter
        updatedParameter.value = value
        updatedParameter.recentErrorMessage = nil
        newState.parameters[key] = updatedParameter
        state = .started(newState)
        didUpdate(parameter: parameter, to: value)
    }

    func submit() {
        guard case let .started(currentState) = state else {
            logger.debug("Ignoring attempt to submit parameters in unsupported state: \(state).")
            return
        }
        guard currentState.areParametersValid else {
            logger.debug("Ignoring attempt to submit invalid parameters.")
            return
        }
        willSubmit(parameters: Array(currentState.parameters.values))
        let task = Task { @MainActor in
            let payment: NativeAlternativePaymentServiceAdapterResponse
            do throws(POFailure) {
                let values = try validatedValues(for: Array(currentState.parameters.values))
                let request = NativeAlternativePaymentServiceAdapterRequest(
                    flow: configuration.flow,
                    submitData: .init(parameters: values),
                    localeIdentifier: configuration.localization.localeOverride?.identifier
                )
                payment = try await serviceAdapter.continuePayment(with: request)
            } catch {
                attemptRecoverSubmissionError(error)
                return
            }
            guard !Task.isCancelled else {
                logger.debug("Submission was cancelled, ignoring response.")
                return
            }
            let submittedParametersSpecifications = Array(currentState.parameters.values.map(\.specification))
            switch payment.state {
            case .nextStepRequired:
                send(event: .didSubmitParameters(
                    .init(parameters: submittedParametersSpecifications, additionalParametersExpected: true)
                ))
                logger.debug("More parameters are expected, waiting for parameters to update.")
            default:
                send(event: .didSubmitParameters(
                    .init(parameters: submittedParametersSpecifications, additionalParametersExpected: false)
                ))
            }
            await setState(with: payment)
        }
        state = .submitting(.init(snapshot: currentState, task: task))
    }

    func confirmPayment() {
        confirmPayment(force: false)
    }

    func confirmRedirect() {
        guard case .awaitingRedirect(let currentState) = state else {
            logger.debug("Ignoring redirect confirmation in unsupported state \(state).")
            return
        }
        let task = Task {
            do throws(POFailure) {
                try await setState(afterRedirectTo: [currentState.redirect] + currentState.alternativeRedirects)
            } catch {
                setFailureState(error: error, paymentState: currentState.paymentState)
            }
        }
        let newState = State.Redirecting(task: task, snapshot: currentState)
        state = .redirecting(newState)
    }

    func didRequestCancelConfirmation() {
        send(event: .didRequestCancelConfirmation)
    }

    override func cancel() {
        cancel(reason: .programmatic)
    }

    func cancel(reason: NativeAlternativePaymentCancellationReason) {
        switch state {
        case .starting(let currentState):
            currentState.task.cancel()
        case .submitting(let currentState):
            currentState.task.cancel()
        case .awaitingCompletion(let currentState):
            currentState.task?.cancel()
        case .redirecting(let currentState):
            currentState.task.cancel()
        case .finalizing(let currentState):
            currentState.task.cancel()
        case .completed(let currentState):
            // Intent here is not to cancel invocation of completion but to fast-forward
            // it by cancelling any ongoing delay operation if any.
            currentState.completionTask.cancel()
            return
        default:
            break
        }
        setFailureStateUnchecked(
            error: POFailure(
                message: "Alternative payment has been canceled. Reason: '\(reason)'.",
                code: .Mobile.cancelled
            ),
            paymentState: nil
        )
    }

    // MARK: - Private Properties

    private let serviceAdapter: NativeAlternativePaymentServiceAdapter
    private let webAuthenticationSession: WebAuthenticationSessionShim
    private let imagesRepository: POImagesRepository
    private let barcodeImageProvider: BarcodeImageProvider
    private let eventEmitter: POEventEmitter
    private let logger: POLogger
    private let completion: (Result<Void, POFailure>) -> Void

    // MARK: - State Handling

    /// Applies given payment response to the current state.
    ///
    /// - NOTE: Failures that happen while response is being applied are reported with response's payment state.
    private func setState(with response: NativeAlternativePaymentServiceAdapterResponse) async {
        do throws(POFailure) {
            switch response.state {
            case .nextStepRequired:
                if let redirect = response.redirect {
                    try await setAwaitingRedirectState(response: response, redirect: redirect)
                } else {
                    try await setStartedState(response: response)
                }
            case .pending, .authorizationPending:
                await setAwaitingCompletionState(response: response)
            case .customerActionsCompleted:
                try setFinalizingPaymentState(with: response)
            case .authorized where !didRequestFinalization && response.availableActions?.contains(.capture) == true:
                // Payment could be authorized without an explicit request, so delegate is given an opportunity
                // to capture it.
                try setFinalizingPaymentState(with: response)
            case .authorized, .success:
                await setCompletedState(response: response)
            default:
                logger.error("Unexpected alternative payment state: \(response.state).")
                throw POFailure(message: "Something went wrong.", code: .Mobile.generic)
            }
        } catch {
            setFailureState(error: error, paymentState: response.state)
        }
    }

    // MARK: - Started State

    private func setStartedState(
        response: NativeAlternativePaymentServiceAdapterResponse
    ) async throws(POFailure) {
        let elements = try await resolve(elements: response.elements ?? [])
        let paymentMethod = await resolve(paymentMethod: response.paymentMethod)
        let parameters = await createParameters(for: response.elements ?? [])
        try Task.poCheckCancellation()
        switch state {
        case .starting, .submitting, .redirecting, .awaitingCompletion, .finalizing:
            break // Payment may require another step while it is awaited to complete
        default:
            logger.debug("Ignoring attempt to set started state in unsupported state: \(state).")
            return
        }
        if parameters.isEmpty {
            logger.info("Will set started state with empty inputs, this may be unexpected.")
        }
        let startedState = State.Started(
            paymentMethod: paymentMethod,
            invoice: response.invoice,
            paymentState: response.state,
            elements: elements,
            parameters: parameters,
            isCancellable: configuration.cancelButton?.disabledFor.isZero ?? true
        )
        state = .started(startedState)
        sendDidStartEventIfNeeded()
        logger.info("Did start payment, waiting for parameters.")
        enableCancellationAfterDelay()
    }

    private func enableCancellationAfterDelay() {
        guard let disabledFor = configuration.cancelButton?.disabledFor, disabledFor > 0 else {
            logger.debug("Cancel action is not set or initially enabled.")
            return
        }
        guard cancelationEnablingTask == nil else {
            logger.debug("Cancel enabling is already scheduled.")
            return
        }
        let task = Task { @MainActor in
            try? await Task.sleep(seconds: disabledFor)
            // Allows states that are created later to schedule their own enabling.
            cancelationEnablingTask = nil
            switch state {
            case .started(var currentState):
                currentState.isCancellable = true
                state = .started(currentState)
            case .submitting(let currentState):
                var updatedSnapshot = currentState.snapshot
                updatedSnapshot.isCancellable = true
                state = .submitting(.init(snapshot: updatedSnapshot, task: currentState.task))
            case .awaitingRedirect(var currentState):
                currentState.isCancellable = true
                state = .awaitingRedirect(currentState)
            case .redirecting(let currentState):
                var updatedSnapshot = currentState.snapshot
                updatedSnapshot.isCancellable = true
                state = .redirecting(.init(task: currentState.task, snapshot: updatedSnapshot))
            default:
                break
            }
        }
        self.cancelationEnablingTask = task
    }

    private var cancelationEnablingTask: Task<Void, Never>?

    // MARK: - Awaiting Completion State

    private func setAwaitingCompletionState(response: NativeAlternativePaymentServiceAdapterResponse) async {
        do throws(POFailure) {
            let resolvedElements = try await resolve(elements: response.elements ?? [])
            let paymentMethod = await resolve(paymentMethod: response.paymentMethod)
            try Task.poCheckCancellation()
            switch state {
            case .starting, .submitting, .redirecting, .finalizing:
                break
            case .awaitingCompletion:
                // Payment could become pending again after an automatic redirect that happened while awaiting
                // completion, or wait for another customer action. Polling resolves with a pending state only
                // when the action changes, so this doesn't cause a loop.
                break
            default:
                logger.debug("Ignoring attempt to wait for payment confirmation from unsupported state.")
                return
            }
            sendDidStartEventIfNeeded()
            send(event: .willWaitForPaymentConfirmation(.init()))
            let shouldConfirmPayment =
                !resolvedElements.isEmpty && configuration.paymentConfirmation.confirmButton != nil
            let awaitingPaymentCompletionState = State.AwaitingCompletion(
                paymentMethod: paymentMethod,
                invoice: response.invoice,
                paymentState: response.state,
                actionId: response.actionId,
                elements: resolvedElements,
                estimatedCompletionDate: nil,
                isCancellable: configuration.paymentConfirmation.cancelButton?.disabledFor.isZero ?? true,
                shouldConfirmPayment: shouldConfirmPayment
            )
            state = .awaitingCompletion(awaitingPaymentCompletionState)
            if !shouldConfirmPayment {
                confirmPayment(force: true)
            }
            enablePaymentConfirmationCancellationAfterDelay()
        } catch {
            setFailureState(error: error, paymentState: response.state)
        }
    }

    private func confirmPayment(force: Bool) {
        guard case .awaitingCompletion(let currentState) = state else {
            logger.debug("Ignoring attempt to confirm payment from unsupported state: \(state).")
            return
        }
        guard currentState.task == nil else {
            // Payment is already being moved forward, e.g. by a resolved return deep link.
            logger.debug("Payment is already being processed, ignoring confirmation.")
            return
        }
        guard currentState.shouldConfirmPayment || force else {
            logger.debug("Payment was already confirmed, ignored.")
            return
        }
        if currentState.shouldConfirmPayment {
            delegate?.nativeAlternativePayment(didEmitEvent: .didConfirmPayment)
        }
        var newState = currentState
        newState.task = Task { @MainActor [configuration] in
            do throws(POFailure) {
                let request = NativeAlternativePaymentServiceAdapterRequest(
                    flow: configuration.flow, localeIdentifier: configuration.localization.localeOverride?.identifier
                )
                let response = try await serviceAdapter.expectPaymentCompletion(
                    with: request, actionId: currentState.actionId
                )
                await setState(with: response)
            } catch {
                setFailureState(error: error, paymentState: currentState.paymentState)
            }
        }
        newState.estimatedCompletionDate = Date().addingTimeInterval(configuration.paymentConfirmation.timeout)
        newState.shouldConfirmPayment = false
        state = .awaitingCompletion(newState)
        logger.info("Waiting for payment completion confirmation.")
    }

    // MARK: - Redirect

    private func setAwaitingRedirectState(
        response: NativeAlternativePaymentServiceAdapterResponse,
        redirect: PONativeAlternativePaymentRedirectV2
    ) async throws(POFailure) {
        if shouldConfirmRedirect(redirect, in: state) {
            let paymentMethod = await resolve(paymentMethod: response.paymentMethod)
            let elements = try await resolve(elements: response.elements ?? [])
            try Task.poCheckCancellation()
            switch state {
            case .starting, .submitting, .redirecting, .awaitingCompletion, .finalizing:
                break // Payment may require another step while it is awaited to complete
            default:
                logger.debug("Ignoring attempt to set awaiting redirect state in unsupported state: \(state).")
                return
            }
            let newState = State.AwaitingRedirect(
                paymentMethod: paymentMethod,
                invoice: response.invoice,
                paymentState: response.state,
                elements: elements,
                redirect: redirect,
                alternativeRedirects: response.alternativeRedirects ?? [],
                isCancellable: configuration.cancelButton?.disabledFor.isZero ?? true
            )
            sendDidStartEventIfNeeded()
            state = .awaitingRedirect(newState)
            enableCancellationAfterDelay()
        } else {
            try await setState(afterRedirectTo: [redirect] + (response.alternativeRedirects ?? []))
        }
    }

    private func shouldConfirmRedirect(
        _ redirect: PONativeAlternativePaymentRedirectV2, in state: NativeAlternativePaymentInteractorState
    ) -> Bool {
        switch state {
        case .redirecting:
            return false
        case .starting where configuration.redirect.enableHeadlessMode:
            return false
        default:
            return configuration.redirect.redirectButton != nil
        }
    }

    /// Redirects the customer with the first of the given redirects that opens, and reports the result.
    /// - NOTE: Redirecting state is virtual (transient), meaning it doesn't exist as an actual state in state machine.
    private func setState(
        afterRedirectTo redirects: [PONativeAlternativePaymentRedirectV2]
    ) async throws(POFailure) {
        let response = try await serviceAdapter.continuePayment(
            with: .init(
                flow: configuration.flow,
                redirect: try await uncheckedRedirect(toOneOf: redirects),
                localeIdentifier: configuration.localization.localeOverride?.identifier
            )
        )
        await setState(with: response)
    }

    /// Tries the given redirects in order until one of them opens.
    ///
    /// - Returns: The result of the first redirect that opens, or a failure with the keys of the redirects that failed.
    private func uncheckedRedirect(
        toOneOf redirects: [PONativeAlternativePaymentRedirectV2]
    ) async throws(POFailure) -> PONativeAlternativePaymentRedirectResultV2 {
        var failedRedirectResults: [PONativeAlternativePaymentRedirectResultV2] = []
        for redirect in redirects {
            try Task.poCheckCancellation() // Redirect can't be reverted once started
            guard let redirectResult = try await uncheckedRedirect(to: redirect) else {
                continue
            }
            if redirectResult.success {
                return redirectResult
            }
            failedRedirectResults.append(redirectResult)
        }
        guard !failedRedirectResults.isEmpty else {
            // Redirects are either missing or all of unknown type.
            throw POFailure(message: "No supported redirects to open.", code: .Mobile.internal)
        }
        let failedLinkKeys = failedRedirectResults.compactMap(\.failedLinkKeys).flatMap(\.self)
        return .init(
            success: false,
            failureReason: failedRedirectResults.last?.failureReason,
            failedLinkKeys: failedLinkKeys.isEmpty ? nil : failedLinkKeys // could be nil for legacy flows
        )
    }

    /// - NOTE: Method doesn't check whether confirmation is actually required and always
    /// returns result, unless redirect type is unknown.
    ///
    /// - Throws: The web authentication failure if the redirect has no key. Only APM sessions set redirect keys and
    ///   handle web redirect failures, so for other payments the failure ends the payment.
    private func uncheckedRedirect(
        to redirect: PONativeAlternativePaymentRedirectV2
    ) async throws(POFailure) -> PONativeAlternativePaymentRedirectResultV2? {
        let failureReason: PONativeAlternativePaymentRedirectResultV2.FailureReason
        switch redirect.type {
        case .deepLink:
            delegate?.nativeAlternativePayment(didEmitEvent: .willStartRedirect(.init(redirect: redirect)))
            if await openDeepLink(url: redirect.url) {
                return .init(success: true, key: redirect.key)
            }
            logger.info("Unable to open deep link, trying next redirect if any.")
            failureReason = .appNotOpened
        case .web:
            delegate?.nativeAlternativePayment(didEmitEvent: .willStartRedirect(.init(redirect: redirect)))
            let authenticationRequest = POWebAuthenticationRequest(
                url: redirect.url,
                callback: configuration.redirect.callback,
                prefersEphemeralSession: configuration.redirect.prefersEphemeralSession
            )
            do throws(POFailure) {
                let returnUrl = try await webAuthenticationSession.authenticate(using: authenticationRequest)
                return .init(success: true, key: redirect.key, result: .init(url: returnUrl))
            } catch where redirect.key != nil {
                failureReason = error.failureCode == .Mobile.cancelled ? .cancelled : .error
            }
        default:
            logger.warn("Skipping redirect of unknown type: \(redirect.type.rawValue).")
            return nil
        }
        return .init(
            success: false,
            key: nil,
            failureReason: failureReason,
            failedLinkKeys: redirect.key.map { [$0] },
            result: nil
        )
    }

    private func openDeepLink(url: URL) async -> Bool {
        let options: [UIApplication.OpenExternalURLOptionsKey: Any]
        if url.scheme == "https" || url.scheme == "http" { // Determines whether link could be universal
            options = [.universalLinksOnly: true]
        } else {
            options = [:]
        }
        return await UIApplication.shared.open(url, options: options)
    }

    // MARK: - Payment Finalization

    /// - NOTE: Delegate is asked to finalize payment at most once.
    private func setFinalizingPaymentState(
        with response: NativeAlternativePaymentServiceAdapterResponse
    ) throws(POFailure) {
        try Task.poCheckCancellation()
        guard !didRequestFinalization else {
            // Delegate is expected to advance payment, so asking it again would most likely result in an endless loop.
            throw POFailure(message: "Payment was not advanced during finalization.", code: .Mobile.generic)
        }
        guard let snapshot = finalizingStateSnapshot() else {
            logger.warn("Ignoring attempt to finalize payment in unsupported state: \(state).")
            return
        }
        guard let availableActions = response.availableActions else {
            throw POFailure(message: "No available actions to finalize payment.", code: .Mobile.internal)
        }
        guard let delegate else {
            throw POFailure(message: "Delegate is not set, unable to finalize payment.", code: .Mobile.internal)
        }
        didRequestFinalization = true
        let paymentState = response.state
        let request = PONativeAlternativePaymentFinalizeRequestV2(
            paymentState: paymentState, availableActions: availableActions
        )
        let task = Task { @MainActor [configuration] in
            do throws(POFailure) {
                try await delegate.nativeAlternativePayment(finalizeWith: request)
                let finalizedPaymentResponse = try await serviceAdapter.continuePayment(
                    with: .init(
                        flow: configuration.flow,
                        localeIdentifier: configuration.localization.localeOverride?.identifier
                    )
                )
                await setState(with: finalizedPaymentResponse)
            } catch {
                setFailureState(error: error, paymentState: paymentState)
            }
        }
        state = .finalizing(.init(paymentState: paymentState, snapshot: snapshot, task: task))
        logger.info("Waiting for payment to be finalized.")
    }

    private func finalizingStateSnapshot() -> NativeAlternativePaymentInteractorState.Finalizing.Snapshot? {
        switch state {
        case .starting(let currentState):
            return .starting(currentState)
        case .submitting(let currentState):
            return .submitting(currentState)
        case .redirecting(let currentState):
            return .redirecting(currentState)
        case .awaitingCompletion(let currentState):
            return .awaitingCompletion(currentState)
        case .idle, .started, .awaitingRedirect, .finalizing, .completed, .failure:
            return nil // Payment could only be finalized as a result of an ongoing operation
        }
    }

    /// Boolean value indicating whether delegate was already asked to finalize payment.
    private var didRequestFinalization = false

    // MARK: - Completed State

    private func setCompletedState(response: NativeAlternativePaymentServiceAdapterResponse) async {
        do throws(POFailure) {
            let resolvedElements = try await resolve(elements: response.elements ?? [])
            let paymentMethod = await resolve(paymentMethod: response.paymentMethod)
            try Task.poCheckCancellation()
            guard !state.isSink else {
                logger.debug("Already in a sink state, ignoring attempt to set completed state.")
                return
            }
            let task = Task { @MainActor in
                if let success = configuration.success {
                    // Sleep errors are ignored. The goal is that if this task is
                    // cancelled we should still invoke completion.
                    let shouldConfirm = !resolvedElements.isEmpty
                    try? await Task.sleep(
                        seconds: shouldConfirm ? success.extendedDisplayDuration : success.displayDuration
                    )
                    completion(.success(()))
                }
            }
            let newState = State.Completed(
                paymentMethod: paymentMethod,
                invoice: response.invoice,
                paymentState: response.state,
                elements: resolvedElements,
                completionTask: task
            )
            state = .completed(newState)
            send(event: .didCompletePayment)
            if configuration.success == nil {
                completion(.success(()))
            }
        } catch {
            setFailureState(error: error, paymentState: response.state)
        }
    }

    // MARK: - Submission Recovery

    private func attemptRecoverSubmissionError(_ failure: POFailure) {
        guard !Task.isCancelled else {
            logger.debug("Submission was cancelled, ignoring error: \(failure).")
            return
        }
        logger.info("Did fail to submit parameters: \(failure)")
        var newState: State.Started
        switch state {
        case let .started(state):
            newState = state
        case let .submitting(state):
            newState = state.snapshot
        default:
            logger.debug("Ignoring attempt to recover submission error from unsupported state: \(state).")
            return
        }
        let invalidFields = failure.invalidFields.map { invalidFields in
            Dictionary(grouping: invalidFields, by: \.name).compactMapValues(\.first)
        }
        guard let invalidFields = invalidFields, !invalidFields.isEmpty else {
            logger.debug("Submission error is not recoverable, aborting.")
            setFailureState(error: failure, paymentState: newState.paymentState)
            return
        }
        for parameter in newState.parameters.values {
            let errorMessage = invalidFields[parameter.specification.key]?.message
            newState.parameters[parameter.specification.key]?.recentErrorMessage = errorMessage
        }
        state = .started(newState)
        send(event: .didFailToSubmitParameters(failure: failure))
        logger.debug("One or more parameters are not valid: \(invalidFields), waiting for parameters to update.")
    }

    // MARK: - Failure State

    private func setFailureState(error failure: POFailure, paymentState: PONativeAlternativePaymentStateV2?) {
        guard !Task.isCancelled else {
            logger.debug("Task is cancelled, ignoring attempt to set failure state with: \(failure).")
            return
        }
        setFailureStateUnchecked(error: failure, paymentState: paymentState)
    }

    /// Sets failure state regardless of whether current task is cancelled. Should be used for explicit requests,
    /// like cancellation, whose outcome must not depend on caller's context.
    private func setFailureStateUnchecked(
        error failure: POFailure, paymentState: PONativeAlternativePaymentStateV2?
    ) {
        guard !state.isSink else {
            logger.debug("Already in a sink state, ignoring attempt to set failure state with: \(failure).")
            return
        }
        logger.warn("Did fail to process native payment: \(failure)")
        let resolvedPaymentState = paymentState ?? state.paymentState
        state = .failure(failure)
        let failureEvent = PONativeAlternativePaymentEventV2.DidFail(
            failure: failure, paymentState: resolvedPaymentState
        )
        send(event: .didFail(failureEvent))
        completion(.failure(failure))
    }

    // MARK: - Cancellation Availability

    // swiftlint:disable:next identifier_name
    private var paymentConfirmationCancellationEnablingTask: Task<Void, Never>?

    private func enablePaymentConfirmationCancellationAfterDelay() {
        guard let disabledFor = configuration.paymentConfirmation.cancelButton?.disabledFor, disabledFor > 0 else {
            logger.debug("Confirmation cancel action is not set or initially enabled.")
            return
        }
        guard paymentConfirmationCancellationEnablingTask == nil else {
            logger.debug("Cancel enabling is already scheduled.")
            return
        }
        let task = Task { @MainActor in
            try? await Task.sleep(seconds: disabledFor)
            // Allows states that are created later to schedule their own enabling.
            paymentConfirmationCancellationEnablingTask = nil
            guard case .awaitingCompletion(var newState) = state else {
                return
            }
            newState.isCancellable = true
            state = .awaitingCompletion(newState)
        }
        self.paymentConfirmationCancellationEnablingTask = task
    }

    // MARK: - Events

    private func sendDidStartEventIfNeeded() {
        guard !didEmitStartEvent else {
            return
        }
        didEmitStartEvent = true
        send(event: .didStart)
    }

    private var didEmitStartEvent = false

    private func didUpdate(
        parameter: NativeAlternativePaymentInteractorState.Parameter,
        to value: PONativeAlternativePaymentParameterValue
    ) {
        logger.debug("Did update parameter value '\(value)' for '\(parameter.specification.key)' key.")
        let parametersChangedEvent = PONativeAlternativePaymentEventV2.ParametersChanged(
            parameter: parameter.specification
        )
        send(event: .parametersChanged(parametersChangedEvent))
    }

    private func willSubmit(parameters: [NativeAlternativePaymentInteractorState.Parameter]) {
        logger.info("Will submit payment parameters")
        let willSubmitParametersEvent = PONativeAlternativePaymentEventV2.WillSubmitParameters(
            parameters: parameters.map(\.specification)
        )
        send(event: .willSubmitParameters(willSubmitParametersEvent))
    }

    private func send(event: PONativeAlternativePaymentEventV2) {
        delegate?.nativeAlternativePayment(didEmitEvent: event)
    }

    // MARK: - Utils

    private func createParameters(
        for elements: [PONativeAlternativePaymentElementV2]
    ) async -> [String: NativeAlternativePaymentInteractorState.Parameter] {
        let parameters = elements.flatMap { element -> [State.Parameter] in
            guard case let .form(form) = element else {
                return []
            }
            let parameters = form.parameters.parameterDefinitions.map { specification -> State.Parameter in
                switch specification {
                case .card:
                    let formatter = POCardNumberFormatter()
                    return .init(specification: specification, formatter: formatter)
                case .phoneNumber(let specification):
                    let locale = configuration.localization.localeOverride ?? .current
                    let dialingCodes = specification.dialingCodes.sorted { lhs, rhs in
                        lhs.regionDisplayName(locale: locale) ?? "" < rhs.regionDisplayName(locale: locale) ?? ""
                    }
                    let updatedSpecification = PONativeAlternativePaymentFormV2.Parameter.PhoneNumber(
                        key: specification.key,
                        label: specification.label,
                        required: specification.required,
                        dialingCodes: dialingCodes
                    )
                    return .init(specification: .phoneNumber(updatedSpecification), formatter: nil)
                default:
                    return .init(specification: specification, formatter: nil)
                }
            }
            return parameters
        }
        var groupedParameters = Dictionary(grouping: parameters, by: \.specification.key).compactMapValues(\.first)
        await setDefaultValues(parameters: &groupedParameters)
        return groupedParameters
    }

    // MARK: - Customer Instructions

    private func resolve(
        group: PONativeAlternativePaymentInstructionsGroupV2
    ) async throws(POFailure) -> NativeAlternativePaymentResolvedElement.Group {
        var resolvedInstructions: [NativeAlternativePaymentResolvedElement.Instruction] = []
        for instruction in group.instructions {
            if let resolvedInstruction = try await resolve(customerInstruction: instruction) {
                resolvedInstructions.append(resolvedInstruction)
            }
        }
        return .init(label: group.label, instructions: resolvedInstructions)
    }

    private func resolve(
        customerInstruction: PONativeAlternativePaymentCustomerInstructionV2
    ) async throws(POFailure) -> NativeAlternativePaymentResolvedElement.Instruction? {
        switch customerInstruction {
        case .barcode(let barcode):
            let minimumSize = CGSize(width: 250, height: 250)
            let image = barcodeImageProvider.image(for: barcode.value, minimumSize: minimumSize)
            guard let image else {
                throw POFailure(message: "Unable to generate barcode image.", code: .Mobile.internal)
            }
            return .barcode(.init(image: image, type: barcode.value.type))
        case .message(let message):
            return .message(.init(label: message.label, value: message.value))
        case .image(let image):
            guard let image = await imagesRepository.image(resource: image.value) else { // Treated as decoration
                logger.debug("Unable to prepare customer instruction image.")
                return nil
            }
            return .image(image)
        default:
            throw POFailure(message: "Unable to resolve unknown customer instruction.", code: .Mobile.generic)
        }
    }

    // MARK: - Element

    private func resolve(
        elements: [PONativeAlternativePaymentElementV2]
    ) async throws(POFailure) -> [NativeAlternativePaymentResolvedElement] {
        var resolvedElements: [NativeAlternativePaymentResolvedElement] = []
        for element in elements {
            if let resolvedElement = try await resolve(element: element) {
                resolvedElements.append(resolvedElement)
            }
        }
        return resolvedElements
    }

    private func resolve(
        element: PONativeAlternativePaymentElementV2
    ) async throws(POFailure) -> NativeAlternativePaymentResolvedElement? {
        switch element {
        case .form(let form):
            for parameter in form.parameters.parameterDefinitions {
                if case .unknown = parameter {
                    throw POFailure(message: "Unable to proceed with unknown parameter.", code: .Mobile.generic)
                }
            }
            return .form(form)
        case .customerInstruction(let instruction):
            if let resolvedInstruction = try await resolve(customerInstruction: instruction) {
                return .instruction(resolvedInstruction)
            }
        case .group(let group):
            return .group(try await resolve(group: group))
        case .unknown:
            return nil
        @unknown default:
            return nil
        }
        return nil
    }

    // MARK: - Payment Method Utils

    private func resolve(
        paymentMethod: PONativeAlternativePaymentMethodV2
    ) async -> NativeAlternativePaymentResolvedPaymentMethod {
        let logo = await imagesRepository.image(resource: paymentMethod.logo)
        return .init(logo: logo, displayName: paymentMethod.displayName)
    }

    // MARK: - Default Values

    /// Updates parameters with default values.
    private func setDefaultValues(
        parameters: inout [String: NativeAlternativePaymentInteractorState.Parameter]
    ) async {
        guard !parameters.isEmpty else {
            return
        }
        let defaultValues = await delegate?.nativeAlternativePayment(
            defaultValuesFor: parameters.values.map(\.specification)
        )
        for parameter in parameters.values {
            parameters[parameter.specification.key]?.value = defaultValue(
                for: parameter, fallback: defaultValues?[parameter.specification.key]
            )
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func defaultValue(
        for parameter: NativeAlternativePaymentInteractorState.Parameter,
        fallback: PONativeAlternativePaymentParameterValue?
    ) -> PONativeAlternativePaymentParameterValue? {
        switch parameter.specification {
        case .singleSelect(let specification):
            if case .string(let value) = fallback {
                let availableValues = Set(specification.availableValues.map(\.value))
                precondition(availableValues.contains(value), "Unsupported `singleSelect` parameter value.")
                return .string(value)
            }
            if let preselectedValue = specification.preselectedValue {
                return .string(preselectedValue.value)
            }
        case .phoneNumber(let specification):
            if case .phone(let value) = fallback {
                var regionCode: String?
                if let valueRegionCode = value.regionCode {
                    if specification.dialingCodes.contains(where: { $0.regionCode == valueRegionCode }) {
                        regionCode = valueRegionCode
                    } else {
                        assertionFailure("Unsupported region code.")
                    }
                }
                return .phone(.init(regionCode: regionCode, number: value.number))
            }
            let locale = configuration.localization.localeOverride ?? .current
            if let defaultRegionCode = locale.regionCode {
                if specification.dialingCodes.contains(where: { $0.regionCode == defaultRegionCode }) {
                    return .phone(.init(regionCode: defaultRegionCode))
                }
            }
        default:
            if case .string(let value) = fallback {
                return .string(parameter.formatter?.string(for: value) ?? value)
            }
        }
        return nil
    }

    // MARK: - Local Validation

    private func validatedValues(
        for parameters: [NativeAlternativePaymentInteractorState.Parameter]
    ) throws(POFailure) -> [String: PONativeAlternativePaymentSubmitDataV2.Parameter] {
        var validatedValues: [String: PONativeAlternativePaymentSubmitDataV2.Parameter] = [:]
        var invalidFields: [POFailure.InvalidField] = []
        parameters.forEach { parameter in
            var invalidField: POFailure.InvalidField?
            if let validatedValue = validate(parameter: parameter, validation: &invalidField) {
                validatedValues[parameter.specification.key] = validatedValue
            } else if let invalidField {
                invalidFields.append(invalidField)
            }
        }
        if invalidFields.isEmpty {
            return validatedValues
        }
        throw POFailure(
            message: "Submitted parameters are not valid.",
            code: .RequestValidation.general,
            invalidFields: invalidFields
        )
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func validate(
        parameter: NativeAlternativePaymentInteractorState.Parameter, validation: inout POFailure.InvalidField?
    ) -> PONativeAlternativePaymentSubmitDataV2.Parameter? {
        let errorMessage: String?
        switch parameter.specification {
        case .text(let specification):
            let normalizedValue = NativeAlternativePaymentTextNormalizer().normalize(input: parameter.value)
            let validator = NativeAlternativePaymentTextValidator(
                minLength: specification.minLength,
                maxLength: specification.maxLength,
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map(PONativeAlternativePaymentSubmitDataV2.Parameter.string)
            }
            errorMessage = validation.errorMessage
        case .singleSelect(let specification):
            let normalizedValue = NativeAlternativePaymentTextNormalizer().normalize(input: parameter.value)
            let validator = NativeAlternativePaymentTextValidator(
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map { .string($0) }
            }
            errorMessage = validation.errorMessage
        case .boolean(let specification):
            let normalizedValue = NativeAlternativePaymentTextNormalizer().normalize(input: parameter.value)
            let validator = NativeAlternativePaymentTextValidator(
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map { .string($0) }
            }
            errorMessage = validation.errorMessage
        case .digits(let specification):
            let normalizedValue = NativeAlternativePaymentTextNormalizer().normalize(input: parameter.value)
            let validator = NativeAlternativePaymentTextValidator(
                minLength: specification.minLength,
                maxLength: specification.maxLength,
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map { .string($0) }
            }
            errorMessage = validation.errorMessage
        case .phoneNumber(let specification):
            let normalizer = NativeAlternativePaymentPhoneNumberNormalizer(
                dialingCodes: specification.dialingCodes
            )
            let normalizedValue = normalizer.normalize(input: parameter.value)
            let validator = NativeAlternativePaymentPhoneNumberValidator(
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map { .init(value: .phone($0)) }
            }
            errorMessage = validation.errorMessage
        case .email(let specification):
            let normalizedValue = NativeAlternativePaymentTextNormalizer().normalize(input: parameter.value)
            let validator = NativeAlternativePaymentTextValidator(
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map { .string($0) }
            }
            errorMessage = validation.errorMessage
        case .card(let specification):
            let normalizedValue = NativeAlternativePaymentCardNumberNormalizer().normalize(input: parameter.value)
            let validator = NativeAlternativePaymentTextValidator(
                minLength: specification.minLength,
                maxLength: specification.maxLength,
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map { .string($0) }
            }
            errorMessage = validation.errorMessage
        case .otp(let specification):
            let normalizedValue = NativeAlternativePaymentTextNormalizer().normalize(input: parameter.value)
            let validator = NativeAlternativePaymentTextValidator(
                minLength: specification.minLength,
                maxLength: specification.maxLength,
                required: specification.required,
                localization: configuration.localization
            )
            let validation = validator.validate(normalizedValue)
            if case .valid = validation {
                return normalizedValue.map { .string($0) }
            }
            errorMessage = validation.errorMessage
        case .unknown:
            assertionFailure("Unable to validate unknown parameter.")
            return nil
        @unknown default:
            assertionFailure("Unable to validate unknown parameter.")
            return nil
        }
        validation = .init(
            name: parameter.specification.key,
            message: errorMessage ?? String(
                resource: .NativeAlternativePayment.Error.invalidValue, configuration: configuration.localization
            )
        )
        return nil
    }

    // MARK: - External Events

    private func observeEvents() {
        let deepLinkEventsListener = eventEmitter.on(PODeepLinkReceivedEvent.self) { [weak self] event in
            self?.didReceive(deepLinkEvent: event) ?? false
        }
        eventListeners.append(deepLinkEventsListener)
    }

    private nonisolated func didReceive(deepLinkEvent event: PODeepLinkReceivedEvent) -> Bool {
        let stateSnapshot = MainActor.assumeIsolated {
            state
        }
        switch stateSnapshot {
        case .awaitingCompletion:
            break
        default:
            return false
        }
        Task { @MainActor in
            do throws(POFailure) {
                let response = try await serviceAdapter.resolveUrl(
                    with: .init(redirect: .init(result: .init(url: event.url)))
                )
                didResolveDeepLinkReturnUrl(response: response)
            } catch {
                didFailToResolveDeepLinkReturnUrl(error: error)
            }
        }
        return true
    }

    private func didResolveDeepLinkReturnUrl(response: PONativeAlternativePaymentUrlResolutionResponseV2) {
        switch configuration.flow {
        case .authorization(let flow) where flow.invoiceId != response.invoice?.id:
            logger.debug("Ignoring unrelated deep link resolution.")
            return
        case .tokenization(let flow) where flow.customerTokenId != response.customerToken?.id:
            logger.debug("Ignoring unrelated deep link resolution.")
            return
        default:
            break
        }
        let adapterResponse = NativeAlternativePaymentServiceAdapterResponse(
            state: response.state,
            actionId: response.actionId,
            paymentMethod: response.paymentMethod,
            invoice: response.invoice,
            elements: response.elements,
            redirect: response.redirect,
            alternativeRedirects: response.alternativeRedirects,
            availableActions: response.availableActions
        )
        switch state {
        case .awaitingCompletion(var currentState)
            where !adapterResponse.isAwaitingAction(withId: currentState.actionId):
            currentState.task?.cancel()
            currentState.task = Task {
                await setState(with: adapterResponse)
            }
            state = .awaitingCompletion(currentState)
        default:
            logger.info("Unable to apply resolve deep link to current state: \(state).")
        }
    }

    private func didFailToResolveDeepLinkReturnUrl(error failure: POFailure) {
        // Redirect result is either unrelated to this payment or no longer needed, so payment continues as is.
        // When payment has advanced to another step, polling picks it up because it stops once payment
        // leaves the awaited customer action.
        let ignoredFailureCodes: [POFailureCode] = [
            .RequestValidation.redirectResultInvalid,
            .RequestValidation.redirectResultUnexpected,
            .RequestValidation.redirectResultUnexpectedForStep
        ]
        guard !ignoredFailureCodes.contains(failure.failureCode) else {
            return
        }
        switch state {
        case .starting(let currentState):
            currentState.task.cancel()
        case .submitting(let currentState):
            currentState.task.cancel()
        case .redirecting(let currentState):
            currentState.task.cancel()
        case .awaitingCompletion(let currentState):
            currentState.task?.cancel()
        case .finalizing, .failure, .completed:
            return // When finalizing, customer actions are already completed, so finalization outcome takes precedence.
        default:
            break
        }
        setFailureState(error: failure, paymentState: nil)
    }

    private var eventListeners: [AnyObject] = []
}

// swiftlint:enable file_length type_body_length
