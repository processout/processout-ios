//
//  PONativeAlternativePaymentRedirectResultV2.swift
//  ProcessOut
//
//  Created by Andrii Vysotskyi on 23.12.2025.
//

import Foundation

public struct PONativeAlternativePaymentRedirectResultV2: Sendable, Encodable {

    @_spi(PO)
    public struct Result: Sendable, Encodable {

        /// Result URL.
        public let url: URL

        public init(url: URL) {
            self.url = url
        }
    }

    /// The reason why the customer was not redirected.
    @_spi(PO)
    public struct FailureReason: Sendable, Hashable, RawRepresentable {

        /// The string value of the reason.
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }
    }

    /// Indicates whether customer was redirected successfully.
    public let success: Bool

    /// The key of the redirect that opened, if any.
    @_spi(PO)
    public let key: String?

    /// The reason why the customer was not redirected, if any.
    @_spi(PO)
    public let failureReason: FailureReason?

    /// The keys of the redirects that failed, in the order that they were tried.
    @_spi(PO)
    public let failedLinkKeys: [String]?

    /// Redirect result.
    @_spi(PO)
    public let result: Result?

    @_spi(PO)
    public init(
        success: Bool,
        key: String? = nil,
        failureReason: FailureReason? = nil,
        failedLinkKeys: [String]? = nil,
        result: Result? = nil
    ) {
        self.success = success
        self.key = key
        self.failureReason = failureReason
        self.failedLinkKeys = failedLinkKeys
        self.result = result
    }

    public init(success: Bool) {
        self.init(success: success, key: nil)
    }
}

extension PONativeAlternativePaymentRedirectResultV2.FailureReason: Encodable {

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

@_spi(PO)
extension PONativeAlternativePaymentRedirectResultV2.FailureReason {

    /// The redirect did not open the app.
    public static let appNotOpened = Self(rawValue: "app_not_opened")

    /// The customer cancelled the redirect.
    public static let cancelled = Self(rawValue: "cancelled")

    /// The redirect failed because of an error.
    public static let error = Self(rawValue: "error")
}
