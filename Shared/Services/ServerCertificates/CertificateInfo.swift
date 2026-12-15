//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CryptoKit
import Foundation
import Security

/// What is shown about a certificate.
struct CertificateInfo: Hashable, Identifiable {

    let sha256: String
    let subject: String
    let issuer: String?
    let notBefore: Date?
    let notAfter: Date?

    var id: String {
        sha256
    }

    var isExpired: Bool {
        notAfter.map { $0 < .now } ?? false
    }

    init(_ certificate: SecCertificate) {
        let der = SecCertificateCopyData(certificate) as Data

        sha256 = Self.sha256(der)
        subject = SecCertificateCopySubjectSummary(certificate) as String? ?? ""
        issuer = DER.issuerName(der)
        notBefore = SecCertificateCopyNotValidBeforeDate(certificate) as Date?
        notAfter = SecCertificateCopyNotValidAfterDate(certificate) as Date?
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
