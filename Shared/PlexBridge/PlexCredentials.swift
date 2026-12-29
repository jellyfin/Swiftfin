//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the bridge needs to act for a signed-in Plex user.
///
/// The app stores a single access token per user. For Plex that token also carries the account's ID and
/// name, because a shared user's server token can't be used to look them up again.
struct PlexCredentials: Codable, Equatable, Sendable {

    let token: String
    let userID: String
    let userName: String

    /// The token for plex.tv itself. Sign-ins saved by earlier versions don't have it.
    let accountToken: String?

    /// For a server's owner the server's token usually works for the account too.
    var watchlistToken: String {
        accountToken ?? token
    }

    private static let prefix = "plex1."

    var accessToken: String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return Self.prefix + PlexEncoding.encode(String(decoding: data, as: UTF8.self))
    }

    init(token: String, userID: String, userName: String, accountToken: String? = nil) {
        self.token = token
        self.userID = userID
        self.userName = userName
        self.accountToken = accountToken
    }

    init?(accessToken: String) {
        guard accessToken.hasPrefix(Self.prefix),
              let json = PlexEncoding.decode(String(accessToken.dropFirst(Self.prefix.count))),
              let value = try? JSONDecoder().decode(Self.self, from: Data(json.utf8)) else { return nil }
        self = value
    }

    // MARK: Registry

    // Image requests and player URLs carry no authorization header, so remember who last used each server.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var registry: [String: PlexCredentials] = [:]

    private static func key(for baseURL: URL) -> String {
        "\(baseURL.host ?? ""):\(baseURL.port ?? 0)\(baseURL.path)".lowercased()
    }

    static func register(_ credentials: PlexCredentials, for baseURL: URL) {
        lock.lock()
        defer { lock.unlock() }
        registry[key(for: baseURL)] = credentials
    }

    static func registered(for baseURL: URL) -> PlexCredentials? {
        lock.lock()
        defer { lock.unlock() }
        return registry[key(for: baseURL)]
    }
}

/// How this app introduces itself to Plex. It appears under Authorized Devices in the user's account.
struct PlexDevice: Equatable, Sendable {

    var clientID: String
    var name: String
    var version: String

    static let product = "Samazon Prime"

    #if os(tvOS)
    static let platform = "tvOS"
    #else
    static let platform = "iOS"
    #endif

    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored: PlexDevice?

    /// The last device seen in a request, or a stored fallback before the first one.
    static var current: PlexDevice {
        lock.lock()
        defer { lock.unlock() }
        if let stored { return stored }

        let key = "plexBridgeClientID"
        let id = UserDefaults.standard.string(forKey: key) ?? UUID().uuidString
        UserDefaults.standard.set(id, forKey: key)
        let device = PlexDevice(clientID: id, name: platform, version: "1.0")
        stored = device
        return device
    }

    /// Reads the fields of a Jellyfin `MediaBrowser` authorization header.
    static func fields(ofAuthorization header: String) -> [String: String] {
        var result: [String: String] = [:]
        let body = header.replacingOccurrences(of: "MediaBrowser ", with: "")
        for pair in body.components(separatedBy: ",") {
            guard let equals = pair.firstIndex(of: "=") else { continue }
            let name = pair[..<equals].trimmingCharacters(in: .whitespaces)
            let value = pair[pair.index(after: equals)...].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            result[name] = value.removingPercentEncoding ?? value
        }
        return result
    }

    static func update(from fields: [String: String]) -> PlexDevice {
        var device = current
        device.clientID = fields["DeviceId"].flatMap { $0.isEmpty ? nil : $0 } ?? device.clientID
        device.name = fields["Device"].flatMap { $0.isEmpty ? nil : $0 } ?? device.name
        device.version = fields["Version"].flatMap { $0.isEmpty ? nil : $0 } ?? device.version

        lock.lock()
        defer { lock.unlock() }
        stored = device
        return device
    }

    var headers: [(String, String)] {
        [
            ("X-Plex-Client-Identifier", clientID),
            ("X-Plex-Product", Self.product),
            ("X-Plex-Version", version),
            ("X-Plex-Platform", Self.platform),
            ("X-Plex-Device", Self.platform),
            ("X-Plex-Device-Name", name),
        ]
    }
}
