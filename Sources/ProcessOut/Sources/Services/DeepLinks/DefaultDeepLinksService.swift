//
//  DefaultDeepLinksService.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 17.12.2026.
//

import Foundation

final class DefaultDeepLinksService: PODeepLinksService {

    init(logger: POLogger) {
        self.logger = logger
        delegates = .init()
    }

    // MARK: - PODeepLinksService

    @MainActor
    func process(url: URL) -> Bool {
        let delegates = delegates.delegates
        guard !delegates.isEmpty else {
            logger.debug("No delegates for deep link, ignored.")
            return false
        }
        var isHandled = false
        for delegate in delegates {
            // Every delegate receives the deep link.
            isHandled = delegate.deepLinksService(self, open: url) || isHandled
        }
        if !isHandled {
            logger.debug("Delegates did not handle deep link.")
        }
        return isHandled
    }

    func add(delegate: PODeepLinkDelegate) {
        delegates.add(delegate)
    }

    func remove(delegate: PODeepLinkDelegate) {
        delegates.remove(delegate)
    }

    // MARK: - Private Properties

    private let logger: POLogger
    private let delegates: MulticastDelegate<PODeepLinkDelegate>
}
