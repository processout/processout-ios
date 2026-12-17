//
//  PODeepLinksService.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 17.12.2026.
//

import Foundation

/// A service that delivers deep links to its delegates.
///
/// The service holds each delegate weakly.
@_spi(PO)
public protocol PODeepLinksService: POService {

    /// Delivers the given deep link to every delegate.
    ///
    /// - Parameter url: The URL of the deep link or universal link.
    /// - Returns: `true` if at least one delegate handles the deep link, `false` otherwise.
    @MainActor
    func process(url: URL) -> Bool

    /// Adds the given delegate. If the service already has the delegate, the method does nothing.
    func add(delegate: PODeepLinkDelegate)

    /// Removes the given delegate. If the service does not have the delegate, the method does nothing.
    func remove(delegate: PODeepLinkDelegate)
}
