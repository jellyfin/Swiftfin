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

/// Lets the rest of the app talk to a Plex server as though it were a Jellyfin server.
///
/// A Plex server is stored with `pathMarker` at the end of its URL. `PlexURLProtocol` answers every
/// request below that path by calling Plex and translating the reply into Jellyfin's JSON, so views,
/// view models and the item store need no knowledge of Plex.
///
/// Media itself never passes through the bridge. Players get a direct Plex URL from `playerURL(for:)`.
enum PlexBridge {

    static let pathMarker = "plex-bridge"

    static func isPlex(_ url: URL?) -> Bool {
        url?.pathComponents.contains(pathMarker) ?? false
    }

    /// The Plex server's own address, without the marker and anything after it.
    static func plexBaseURL(from url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let range = components.percentEncodedPath.range(of: "/" + pathMarker) else { return nil }

        components.percentEncodedPath = String(components.percentEncodedPath[..<range.lowerBound])
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// The part of a bridge URL after the marker, split into decoded components.
    static func bridgePath(of url: URL) -> [String] {
        guard let index = url.pathComponents.firstIndex(of: pathMarker) else { return [] }
        return url.pathComponents[(index + 1)...].filter { $0 != "/" }
    }

    static func bridgeURL(forPlexServer url: URL) -> URL {
        isPlex(url) ? url : url.appendingPathComponent(pathMarker)
    }

    /// Checks whether an address belongs to a Plex server, trying Plex's usual port when none was typed.
    ///
    /// - Returns: The URL to store for the server, or `nil` when it isn't Plex.
    static func detect(_ url: URL) async -> URL? {
        guard !isPlex(url) else { return url }

        var candidates = [url]
        if url.port == nil, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.port = 32400
            if let withPort = components.url {
                candidates.append(withPort)
            }
        }

        return await withTaskGroup(of: (Int, Bool).self) { group in
            for (index, candidate) in candidates.enumerated() {
                group.addTask {
                    let client = PlexClient(baseURL: candidate, credentials: nil, device: .current, timeout: 4)
                    let identity = try? await client.get("/identity")
                    return (index, identity?["machineIdentifier"].string != nil)
                }
            }

            var match: Int?
            for await (index, isPlexServer) in group where isPlexServer {
                match = min(match ?? index, index)
            }
            return match.map { bridgeURL(forPlexServer: candidates[$0]) }
        }
    }

    /// Converts a stream or subtitle URL built against the bridge into one a player can load from Plex.
    /// URLs for Jellyfin servers are returned unchanged.
    static func playerURL(for url: URL) -> URL {
        guard isPlex(url),
              let baseURL = plexBaseURL(from: url),
              let source = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }

        let path = bridgePath(of: url)
        let items = source.queryItems ?? []
        let credentials = PlexCredentials.registered(for: baseURL)

        // Direct play: /Videos/{id}/stream?tag={encoded part path}
        if path.first?.lowercased() == "videos" || path.first?.lowercased() == "audio" {
            guard let tag = items.first(where: { $0.name == "tag" })?.value,
                  let partPath = PlexEncoding.decode(tag) else { return url }

            return PlexClient.url(baseURL: baseURL, path: partPath, token: credentials?.token) ?? url
        }

        // Everything else is already a Plex path, such as a transcode playlist or a subtitle file.
        let query = items.filter { $0.name != "ApiKey" && $0.name != "X-Plex-Token" }
        return PlexClient.url(
            baseURL: baseURL,
            path: "/" + path.joined(separator: "/"),
            query: query.map { ($0.name, $0.value ?? "") },
            token: credentials?.token
        ) ?? url
    }
}

/// URL-safe text encoding for values carried inside Jellyfin identifiers and image tags.
enum PlexEncoding {

    static func encode(_ value: String) -> String {
        Data(value.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ value: String) -> String? {
        var base64 = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 {
            base64 += "="
        }
        return Data(base64Encoded: base64).flatMap { String(data: $0, encoding: .utf8) }
    }
}
