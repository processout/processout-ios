//
//  MulticastDelegate.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 17.12.2026.
//

/// A thread-safe collection of delegates that holds each delegate weakly.
///
/// The collection keeps the delegates in the order of addition and ignores a delegate that is already in it. A
/// delegate leaves the collection when you remove it or when it is deallocated.
///
/// `Delegate` is usually the existential of a delegate protocol, such as `any PODeepLinkDelegate`. Swift does not
/// let an existential satisfy an `AnyObject` constraint, so the delegate protocol must refine `AnyObject`.
final class MulticastDelegate<Delegate: Sendable>: Sendable {

    init() {
        storage = .init(wrappedValue: [])
    }

    /// The delegates that are alive, in the order of addition.
    ///
    /// The value is a snapshot. Call the delegates from the snapshot, so that a delegate can add or remove
    /// delegates while you call it.
    var delegates: [Delegate] {
        storage.withLock { storage in
            storage.removeAll { $0.object == nil }
            return storage.compactMap { $0.object as? Delegate }
        }
    }

    /// Adds the given delegate. If the collection already contains the delegate, the method does nothing.
    ///
    /// - Precondition: The delegate is a class instance.
    func add(_ delegate: Delegate) {
        let object = Self.object(of: delegate)
        storage.withLock { storage in
            storage.removeAll { $0.object == nil }
            guard !storage.contains(where: { $0.object === object }) else {
                return
            }
            storage.append(WeakReference(object: object))
        }
    }

    /// Removes the given delegate. If the collection does not contain the delegate, the method does nothing.
    ///
    /// - Precondition: The delegate is a class instance.
    func remove(_ delegate: Delegate) {
        let object = Self.object(of: delegate)
        storage.withLock { storage in
            storage.removeAll { $0.object == nil || $0.object === object }
        }
    }

    // MARK: - Private Nested Types

    private struct WeakReference {
        weak var object: AnyObject?
    }

    // MARK: - Private Properties

    private let storage: POUnfairlyLocked<[WeakReference]>

    // MARK: - Private Methods

    /// Returns the delegate as an object. A value type would be boxed in a new object that nothing retains, so the
    /// collection would lose it at once.
    private static func object(of delegate: Delegate) -> AnyObject {
        precondition(type(of: delegate as Any) is AnyClass, "Delegate must be a class instance.")
        return delegate as AnyObject
    }
}
