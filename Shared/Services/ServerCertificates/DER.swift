//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// The few DER structures that the Security framework does not read or write on iOS and tvOS.
enum DER {

    // MARK: - Writing

    static func element(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        [tag] + length(content.count) + content
    }

    static func length(_ count: Int) -> [UInt8] {
        guard count >= 0x80 else { return [UInt8(count)] }

        var bytes: [UInt8] = []
        var value = count

        while value > 0 {
            bytes.insert(UInt8(value & 0xFF), at: 0)
            value >>= 8
        }

        return [0x80 | UInt8(bytes.count)] + bytes
    }

    // MARK: - Reading

    private struct Element {

        let tag: UInt8
        let content: Range<Int>
    }

    private static func read(_ bytes: [UInt8], at cursor: inout Int, end: Int) -> Element? {
        guard end - cursor >= 2 else { return nil }

        let tag = bytes[cursor]
        var length = Int(bytes[cursor + 1])
        cursor += 2

        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, end - cursor >= count else { return nil }

            length = 0
            for _ in 0 ..< count {
                length = (length << 8) | Int(bytes[cursor])
                cursor += 1
            }
        }

        guard end - cursor >= length else { return nil }

        let element = Element(tag: tag, content: cursor ..< cursor + length)
        cursor += length
        return element
    }

    /// The common name (or else the organization) of the issuer.
    ///
    /// Certificate ::= SEQUENCE { tbsCertificate SEQUENCE { [0] version OPTIONAL, serial, signature, issuer, ... } }
    static func issuerName(_ der: Data) -> String? {
        let bytes = [UInt8](der)
        var cursor = 0

        guard let certificate = read(bytes, at: &cursor, end: bytes.count), certificate.tag == 0x30 else { return nil }

        cursor = certificate.content.lowerBound
        guard let tbs = read(bytes, at: &cursor, end: certificate.content.upperBound), tbs.tag == 0x30 else { return nil }

        cursor = tbs.content.lowerBound
        let end = tbs.content.upperBound

        guard let first = read(bytes, at: &cursor, end: end) else { return nil }

        // Version is optional, the serial number follows it
        if first.tag == 0xA0, read(bytes, at: &cursor, end: end) == nil {
            return nil
        }

        guard read(bytes, at: &cursor, end: end) != nil, // signature algorithm
              let issuer = read(bytes, at: &cursor, end: end),
              issuer.tag == 0x30
        else { return nil }

        var commonName: String?
        var organization: String?

        // Name ::= SEQUENCE OF SET OF SEQUENCE { type OID, value }
        cursor = issuer.content.lowerBound
        while cursor < issuer.content.upperBound {
            guard let set = read(bytes, at: &cursor, end: issuer.content.upperBound), set.tag == 0x31 else { break }

            var setCursor = set.content.lowerBound
            while setCursor < set.content.upperBound {
                guard let pair = read(bytes, at: &setCursor, end: set.content.upperBound), pair.tag == 0x30 else { break }

                var pairCursor = pair.content.lowerBound
                guard let oid = read(bytes, at: &pairCursor, end: pair.content.upperBound),
                      oid.tag == 0x06,
                      let value = read(bytes, at: &pairCursor, end: pair.content.upperBound),
                      oid.content.count == 3,
                      bytes[oid.content.lowerBound] == 0x55,
                      bytes[oid.content.lowerBound + 1] == 0x04
                else { continue }

                let encoding: String.Encoding = value.tag == 0x0C ? .utf8 : .isoLatin1
                let text = String(bytes: bytes[value.content], encoding: encoding)

                switch bytes[oid.content.lowerBound + 2] {
                case 0x03 where commonName == nil:
                    commonName = text
                case 0x0A where organization == nil:
                    organization = text
                default: ()
                }
            }
        }

        return commonName ?? organization
    }
}
