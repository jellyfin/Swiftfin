//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Get
import JellyfinAPI
@testable import SwiftfinMacPrototype
import Synchronization
import Testing

@MainActor
struct PlaybackReportingTests {

    @Test
    func `reports start pause and stop in order`() async {
        let session = makeFixture("playing")
        let reporting = PlaybackReporting()
        var saved = false
        reporting.open(session) { saved = true }
        reporting.observe(position: 60, isPlaying: false, paused: false)
        reporting.observe(position: 61, isPlaying: true, paused: false)
        reporting.observe(position: 65, isPlaying: false, paused: true)
        reporting.finish(position: 65, failed: false)
        await reporting.drain()

        #expect(saved)
        #expect(session.progress(at: 65, paused: true).positionTicks == 650_000_000)
        #expect(PlaybackFixture.paths(for: "playing") == [
            "POST /Sessions/Playing",
            "POST /Sessions/Playing/Progress",
            "POST /Sessions/Playing/Stopped",
        ])
    }

    @Test
    func `closing before playback only releases its encoder`() async {
        let session = makeFixture("buffering")
        let reporting = PlaybackReporting()
        var saved = false
        reporting.open(session) { saved = true }
        reporting.observe(position: 60, isPlaying: false, paused: false)
        reporting.finish(position: 60, failed: false)
        await reporting.drain()

        #expect(!saved)
        #expect(PlaybackFixture.paths(for: "buffering") == [
            "DELETE /Videos/ActiveEncodings?deviceId=mac-test&playSessionId=play-test",
        ])
    }

    @Test
    func `rejected stop still releases its encoder`() async {
        let session = makeFixture("failed-stop")

        let saved = await session.finish(at: 60, reportedStart: true, failed: false)

        #expect(!saved)
        #expect(PlaybackFixture.paths(for: "failed-stop") == [
            "POST /Sessions/Playing/Stopped",
            "DELETE /Videos/ActiveEncodings?deviceId=mac-test&playSessionId=play-test",
        ])
    }

    @Test
    func `artwork retries transient failures only`() {
        #expect(Catalog.retryArtwork(after: URLError(.networkConnectionLost)))
        #expect(Catalog.retryArtwork(after: APIError.unacceptableStatusCode(503)))
        #expect(!Catalog.retryArtwork(after: APIError.unacceptableStatusCode(404)))
        #expect(!Catalog.retryArtwork(after: CancellationError()))
    }

    @Test
    func `demo favorites include an episode`() async throws {
        let catalog = Catalog()
        let episode = DemoCatalog.episodes[0]
        try await catalog.toggleFavorite(episode)
        let favorites = try await catalog.page(for: CatalogQuery(destination: .favorites))
        #expect(favorites.items.contains { $0.id == episode.id })
    }

    private func makeFixture(_ hostname: String) -> JellyfinPlaybackSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackFixture.self]
        let client = JellyfinClient(
            configuration: .init(
                url: URL(string: "https://\(hostname).invalid")!,
                accessToken: "fixture",
                client: "Swiftfin test",
                deviceName: "Mac",
                deviceID: "mac-test",
                version: "1"
            ),
            sessionConfiguration: configuration
        )
        return JellyfinPlaybackSession(
            client: client,
            itemID: "item-test",
            sourceID: "source-test",
            playSessionID: "play-test",
            method: .transcode,
            tracks: .init()
        )
    }
}

private final class PlaybackFixture: URLProtocol, @unchecked Sendable {

    private static let log = Mutex<[String: [String]]>([:])

    static func paths(for host: String) -> [String] {
        log.withLock { $0["\(host).invalid", default: []] }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url, let host = url.host, let method = request.httpMethod else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let target = url.query.map { "\(url.path)?\($0)" } ?? url.path
        Self.log.withLock { $0[host, default: []].append("\(method) \(target)") }
        let statusCode = host == "failed-stop.invalid" && url.path == "/Sessions/Playing/Stopped" ? 404 : 204
        let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
