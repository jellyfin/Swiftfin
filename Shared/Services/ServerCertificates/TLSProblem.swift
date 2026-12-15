//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// A problem seen during a TLS handshake, used to explain a failed connection.
enum TLSProblem: Hashable {

    /// The server certificate is not signed by a trusted CA. Has the issuer name when it is known.
    case untrusted(issuer: String?)
    case expired(Date?)
    case notYetValid(Date?)
    case hostnameMismatch
    /// The system refused the certificate for another reason (validity too long, key usage, weak key).
    case rejectedBySystem(String)
    case clientCertificateRequired
    /// A client certificate is configured but cannot be loaded from the Keychain.
    case clientCertificateUnavailable
    /// A client certificate was sent. A failed request right after it means it was rejected.
    case clientCertificateSent(rejected: Bool)
    case clientCertificateExpired(Date?, rejected: Bool)

    /// Whether importing a CA certificate can fix this problem.
    var needsCA: Bool {
        if case .untrusted = self { return true }
        return false
    }

    /// Whether importing a client certificate can fix this problem.
    var needsClientCertificate: Bool {
        switch self {
        case .clientCertificateRequired, .clientCertificateUnavailable,
             .clientCertificateSent(rejected: true), .clientCertificateExpired(_, rejected: true):
            true
        default:
            false
        }
    }

    /// A problem worth showing. A client certificate that was sent is only a problem when it was rejected.
    var isFailure: Bool {
        switch self {
        case let .clientCertificateSent(rejected):
            rejected
        case let .clientCertificateExpired(_, rejected):
            rejected
        default:
            true
        }
    }

    var message: String {
        switch self {
        case let .untrusted(issuer):
            if let issuer, issuer.isNotEmpty {
                L10n.certificateUntrustedIssuer(issuer)
            } else {
                L10n.certificateUntrusted
            }

        case let .expired(date):
            if let date {
                L10n.certificateExpiredOn(date.formatted(date: .abbreviated, time: .omitted))
            } else {
                L10n.certificateExpired
            }

        case let .notYetValid(date):
            if let date {
                L10n.certificateNotYetValidUntil(date.formatted(date: .abbreviated, time: .omitted))
            } else {
                L10n.certificateNotYetValid
            }

        case .hostnameMismatch:
            L10n.certificateHostnameMismatch

        case let .rejectedBySystem(reason):
            L10n.certificateRejectedBySystem(reason)

        case .clientCertificateRequired:
            L10n.clientCertificateRequired

        case .clientCertificateUnavailable:
            L10n.clientCertificateUnavailable

        case .clientCertificateSent:
            L10n.clientCertificateRejected

        case let .clientCertificateExpired(date, _):
            if let date {
                L10n.clientCertificateExpiredOn(date.formatted(date: .abbreviated, time: .omitted))
            } else {
                L10n.clientCertificateRejected
            }
        }
    }
}

/// A connection failed because of a TLS problem.
struct TLSProblemError: LocalizedError, Hashable {

    let endpoint: TLSEndpoint
    let problem: TLSProblem
    /// The address of the failed request, to test certificates with.
    let url: URL

    var errorDescription: String? {
        problem.message
    }
}
