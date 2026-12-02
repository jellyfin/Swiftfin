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
@testable import Swiftfin
import Synchronization
import Testing

@MainActor
struct PlaybackReportingTests {

    @Test
    func `the macOS test host runs without the catalog window`() {
        #expect(ProcessInfo.processInfo.environment["SWIFTFIN_TEST_HOST"] == "1")
    }

    @Test
    func `reports start pause and stop in order`() async {
        let session = makeFixture("playing")
        let reporting = PlaybackReporting()
        var saved = false
        reporting.open(session) { saved = true }
        reporting.observe(position: 60, isPlaying: false, paused: false)
        reporting.observe(position: 61, isPlaying: true, paused: false)
        reporting.observe(position: 65, isPlaying: false, paused: true)
        await reporting.drain()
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
    func `coalesces queued progress and drops it when playback stops`() async {
        let session = makeFixture("coalescing")
        let reporting = PlaybackReporting()
        reporting.open(session) {}
        reporting.observe(position: 61, isPlaying: true, paused: false)
        reporting.observe(position: 62, isPlaying: false, paused: true)
        reporting.observe(position: 63, isPlaying: true, paused: false)
        reporting.observe(position: 64, isPlaying: false, paused: true)
        await reporting.drain()

        reporting.observe(position: 65, isPlaying: true, paused: false)
        reporting.finish(position: 66, failed: false)
        await reporting.drain()

        #expect(PlaybackFixture.paths(for: "coalescing") == [
            "POST /Sessions/Playing",
            "POST /Sessions/Playing/Progress",
            "POST /Sessions/Playing/Stopped",
        ])
    }

    @Test
    func `drain returns while a slow stop is still pending`() async {
        let session = makeFixture("slow-stop")
        let reporting = PlaybackReporting()
        var saved = false
        reporting.open(session) { saved = true }
        reporting.observe(position: 33, isPlaying: true, paused: false)
        reporting.finish(position: 34, failed: false)

        await reporting.drain(timeout: .milliseconds(50))
        #expect(!saved)
        await reporting.drain()
        #expect(saved)
    }

    @Test
    func `stopping cancels a progress request already in flight`() async throws {
        let host = "stalled-progress"
        let reporting = PlaybackReporting()
        var saved = false
        reporting.open(makeFixture(host)) { saved = true }
        reporting.observe(position: 33, isPlaying: true, paused: false)
        reporting.observe(position: 34, isPlaying: false, paused: true)

        let progress = "POST /Sessions/Playing/Progress"
        let deadline = ContinuousClock.now + .seconds(2)
        while !PlaybackFixture.paths(for: host).contains(progress), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(PlaybackFixture.paths(for: host).contains(progress))

        reporting.finish(position: 34, failed: false)
        await reporting.drain(timeout: .seconds(1))

        #expect(saved)
        #expect(PlaybackFixture.paths(for: host).last == "POST /Sessions/Playing/Stopped")
    }

    @Test
    func `a stalled start report cannot prevent the stop report`() async {
        let host = "stalled-start"
        let reporting = PlaybackReporting()
        var saved = false
        reporting.open(makeFixture(host)) { saved = true }
        reporting.observe(position: 33, isPlaying: true, paused: false)
        reporting.finish(position: 34, failed: false)

        await reporting.drain(timeout: .seconds(4))

        #expect(saved)
        #expect(PlaybackFixture.paths(for: host) == ["POST /Sessions/Playing", "POST /Sessions/Playing/Stopped"])
    }

    @Test
    func `selecting an external subtitle and retrying negotiate new playback sessions`() async throws {
        let connection = JellyfinConnection(client: makeClient("tracks"), username: "test", userID: "test")
        let item = CatalogItem(id: "item-test", name: "Test", kind: .movie)
        let direct = try await connection.playback(for: item, resume: false)
        let directTracks = try #require(direct.serverTracks)
        let directSession = try #require(direct.reportingSession)
        #expect(directSession.method == .directPlay)
        #expect(directTracks.audio.map(\.id) == [4, 5])
        #expect(directTracks.subtitles.map(\.id) == [3])

        let hls = try await directTracks.resolve(.init(audio: 5, subtitle: 3), 49)
        let hlsTracks = try #require(hls.serverTracks)
        let hlsSession = try #require(hls.reportingSession)
        #expect(hlsSession.method == .transcode)
        #expect(hlsSession.playSessionID != directSession.playSessionID)
        #expect(hls.startAt == 49)
        #expect(hlsTracks.selection.audio == 5)
        #expect(hlsTracks.selection.subtitle == 3)
        #expect(hlsTracks.subtitles.first { $0.id == 3 }?.deliveryMethod == .hls)

        let retry = try await hlsTracks.resolve(hlsTracks.selection, 55)
        let retrySession = try #require(retry.reportingSession)
        #expect(retrySession.playSessionID != hlsSession.playSessionID)
        #expect(retrySession.tracks.subtitle == 3)
        #expect(retry.startAt == 55)
    }

    @Test
    func `server search includes home videos`() async throws {
        let connection = JellyfinConnection(client: makeClient("search"), username: "test", userID: "test")
        let page = try await connection.page(for: CatalogQuery(search: "Home video"), offset: 0)
        #expect(page.items.map(\.id) == ["home-video"])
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
        JellyfinPlaybackSession(
            client: makeClient(hostname),
            itemID: "item-test",
            sourceID: "source-test",
            playSessionID: "play-test",
            method: .transcode,
            tracks: .init()
        )
    }

    private func makeClient(_ hostname: String) -> JellyfinClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlaybackFixture.self]
        return JellyfinClient(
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
        let requests = Self.log.withLock { log in
            log[host, default: []].append("\(method) \(target)")
            return log[host, default: []].count
        }
        if host == "tracks.invalid", url.path.hasSuffix("/PlaybackInfo") {
            let data = Data("""
            {
                "PlaySessionId": "play-\(requests)",
                "MediaSources": [{
                    "Id": "source-test",
                    "SupportsDirectPlay": true,
                    "TranscodingUrl": "/Videos/item-test/master.m3u8",
                    "MediaStreams": [
                        {"Type": "Subtitle", "Index": 2, "IsExternal": false},
                        {"Type": "Subtitle", "Index": 3, "IsExternal": true, "DeliveryMethod": "Hls"},
                        {"Type": "Audio", "Index": 4, "Language": "eng"},
                        {"Type": "Audio", "Index": 5, "Language": "fra"},
                        {"Type": "Audio", "Index": 6, "Language": "fra", "IsExternal": true}
                    ]
                }]
            }
            """.utf8)
            respond(to: url, statusCode: 200, data: data)
            return
        }
        if host == "search.invalid", url.path == "/Items" {
            let types = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.filter {
                $0.name.caseInsensitiveCompare("includeItemTypes") == .orderedSame
            }
            let includesVideo = types?.contains { $0.value?.split(separator: ",").contains("Video") == true } == true
            let items = includesVideo
                ? #"[{"Id":"home-video","Name":"Home video","Type":"Video","MediaType":"Video"}]"#
                : "[]"
            respond(to: url, statusCode: 200, data: Data(#"{"Items":\#(items)}"#.utf8))
            return
        }
        if host == "slow-stop.invalid", url.path == "/Sessions/Playing/Stopped" {
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(200)) {
                self.respond(to: url, statusCode: 204)
            }
            return
        }
        if host == "stalled-progress.invalid", url.path == "/Sessions/Playing/Progress" {
            return
        }
        if host == "stalled-start.invalid", url.path == "/Sessions/Playing" {
            return
        }
        let statusCode = host == "failed-stop.invalid" && url.path == "/Sessions/Playing/Stopped" ? 404 : 204
        respond(to: url, statusCode: statusCode)
    }

    private func respond(to url: URL, statusCode: Int, data: Data? = nil) {
        let response = HTTPURLResponse(url: url, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let data {
            client?.urlProtocol(self, didLoad: data)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
