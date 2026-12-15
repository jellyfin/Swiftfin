//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Security

/// PEM encoding of certificates and private keys.
enum PEM {

    /// PEM (one or more `CERTIFICATE` blocks, text around them is ignored) or a single DER certificate.
    static func parseCertificates(_ data: Data) -> [SecCertificate] {
        if let text = String(data: data, encoding: .utf8), text.contains("-----BEGIN") {
            let pattern = #/-----BEGIN CERTIFICATE-----(?<body>[\s\S]*?)-----END CERTIFICATE-----/#

            return text.matches(of: pattern).compactMap { match in
                guard let der = Data(base64Encoded: String(match.output.body), options: .ignoreUnknownCharacters) else { return nil }

                return SecCertificateCreateWithData(nil, der as CFData)
            }
        }

        return SecCertificateCreateWithData(nil, data as CFData).map { [$0] } ?? []
    }

    enum KeyError: LocalizedError {

        case noPrivateKey
        case notExportable(String)
        case unsupportedKey

        var errorDescription: String? {
            switch self {
            case .noPrivateKey:
                "The identity has no private key"
            case let .notExportable(reason):
                "The private key cannot be exported: \(reason)"
            case .unsupportedKey:
                "The private key type is not supported"
            }
        }
    }

    static func encode(_ der: Data, label: String) -> String {
        let body = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return "-----BEGIN \(label)-----\n\(body)\n-----END \(label)-----\n"
    }

    static func certificates(_ certificates: [SecCertificate]) -> String {
        certificates
            .map { encode(SecCertificateCopyData($0) as Data, label: "CERTIFICATE") }
            .joined()
    }

    /// The private key as PKCS#1 (RSA) or SEC1 (EC) PEM.
    static func privateKey(of identity: SecIdentity) throws -> String {
        var key: SecKey?
        SecIdentityCopyPrivateKey(identity, &key)

        guard let key else { throw KeyError.noPrivateKey }

        var error: Unmanaged<CFError>?
        guard let external = SecKeyCopyExternalRepresentation(key, &error) as Data? else {
            let reason = error.map { CFErrorCopyDescription($0.takeRetainedValue()) as String } ?? ""
            throw KeyError.notExportable(reason)
        }

        let attributes = SecKeyCopyAttributes(key) as? [CFString: Any] ?? [:]
        let type = attributes[kSecAttrKeyType] as? String
        let size = attributes[kSecAttrKeySizeInBits] as? Int ?? 0

        switch type {
        case String(kSecAttrKeyTypeRSA):
            // The external representation of an RSA key is PKCS#1
            return encode(external, label: "RSA PRIVATE KEY")
        case String(kSecAttrKeyTypeECSECPrimeRandom):
            return try encode(ecPrivateKey(external, size: size), label: "EC PRIVATE KEY")
        default:
            throw KeyError.unsupportedKey
        }
    }

    /// SEC1 `ECPrivateKey` from the X9.63 external representation (04 || X || Y || K).
    ///
    /// ECPrivateKey ::= SEQUENCE { version INTEGER (1), privateKey OCTET STRING,
    ///                             parameters [0] OID, publicKey [1] BIT STRING }
    static func ecPrivateKey(_ external: Data, size: Int) throws -> Data {
        let curve: [UInt8]

        switch size {
        case 256:
            curve = [0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07] // prime256v1
        case 384:
            curve = [0x2B, 0x81, 0x04, 0x00, 0x22] // secp384r1
        case 521:
            curve = [0x2B, 0x81, 0x04, 0x00, 0x23] // secp521r1
        default:
            throw KeyError.unsupportedKey
        }

        let length = (size + 7) / 8
        let bytes = [UInt8](external)

        guard bytes.count == 1 + 3 * length, bytes.first == 0x04 else { throw KeyError.unsupportedKey }

        let publicKey = Array(bytes[0 ..< 1 + 2 * length])
        let privateKey = Array(bytes[(1 + 2 * length)...])

        let content = DER.element(0x02, [0x01])
            + DER.element(0x04, privateKey)
            + DER.element(0xA0, DER.element(0x06, curve))
            + DER.element(0xA1, DER.element(0x03, [0x00] + publicKey))

        return Data(DER.element(0x30, content))
    }
}
