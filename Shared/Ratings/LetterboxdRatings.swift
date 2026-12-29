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

struct LetterboxdRating: Codable, Equatable, Sendable {

    /// The average out of 5 stars.
    let stars: Double
}

/// Looks up Letterboxd averages through MDBList. Letterboxd's own API isn't open to personal projects.
///
/// Everyone uses their own free MDBList key, as MDBList requires. Don't put a shared key in the app.
/// See https://docs.mdblist.com/docs/api_usage
struct MDBList {

    enum LookupError: Error, Equatable {
        case invalidKey
        case limitReached(retryAfter: TimeInterval)
        case failed(statusCode: Int)
    }

    static let defaultURL = URL(string: "https://api.mdblist.com")!

    let key: String
    var baseURL = MDBList.defaultURL

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        return URLSession(configuration: configuration)
    }()

    private func data(_ path: String) async throws -> Data {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw LookupError.failed(statusCode: 400)
        }
        components.queryItems = [URLQueryItem(name: "apikey", value: key)]
        guard let url = components.url else { throw LookupError.failed(statusCode: 400) }

        let (data, response) = try await Self.session.data(from: url)
        let http = response as? HTTPURLResponse

        switch http?.statusCode ?? 0 {
        case 200 ..< 300:
            return data
        case 401, 403:
            throw LookupError.invalidKey
        case 429:
            let retryAfter = http?.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw LookupError.limitReached(retryAfter: retryAfter ?? 3600)
        case let statusCode:
            throw LookupError.failed(statusCode: statusCode)
        }
    }

    /// Checks that MDBList accepts the key.
    func validate() async throws {
        _ = try await data("user")
    }

    /// - Parameter path: From `path(providerIDs:)`.
    /// - Returns: `nil` when the movie has no Letterboxd rating.
    func letterboxdRating(path: String) async throws -> LetterboxdRating? {
        do {
            return try await Self.letterboxdRating(from: data(path))
        } catch LookupError.failed(statusCode: 404) {
            return nil
        }
    }

    /// Where MDBList keeps a movie, from its TMDb or IMDb ID.
    static func path(providerIDs: [String: String]?) -> String? {
        let ids = (providerIDs ?? [:]).reduce(into: [String: String]()) { $0[$1.key.lowercased()] = $1.value }

        if let tmdb = ids["tmdb"], Int(tmdb) != nil {
            return "tmdb/movie/\(tmdb)"
        }
        if let imdb = ids["imdb"], imdb.hasPrefix("tt"), Int(imdb.dropFirst(2)) != nil {
            return "imdb/movie/\(imdb)"
        }
        return nil
    }

    static func letterboxdRating(from data: Data) throws -> LetterboxdRating? {
        struct Reply: Decodable {
            struct Rating: Decodable {
                let source: String?
                let value: Double?
            }

            let ratings: [Rating]?
        }

        let ratings = try JSONDecoder().decode(Reply.self, from: data).ratings
        guard let value = ratings?.first(where: { $0.source == "letterboxd" })?.value, value > 0, value <= 10 else { return nil }

        // Some of MDBList's replies give this out of 10.
        return LetterboxdRating(stars: value > 5 ? value / 2 : value)
    }
}

/// Keeps ratings for a week, the longest MDBList allows, to stay well inside the daily limit.
actor LetterboxdRatings {

    static let shared = LetterboxdRatings()

    private struct Entry: Codable {
        let rating: LetterboxdRating?
        let date: Date
    }

    private static let lifetime: TimeInterval = 7 * 24 * 60 * 60

    private let baseURL: URL
    private let file: URL?
    private var entries: [String: Entry]
    private var lookups: [String: Task<LetterboxdRating?, Error>] = [:]
    private var pausedUntil = Date.distantPast
    private var refusedKey: String?

    init(
        baseURL: URL = MDBList.defaultURL,
        file: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("letterboxd-ratings.json")
    ) {
        self.baseURL = baseURL
        self.file = file
        let saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) }
        self.entries = (saved ?? [:]).filter { Date().timeIntervalSince($0.value.date) < Self.lifetime }
    }

    /// The rating of a movie, or `nil` when it has none or can't be looked up now.
    func rating(providerIDs: [String: String]?, key: String) async -> LetterboxdRating? {
        guard !key.isEmpty, let path = MDBList.path(providerIDs: providerIDs) else { return nil }

        if let entry = entries[path], Date().timeIntervalSince(entry.date) < Self.lifetime {
            return entry.rating
        }
        if let lookup = lookups[path] {
            return try? await lookup.value
        }
        guard key != refusedKey, Date() >= pausedUntil else { return nil }

        let client = MDBList(key: key, baseURL: baseURL)
        let lookup = Task { try await client.letterboxdRating(path: path) }
        lookups[path] = lookup
        defer { lookups[path] = nil }

        do {
            let rating = try await lookup.value
            entries[path] = Entry(rating: rating, date: Date())
            save()
            return rating
        } catch MDBList.LookupError.invalidKey {
            refusedKey = key
        } catch let MDBList.LookupError.limitReached(retryAfter) {
            pausedUntil = Date(timeIntervalSinceNow: retryAfter)
        } catch {}
        return nil
    }

    private func save() {
        guard let file, let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
