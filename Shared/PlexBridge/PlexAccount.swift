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

/// Signs people in with their Plex account and finds the servers they can use.
struct PlexAccount {

    /// A sign-in waiting to be approved on Plex's website.
    struct Pin: Identifiable, Equatable, Sendable {
        let id: String
        let code: String
        let expiration: Date
    }

    enum SignInError: Error, Equatable {
        case expired
    }

    let device: PlexDevice

    // Approved pins, so that signing in to a server doesn't depend on Plex handing out the token twice.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var approvedTokens: [String: String] = [:]

    static func approvedToken(pinID: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return approvedTokens[pinID]
    }

    private static func store(token: String, pinID: String) {
        lock.lock()
        defer { lock.unlock() }
        approvedTokens[pinID] = token
    }

    private func client(token: String? = nil) -> PlexClient {
        PlexClient(
            baseURL: PlexClient.accountURL,
            credentials: token.map { PlexCredentials(token: $0, userID: "", userName: "") },
            device: device
        )
    }

    // MARK: Sign in

    /// - Parameter isTyped: Whether the person types the code at plex.tv/link. Codes for the web page are longer.
    func makePin(isTyped: Bool) async throws -> Pin {
        let reply = try await client().json(
            "/api/v2/pins",
            method: "POST",
            form: isTyped ? nil : [("strong", "true")]
        )
        guard let id = reply["id"].string, let code = reply["code"].string else { throw PlexError(statusCode: 502) }
        return Pin(id: id, code: code, expiration: Date(timeIntervalSinceNow: reply["expiresIn"].double ?? 900))
    }

    /// Plex's own sign-in page for a pin.
    func signInURL(for pin: Pin) -> URL? {
        let values = [
            ("clientID", device.clientID),
            ("code", pin.code),
            ("context[device][product]", PlexDevice.product),
            ("context[device][platform]", PlexDevice.platform),
            ("context[device][device]", device.name),
        ]
        let fragment = values.map { PlexClient.encoded($0.0) + "=" + PlexClient.encoded($0.1) }.joined(separator: "&")
        return URL(string: "https://app.plex.tv/auth#?" + fragment)
    }

    /// Waits until the pin is approved.
    ///
    /// - Returns: The account's token.
    func token(for pin: Pin) async throws -> String {
        while Date() < pin.expiration {
            do {
                if let token = try await client().get("/api/v2/pins/\(pin.id)")["authToken"].string {
                    Self.store(token: token, pinID: pin.id)
                    return token
                }
            } catch let error as PlexError where error.statusCode == 404 {
                throw SignInError.expired
            } catch let error as PlexError where error.statusCode != 429 && error.statusCode < 500 {
                throw error
            } catch {
                // The connection may drop briefly while the person is signing in.
                try Task.checkCancellation()
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        throw SignInError.expired
    }

    // MARK: Servers

    /// The servers this account owns or has been given access to.
    func servers(token: String) async throws -> [PlexServer] {
        let reply = try await client(token: token).get(
            "/api/v2/resources",
            query: [("includeHttps", "1"), ("includeRelay", "1")]
        )
        return PlexServer.servers(from: reply)
    }
}

/// A server listed in someone's Plex account.
struct PlexServer: Identifiable, Equatable, Sendable {

    enum Reach: Int, Comparable, Sendable {
        case local
        case remote
        case relay

        static func < (lhs: Reach, rhs: Reach) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    struct Connection: Equatable, Sendable {
        let url: URL
        let reach: Reach
    }

    let id: String
    let name: String
    let connections: [Connection]

    static func servers(from resources: PlexNode) -> [PlexServer] {
        resources.array.compactMap { resource in
            let provides = resource["provides"].string?.components(separatedBy: ",") ?? []
            guard provides.contains("server"),
                  resource["accessToken"].string != nil,
                  let id = resource["clientIdentifier"].string else { return nil }

            return PlexServer(
                id: id,
                name: resource["name"].string ?? "Plex",
                connections: connections(from: resource)
            )
        }
    }

    private static func connections(from resource: PlexNode) -> [Connection] {
        var result: [Connection] = []

        func append(_ url: URL?, _ reach: Reach) {
            guard let url, !result.contains(where: { $0.url == url }) else { return }
            result.append(Connection(url: url, reach: reach))
        }

        for connection in resource["connections"].array {
            let reach: Reach = connection["relay"].bool ? .relay : connection["local"].bool ? .local : .remote
            append(connection["uri"].string.flatMap(URL.init(string:)), reach)

            // Some routers block the names behind Plex's secure local addresses, so also try the plain address.
            if reach == .local, !resource["httpsRequired"].bool,
               let address = connection["address"].string, !address.contains(":"),
               let port = connection["port"].int {
                append(URL(string: "http://\(address):\(port)"), .local)
            }
        }

        // Secure addresses first within each kind.
        return result.enumerated()
            .sorted { lhs, rhs in
                (lhs.element.reach.rawValue, lhs.element.url.scheme == "https" ? 0 : 1, lhs.offset) <
                    (rhs.element.reach.rawValue, rhs.element.url.scheme == "https" ? 0 : 1, rhs.offset)
            }
            .map(\.element)
    }

    /// Tries every address and returns those worth keeping, best first. Empty when none answered.
    func usableConnections(device: PlexDevice) async -> [Connection] {
        let answered = await withTaskGroup(of: Int?.self) { group in
            for (index, connection) in connections.enumerated() {
                group.addTask {
                    let client = PlexClient(baseURL: connection.url, credentials: nil, device: device, timeout: 6)
                    let identity = try? await client.get("/identity")
                    return identity?["machineIdentifier"].string == id ? index : nil
                }
            }

            var indices: Set<Int> = []
            for await case let index? in group {
                indices.insert(index)
            }
            return indices
        }
        return Self.ordered(connections, answered: answered)
    }

    /// Addresses that answered come first. Others are kept for when the person is on another network, except
    /// that plain addresses are only kept when they were needed. The slow relay always comes last.
    static func ordered(_ connections: [Connection], answered: Set<Int>) -> [Connection] {
        guard !answered.isEmpty else { return [] }

        let items = connections.enumerated().map { (connection: $0.element, isAnswering: answered.contains($0.offset)) }
        let hasSecureLocal = items.contains {
            $0.isAnswering && $0.connection.reach == .local && $0.connection.url.scheme == "https"
        }
        let hasLocal = items.contains { $0.isAnswering && $0.connection.reach == .local }

        let direct = items.filter { $0.connection.reach != .relay }
        let relay = items.filter { $0.connection.reach == .relay }

        let reachable = direct.filter { item in
            item.isAnswering && !(item.connection.reach == .local && item.connection.url.scheme != "https" && hasSecureLocal)
        }
        let unreachable = direct.filter { item in
            guard !item.isAnswering else { return false }
            // At home, an address that doesn't answer never will, such as one inside a container.
            return item.connection.reach == .local ? !hasLocal && item.connection.url.scheme == "https" : true
        }

        return (reachable + unreachable + relay).map(\.connection)
    }
}

/// Remembers server names, which Plex only tells people who are signed in.
enum PlexServerName {

    private static func key(_ id: String) -> String {
        "plexBridgeServerName." + id
    }

    static func store(_ name: String, id: String) {
        UserDefaults.standard.set(name, forKey: key(id))
    }

    static func stored(id: String) -> String? {
        UserDefaults.standard.string(forKey: key(id))
    }
}
