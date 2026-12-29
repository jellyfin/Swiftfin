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

/// The Watchlist of a Plex account. It lives on Plex's website, not on a server, and stands in for favorites.
///
/// Titles are known by the last part of their `guid`, such as `5d776` in `plex://movie/5d776`.
final class PlexWatchlist: @unchecked Sendable {

    /// Tests replace this with one that talks to a stand-in for Plex's website.
    nonisolated(unsafe) static var shared = PlexWatchlist()

    /// How long a copy is used before it is checked for changes made in other Plex apps.
    private static let lifetime: TimeInterval = 60
    private static let pageSize = 100

    private struct Entry {
        var guids: Set<String> = []
        var checked = Date.distantPast
        /// Goes up with every change made here, so that a slower refresh can't undo it.
        var revision = 0
        var refresh: Task<Void, Never>?
    }

    private let baseURL: URL
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    init(baseURL: URL = URL(string: "https://discover.provider.plex.tv")!) {
        self.baseURL = baseURL
    }

    /// Only movies and shows that Plex recognized can be on the Watchlist.
    static func titleID(guid: String?) -> String? {
        guard let guid, guid.hasPrefix("plex://movie/") || guid.hasPrefix("plex://show/") else { return nil }
        return guid.components(separatedBy: "/").last.flatMap { $0.isEmpty ? nil : $0 }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func client(_ credentials: PlexCredentials, device: PlexDevice, timeout: TimeInterval) -> PlexClient {
        PlexClient(
            baseURL: baseURL,
            credentials: PlexCredentials(token: credentials.watchlistToken, userID: "", userName: ""),
            device: device,
            timeout: timeout
        )
    }

    // MARK: Reading

    /// The guids on the Watchlist. It is empty when Plex's website can't be reached, so libraries still load.
    ///
    /// - Parameter isCurrent: Whether to wait for a newer copy when the last one is old.
    func guids(for credentials: PlexCredentials?, device: PlexDevice, isCurrent: Bool) async -> Set<String> {
        guard let credentials else { return [] }

        let key = credentials.watchlistToken
        let (refresh, isFirst): (Task<Void, Never>?, Bool) = withLock {
            let entry = entries[key] ?? Entry()
            let isFirst = entry.checked == .distantPast
            if let refresh = entry.refresh { return (refresh, isFirst) }
            guard Date().timeIntervalSince(entry.checked) > Self.lifetime else { return (nil, false) }

            var updated = entry
            let refresh = Task { await self.refresh(credentials, device: device, revision: entry.revision) }
            updated.refresh = refresh
            entries[key] = updated
            return (refresh, isFirst)
        }

        if isCurrent || isFirst {
            await refresh?.value
        }
        return withLock { entries[key]?.guids ?? [] }
    }

    private func refresh(_ credentials: PlexCredentials, device: PlexDevice, revision: Int) async {
        let found = try? await load(client(credentials, device: device, timeout: 4))
        withLock {
            var entry = entries[credentials.watchlistToken] ?? Entry()
            if let found, entry.revision == revision {
                entry.guids = found
            }
            entry.checked = Date()
            entry.refresh = nil
            entries[credentials.watchlistToken] = entry
        }
    }

    private func load(_ client: PlexClient) async throws -> Set<String> {
        var result: Set<String> = []
        var start = 0
        while true {
            let reply = try await client.get("/library/sections/watchlist/all", query: [
                ("X-Plex-Container-Start", "\(start)"),
                ("X-Plex-Container-Size", "\(Self.pageSize)"),
            ])
            let items = reply["Metadata"].array
            result.formUnion(items.compactMap { $0["guid"].string })
            start += items.count
            guard !items.isEmpty, start < reply["totalSize"].int ?? 0 else { return result }
        }
    }

    // MARK: Changing

    func set(_ guid: String, isListed: Bool, for credentials: PlexCredentials, device: PlexDevice) async throws {
        guard let id = Self.titleID(guid: guid) else { throw PlexError(statusCode: 400) }

        do {
            _ = try await client(credentials, device: device, timeout: 20).data(
                isListed ? "/actions/addToWatchlist" : "/actions/removeFromWatchlist",
                method: "PUT",
                query: [("ratingKey", id)]
            )
        } catch let error as PlexError where error.statusCode < 500 && error.statusCode != 401 {
            // Plex may refuse a change that was already made in another app. Ask it before giving up.
            guard try await isOnWatchlist(guid, credentials: credentials, device: device) == isListed else { throw error }
        }

        withLock {
            var entry = entries[credentials.watchlistToken] ?? Entry()
            if isListed {
                entry.guids.insert(guid)
            } else {
                entry.guids.remove(guid)
            }
            entry.revision += 1
            entries[credentials.watchlistToken] = entry
        }
    }

    private func isOnWatchlist(_ guid: String, credentials: PlexCredentials, device: PlexDevice) async throws -> Bool {
        try await load(client(credentials, device: device, timeout: 10)).contains(guid)
    }
}
