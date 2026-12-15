//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// A TLS server, identified by its host and port.
///
/// Certificates are stored per endpoint, like in the other Jellyfin clients.
struct TLSEndpoint: Hashable, Codable, Identifiable, CustomStringConvertible {

    let host: String
    let port: Int

    var id: String {
        key
    }

    /// The key used for storage, like `example.com_8920`.
    var key: String {
        "\(host)_\(port)"
    }

    var description: String {
        port == 443 ? host : "\(host.contains(":") ? "[\(host)]" : host):\(port)"
    }

    init?(host: String?, port: Int?) {
        guard var value = host?.trimmingCharacters(in: .whitespaces).lowercased() else { return nil }

        if value.hasPrefix("["), value.hasSuffix("]") {
            value = String(value.dropFirst().dropLast())
        }

        while value.hasSuffix(".") {
            value.removeLast()
        }

        let port = port ?? 0

        guard value.isNotEmpty, port <= 65535 else { return nil }

        self.host = value
        self.port = port <= 0 ? 443 : port
    }

    /// The endpoint of an `https` or `wss` URL. Other URLs have no endpoint.
    init?(url: URL?) {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "wss" else { return nil }

        self.init(host: url.host, port: url.port)
    }

    /// The `https` URL of an address typed by the user, like `example.com:8920`. Without a scheme it is `https`.
    static func httpsURL(fromAddress address: String) -> URL? {
        let value = address.trimmingCharacters(in: .whitespacesAndNewlines)

        guard value.isNotEmpty,
              let url = URL(string: value.contains("://") ? value : "https://\(value)"),
              url.scheme?.lowercased() == "https",
              TLSEndpoint(url: url) != nil
        else { return nil }

        return url
    }

    init?(key: String) {
        guard let separator = key.lastIndex(of: "_"),
              let port = Int(key[key.index(after: separator)...])
        else { return nil }

        self.init(host: String(key[..<separator]), port: port)
    }
}
