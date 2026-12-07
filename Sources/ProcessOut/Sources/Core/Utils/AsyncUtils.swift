//
//  AsyncUtils.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 08.12.2023.
//

import Foundation

// MARK: - Timeout

/// Performs the given operation and fails with `timeoutError` if it doesn't complete within `timeout`.
///
/// - Warning: operation should support cancellation, otherwise calling this method has no effect.
func withTimeout<T: Sendable, Failure: Error>(
    _ timeout: TimeInterval,
    error timeoutError: Failure,
    perform operation: @escaping @Sendable @isolated(any) () async throws(Failure) -> T
) async throws(Failure) -> T {
    let task = Task {
        await Result(catching: operation)
    }
    let timeoutTask = Task {
        do {
            try await Task.sleep(seconds: timeout)
        } catch {
            return false // Cancelled before timeout was reached.
        }
        task.cancel()
        return true
    }
    let result = await withTaskCancellationHandler {
        await task.value
    } onCancel: {
        task.cancel()
        timeoutTask.cancel()
    }
    timeoutTask.cancel()
    switch result {
    case .success(let value):
        return value
    case .failure(let error):
        throw await timeoutTask.value ? timeoutError : error
    }
}

// MARK: - Retry

/// Retries the given operation until it returns a value.
///
/// - Parameters:
///   - operation: operation to retry. Returns `nil` when the value isn't available yet.
///   - shouldRetry: closure that determines whether operation should be retried after it fails with the given error.
///   - timeout: maximum amount of time to retry for.
///   - timeoutError: error thrown when timeout is reached.
///   - cancellationError: error thrown when retrying stops before the value becomes available.
///   - retryStrategy: strategy that defines delay between retries.
@_spi(PO)
public func retry<T: Sendable, Failure: Error>( // swiftlint:disable:this function_parameter_count
    operation: @escaping @Sendable @isolated(any) () async throws(Failure) -> T?,
    shouldRetry: @escaping @Sendable (Failure) -> Bool,
    timeout: TimeInterval,
    timeoutError: Failure,
    cancellationError: Failure,
    retryStrategy: RetryStrategy
) async throws(Failure) -> T {
    try await withTimeout(timeout, error: timeoutError) { () async throws(Failure) -> T in
        var attempt = 0
        repeat {
            let lastError: Failure
            do throws(Failure) {
                if let value = try await operation() {
                    return value
                }
                // Value isn't ready yet. Thrown only if polling stops before it becomes available,
                // i.e. on cancellation or once retries are exhausted. On timeout it is replaced.
                lastError = cancellationError
            } catch where shouldRetry(error) {
                lastError = error
            }
            guard attempt < retryStrategy.maximumRetries, !Task.isCancelled else {
                throw lastError
            }
            do {
                let delay = retryStrategy.interval(for: attempt)
                try await Task.sleep(seconds: delay)
            } catch {
                throw cancellationError
            }
            attempt += 1
        } while true
    }
}
