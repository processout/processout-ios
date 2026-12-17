//
//  PODeepLinkDelegate.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 17.12.2026.
//

import Foundation

/// A delegate that handles deep links.
@_spi(PO)
public protocol PODeepLinkDelegate: AnyObject, Sendable {

    /// Asks the delegate to open the given deep link.
    ///
    /// - Parameters:
    ///   - service: The service that received the deep link.
    ///   - url: The URL of the deep link or universal link.
    /// - Returns: `true` if the delegate handles the deep link, `false` otherwise.
    @MainActor
    func deepLinksService(_ service: PODeepLinksService, open url: URL) -> Bool
}
