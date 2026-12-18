//
//  MulticastDelegateTests.swift
//  ProcessOutTests
//
//  Created by Andrii Vysotskyi on 18.12.2026.
//

import Foundation
import Testing
@testable @_spi(PO) import ProcessOut

struct MulticastDelegateTests {

    // MARK: - Add

    @Test
    func delegates_whenEmpty_returnsNoDelegates() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()

        // Then
        #expect(sut.delegates.isEmpty)
    }

    @Test
    func add_keepsDelegatesInOrderOfAddition() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegates = (0..<3).map { _ in TestDelegateImpl() }

        // When
        delegates.forEach { sut.add($0) }

        // Then
        #expect(identifiers(of: sut.delegates) == delegates.map(ObjectIdentifier.init))
    }

    @Test
    func add_whenDelegateIsExistential_addsDelegate() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegate: any TestDelegate = TestDelegateImpl()

        // When
        sut.add(delegate)

        // Then
        #expect(identifiers(of: sut.delegates) == [ObjectIdentifier(delegate)])
    }

    @Test
    func add_whenDelegateIsAlreadyAdded_ignoresDelegate() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegate = TestDelegateImpl()
        sut.add(delegate)

        // When
        sut.add(delegate)

        // Then
        #expect(sut.delegates.count == 1)
    }

    @Test
    func add_doesNotRetainDelegate() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        weak var weakDelegate: TestDelegateImpl?

        // When
        do {
            let delegate = TestDelegateImpl()
            weakDelegate = delegate
            sut.add(delegate)
        }

        // Then
        #expect(weakDelegate == nil)
        #expect(sut.delegates.isEmpty)
    }

    @Test
    func add_whenCalledConcurrently_addsEveryDelegate() async {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegates = (0..<100).map { _ in TestDelegateImpl() }

        // When
        await withTaskGroup(of: Void.self) { group in
            for delegate in delegates {
                group.addTask { sut.add(delegate) }
            }
        }

        // Then
        #expect(Set(identifiers(of: sut.delegates)) == Set(delegates.map(ObjectIdentifier.init)))
    }

    // MARK: - Remove

    @Test
    func remove_removesOnlyGivenDelegate() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegates = (0..<3).map { _ in TestDelegateImpl() }
        delegates.forEach { sut.add($0) }

        // When
        sut.remove(delegates[1])

        // Then
        #expect(identifiers(of: sut.delegates) == [delegates[0], delegates[2]].map(ObjectIdentifier.init))
    }

    @Test
    func remove_whenDelegateIsExistential_removesDelegate() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegate: any TestDelegate = TestDelegateImpl()
        sut.add(delegate)

        // When
        sut.remove(delegate)

        // Then
        #expect(sut.delegates.isEmpty)
    }

    @Test
    func remove_whenDelegateIsNotAdded_keepsDelegates() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegate = TestDelegateImpl()
        sut.add(delegate)

        // When
        sut.remove(TestDelegateImpl())

        // Then
        #expect(identifiers(of: sut.delegates) == [ObjectIdentifier(delegate)])
    }

    @Test
    func delegates_whenDelegateRemovesItselfDuringCall_doesNotDeadlock() {
        // Given
        let sut = MulticastDelegate<any TestDelegate>()
        let delegate = TestDelegateImpl()
        delegate.onCall = { [unowned delegate] in
            sut.remove(delegate)
        }
        sut.add(delegate)

        // When
        sut.delegates.forEach { $0.call() }

        // Then
        #expect(sut.delegates.isEmpty)
    }

    // MARK: - Private Methods

    private func identifiers(of delegates: [any TestDelegate]) -> [ObjectIdentifier] {
        delegates.map(ObjectIdentifier.init)
    }
}

private protocol TestDelegate: AnyObject, Sendable {

    func call()
}

private final class TestDelegateImpl: TestDelegate, @unchecked Sendable {

    var onCall: (() -> Void)?

    func call() {
        onCall?()
    }
}
