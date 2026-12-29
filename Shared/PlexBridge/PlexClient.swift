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

/// Read access to loosely typed Plex JSON. Plex sends some numbers and flags as strings.
struct PlexNode {

    let value: Any?

    init(_ value: Any?) {
        self.value = value is NSNull ? nil : value
    }

    subscript(key: String) -> PlexNode {
        PlexNode((value as? [String: Any])?[key])
    }

    /// Plex sends a lone child as an object instead of an array in some places.
    var array: [PlexNode] {
        if let values = value as? [Any] {
            return values.map(PlexNode.init)
        }
        return value is [String: Any] ? [self] : []
    }

    var string: String? {
        if let string = value as? String { return string.isEmpty ? nil : string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    var int: Int? {
        if let number = value as? NSNumber { return number.intValue }
        return (value as? String).flatMap { Int($0) ?? Double($0).map { Int($0) } }
    }

    var double: Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        return (value as? String).flatMap(Double.init)
    }

    var bool: Bool {
        if let string = value as? String { return string == "1" || string.lowercased() == "true" }
        return (value as? NSNumber)?.boolValue ?? false
    }
}

struct PlexError: Error, Equatable {
    let statusCode: Int
}

/// A plain Plex HTTP client. It never goes through `PlexURLProtocol`.
struct PlexClient {

    static let accountURL = URL(string: "https://plex.tv")!

    let baseURL: URL
    let credentials: PlexCredentials?
    let device: PlexDevice
    var timeout: TimeInterval = 20

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    // Leaves out characters that have a meaning inside a query value.
    private static let queryValueCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func encoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: queryValueCharacters) ?? value
    }

    /// - Parameter path: A Plex path, which may already hold a query.
    static func url(baseURL: URL, path: String, query: [(String, String)] = [], token: String? = nil) -> URL? {
        // Artwork for people is hosted by Plex and needs no token.
        if path.hasPrefix("http://") || path.hasPrefix("https://") { return URL(string: path) }

        var pairs = query
        if let token {
            pairs.append(("X-Plex-Token", token))
        }

        var base = baseURL.absoluteString
        while base.hasSuffix("/") {
            base.removeLast()
        }

        let encodedPath = path.contains("%")
            ? path
            : path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.union(CharacterSet(charactersIn: "?&=:"))) ?? path
        var string = base + (encodedPath.hasPrefix("/") ? "" : "/") + encodedPath
        if !pairs.isEmpty {
            string += string.contains("?") ? "&" : "?"
            string += pairs.map { encoded($0.0) + "=" + encoded($0.1) }.joined(separator: "&")
        }
        return URL(string: string)
    }

    func data(
        _ path: String,
        method: String = "GET",
        query: [(String, String)] = [],
        form: [(String, String)]? = nil,
        headers: [(String, String)] = []
    ) async throws -> (Data, HTTPURLResponse) {
        guard let url = Self.url(baseURL: baseURL, path: path, query: query) else { throw PlexError(statusCode: 400) }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in device.headers + headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        // Only send the token to the server it belongs to.
        if let credentials, url.host == baseURL.host {
            request.setValue(credentials.token, forHTTPHeaderField: "X-Plex-Token")
        }
        if let form {
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(form.map { Self.encoded($0.0) + "=" + Self.encoded($0.1) }.joined(separator: "&").utf8)
        }

        let (data, response) = try await Self.session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw PlexError(statusCode: 502) }
        guard (200 ..< 300).contains(response.statusCode) else { throw PlexError(statusCode: response.statusCode) }
        return (data, response)
    }

    /// Fetches a Plex reply and unwraps its `MediaContainer`, when it has one.
    func get(_ path: String, query: [(String, String)] = []) async throws -> PlexNode {
        try await json(path, query: query)
    }

    func json(
        _ path: String,
        method: String = "GET",
        query: [(String, String)] = [],
        form: [(String, String)]? = nil
    ) async throws -> PlexNode {
        // Plex warns that it will refuse lists requested without a size.
        let hasSize = query.contains { $0.0 == "X-Plex-Container-Size" }
        let headers = method == "GET" && !hasSize
            ? [("X-Plex-Container-Start", "0"), ("X-Plex-Container-Size", "10000")]
            : []
        let (data, _) = try await data(path, method: method, query: query, form: form, headers: headers)
        let node = try PlexNode(JSONSerialization.jsonObject(with: data))
        return node["MediaContainer"].value == nil ? node : node["MediaContainer"]
    }
}
