//
//  WebAuthenticationOperationProxy.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 04.02.2025.
//

import AuthenticationServices

@MainActor
final class WebAuthenticationOperationProxy {

    /// Continuation that is resumed with the authentication result.
    typealias Continuation = CheckedContinuation<Result<URL, POFailure>, Never>

    init(callback: POWebAuthenticationCallback?, deepLinksService: PODeepLinksService) {
        self.callback = callback
        self.deepLinksService = deepLinksService
    }

    func set(session: ASWebAuthenticationSession, continuation: Continuation) {
        switch state {
        case nil:
            deepLinksService.add(delegate: self)
            let newState = State.Processing(continuation: continuation, session: session, startTime: .now())
            state = .processing(newState)
        case .processing:
            assertionFailure("Already in processing state.")
        case .completed(let result):
            continuation.resume(returning: result)
            cancel(session: session)
        }
    }

    func setCompleted(with newResult: Result<URL, POFailure>) {
        switch state {
        case nil:
            state = .completed(newResult)
        case .processing(let currentState):
            state = .completed(newResult)
            deepLinksService.remove(delegate: self)
            currentState.continuation.resume(returning: newResult)
            cancel(session: currentState.session, startTime: currentState.startTime)
        case .completed:
            break // Already completed
        }
    }

    func cancel() {
        if case .processing(let currentState) = state {
            cancel(session: currentState.session, startTime: currentState.startTime)
        }
        let failure = POFailure(message: "Authentication was cancelled.", code: .Mobile.cancelled)
        setCompleted(with: .failure(failure))
    }

    // MARK: - Private Nested Types

    @MainActor
    private enum State {

        @MainActor
        struct Processing { // swiftlint:disable:this nesting

            /// Continuation.
            let continuation: Continuation

            /// Authentication session.
            let session: ASWebAuthenticationSession

            /// Start tme.
            let startTime: DispatchTime
        }

        case processing(Processing), completed(Result<URL, POFailure>)
    }

    // MARK: - Private Properties

    private let callback: POWebAuthenticationCallback?, deepLinksService: PODeepLinksService
    private var state: State?

    // MARK: - Private Methods

    /// Cancels given session.
    ///
    /// Calling `cancel` before session is actually presented seems to have no effect. This method uses
    /// a workaround that adds a delay to ensure cancel is called at least 0.3 seconds after the session start.
    private func cancel(session: ASWebAuthenticationSession, startTime: DispatchTime = DispatchTime.now()) {
        let minimumDelay: TimeInterval = 0.3
        Task { @MainActor in
            let delay = minimumDelay - (DispatchTime.now().uptimeSeconds - startTime.uptimeSeconds)
            if delay > 0 {
                try? await Task.sleep(seconds: delay)
            }
            session.cancel()
        }
    }
}

extension WebAuthenticationOperationProxy: PODeepLinkDelegate {

    func deepLinksService(_ service: PODeepLinksService, open url: URL) -> Bool {
        if let callback, !callback.matches(url: url) {
            return false
        }
        setCompleted(with: .success(url))
        return true
    }
}
