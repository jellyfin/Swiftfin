//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
@testable import Swiftfin
import Testing

private final class StubMediaURLProtocol: URLProtocol, @unchecked Sendable {

    nonisolated(unsafe) static var payload = Data("fake-mp4-media-bytes-0123456789".utf8)

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "download-stub.local"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let data = Self.payload
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Length": "\(data.count)",
                "Content-Type": "video/mp4",
            ]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private final class MockDownloadSessionTransport: DownloadSessionTransport {

    var onProgress: (@MainActor @Sendable (String, Int64, Int64) -> Void)?
    var onFinished: (@MainActor @Sendable (String, URL, URLResponse?) -> Void)?
    var onFailed: (@MainActor @Sendable (String, Error, Data?) -> Void)?

    struct StartedDownload {

        let itemID: String
        let url: URL
        let allowCellular: Bool
        let stagingURL: URL
    }

    var started: [StartedDownload] = []
    var cancelledIDs: [String] = []
    var pausedIDs: [String] = []

    func startDownload(
        itemID: String,
        url: URL,
        allowCellular: Bool,
        resumeData: Data?,
        stagingURL: URL
    ) {
        started.append(
            StartedDownload(itemID: itemID, url: url, allowCellular: allowCellular, stagingURL: stagingURL)
        )
    }

    func pauseDownload(itemID: String) async -> Data? {
        pausedIDs.append(itemID)
        return Data("resume-token-\(itemID)".utf8)
    }

    func cancelDownload(itemID: String) {
        cancelledIDs.append(itemID)
    }

    func reattachPendingTasks() async -> [(itemID: String, bytesWritten: Int64, totalBytes: Int64)] {
        []
    }

    func handleBackgroundSessionEvents(identifier: String, completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

@MainActor
@Suite("DownloadManagerIntegration")
struct DownloadManagerIntegrationTests {

    private func makeTestEnvironment() -> (DownloadManager, MockDownloadSessionTransport, URL, UserSession) {
        let userID = "test-user-\(UUID().uuidString)"
        let tempDir = FileManager.default
            .temporaryDirectory
            .appendingPathComponent("swiftfin-dm-test-\(UUID().uuidString)", isDirectory: true)
        let layout = DownloadFileLayout(baseDirectory: tempDir)
        let transport = MockDownloadSessionTransport()
        let manager = DownloadManager(
            layout: layout,
            transport: transport,
            startNetworkMonitor: false,
            persistsToCoreStore: false
        )

        let server = ServerState(
            urls: [URL(string: "https://jellyfin.test")!],
            currentURL: URL(string: "https://jellyfin.test")!,
            name: "Test Server",
            id: "server-1",
            userIDs: [userID]
        )
        let user = UserState(id: userID, serverID: "server-1", username: "tester")
        user.accessToken = "test-token"
        let session = UserSession(server: server, user: user)
        manager.currentUserSession = session
        manager.loadState(for: userID)
        manager.updateEnvironmentSnapshot(.defaultOnlineWifi)

        return (manager, transport, tempDir, session)
    }

    @Test
    func `Wi-Fi-only policy suspends queued downloads on cellular and resumes on Wi-Fi`() throws {
        let (manager, _, tempDir, session) = makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let movie = BaseItemDto(
            id: "movie-wifi",
            mediaSources: [MediaSourceInfo(container: "mkv", id: "movie-wifi", size: 500_000)],
            mediaType: .video,
            name: "Blade Runner",
            type: .movie
        )

        // Start on cellular with default Wi-Fi-only policy.
        var cellularEnv = DownloadEnvironmentSnapshot.defaultOnlineWifi
        cellularEnv.networkStatus = .cellular
        cellularEnv.isExpensive = true
        manager.updateEnvironmentSnapshot(cellularEnv)

        try manager.enqueueSingleMediaItem(
            movie,
            parentIDs: [],
            options: .direct(),
            origin: .manual,
            userSession: session
        )
        manager.scheduleNextDownloads()

        #expect(manager.record(for: "movie-wifi")?.state == .waiting(.wifiRequired))
        #expect(manager.primaryWaitReason == .wifiRequired)

        // Allow cellular override once -> immediately starts.
        manager.allowCellularOnce(itemID: "movie-wifi")
        #expect(manager.record(for: "movie-wifi")?.state.isActiveTransfer == true)
    }

    @Test
    func `Storage verification flags deleted local files as missing when offline`() async throws {
        let (manager, _, tempDir, session) = makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let movie = BaseItemDto(id: "movie-verify", mediaType: .video, name: "Dune", type: .movie)
        try manager.enqueueSingleMediaItem(movie, parentIDs: [], options: .direct(), origin: .manual, userSession: session)

        // Simulate completed file on disk.
        let dirPath = manager.layout.relativeDirectoryPath(for: movie, userID: session.user.id)
        _ = try manager.layout.ensureDirectory(relativePath: dirPath)
        let filePath = manager.layout.relativeMediaFilePath(for: movie, directoryRelativePath: dirPath, fileExtension: "mkv")
        let fileURL = manager.layout.absoluteURL(forRelativePath: filePath)
        try Data(repeating: 0x01, count: 4096).write(to: fileURL)

        manager.recordsByID["movie-verify"]?.relativeMediaFilePath = filePath
        manager.handleTransferProgress(itemID: "movie-verify", bytesWritten: 4096, totalBytes: 4096)
        try manager.handleTransferFinished(
            itemID: "movie-verify",
            stagedURL: fileURL,
            response: HTTPURLResponse(
                url: #require(URL(string: "https://jellyfin.test")),
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )
        )

        // Wait briefly for companion asset completion task to finalize state.
        try await Task.sleep(for: .milliseconds(150))
        #expect(manager.isDownloaded(itemID: "movie-verify") == true)
        #expect(manager.localMediaURL(for: "movie-verify") == fileURL)

        // Switch offline and delete the backing file externally.
        manager.isOfflineMode = true
        try FileManager.default.removeItem(at: fileURL)

        let flagged = await manager.verifyAndRecoverStorage()
        #expect(flagged == 1)
        #expect(manager.record(for: "movie-verify")?.state == .missing)
        #expect(manager.localMediaURL(for: "movie-verify") == nil)
    }

    @Test
    func `Deleting an auto-downloaded item records its ID in rule excludedItemIDs`() throws {
        let (manager, _, tempDir, session) = makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let rule = AutoDownloadRule(
            sourceID: "requested-dir",
            sourceName: "Requested",
            sourceKind: .folder,
            retentionDays: 90
        )
        manager.addOrUpdateRule(rule, syncImmediately: false)

        let movie = BaseItemDto(id: "req-1", mediaType: .video, name: "Requested Movie", type: .movie)
        try manager.enqueueSingleMediaItem(
            movie,
            parentIDs: ["requested-dir"],
            options: .direct(),
            origin: .autoRule(rule.id),
            userSession: session
        )

        manager.delete(itemID: "req-1", excludeFromAutoRules: true)
        #expect(manager.record(for: "req-1") == nil)
        #expect(manager.rule(forSourceID: "requested-dir")?.excludedItemIDs.contains("req-1") == true)
    }

    @Test
    func `Offline playback stop updates local userData and enqueues progress mutation`() throws {
        let (manager, _, tempDir, session) = makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let movie = BaseItemDto(id: "offline-m1", mediaType: .video, name: "Interstellar", runTimeTicks: 10000, type: .movie)
        try manager.enqueueSingleMediaItem(movie, parentIDs: [], options: .direct(), origin: .manual, userSession: session)

        manager.isOfflineMode = true
        manager.recordLocalPlaybackStopped(itemID: "offline-m1", positionTicks: 9500, runtimeTicks: 10000)

        #expect(manager.record(for: "offline-m1")?.item.userData?.isPlayed == true)
        #expect(manager.record(for: "offline-m1")?.watchedAt != nil)
        #expect(manager.pendingOfflineProgressCount == 1)
    }

    @Test
    func `Concurrency limit caps simultaneous active transfers and 90-day purge removes expired disk files`() throws {
        let (manager, _, tempDir, session) = makeTestEnvironment()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // Queue 3 items with default max concurrency of 2 -> only 2 become active, 3rd stays queued.
        for idx in 1 ... 3 {
            let movie = BaseItemDto(id: "conc-\(idx)", mediaType: .video, name: "Movie \(idx)", type: .movie)
            try manager.enqueueSingleMediaItem(movie, parentIDs: [], options: .direct(), origin: .manual, userSession: session)
        }
        manager.scheduleNextDownloads()
        #expect(manager.activeTransferCount == 2)
        #expect(manager.record(for: "conc-3")?.state == .queued)

        // Seed an expired 95-day-old auto-downloaded item and a pinned expired item on disk.
        let now = Date()
        let oldDate = try #require(Calendar.current.date(byAdding: .day, value: -95, to: now))
        let rule = AutoDownloadRule(sourceID: "requested", sourceName: "Requested", sourceKind: .folder, retentionDays: 90)
        manager.addOrUpdateRule(rule, syncImmediately: false)

        for (id, pinned) in [("expired-1", false), ("pinned-1", true)] {
            let item = BaseItemDto(id: id, mediaType: .video, name: id, type: .movie)
            let dir = manager.layout.relativeDirectoryPath(for: item, userID: session.user.id)
            _ = try manager.layout.ensureDirectory(relativePath: dir)
            let filePath = manager.layout.relativeMediaFilePath(for: item, directoryRelativePath: dir, fileExtension: "mp4")
            try Data(repeating: 0x22, count: 2048).write(to: manager.layout.absoluteURL(forRelativePath: filePath))

            manager.recordsByID[id] = DownloadRecord(
                id: id,
                userID: session.user.id,
                serverID: session.server.id,
                item: item,
                kind: .media,
                state: .completed(completedAt: oldDate),
                origin: .autoRule(rule.id),
                isPinned: pinned,
                relativeDirectoryPath: dir,
                relativeMediaFilePath: filePath,
                actualFileSize: 2048,
                createdAt: oldDate,
                completedAt: oldDate
            )
        }

        let decisions = manager.runRetentionPurge(now: now)
        #expect(decisions.map(\.recordID).contains("expired-1"))
        #expect(manager.record(for: "expired-1") == nil)
        #expect(manager.record(for: "pinned-1") != nil)
        #expect(manager.localMediaURL(for: "pinned-1") != nil)
    }

    @Test
    func `BackgroundDownloadSession real URLSession transfer and offline MediaPlayerItem resolution`() async throws {
        let tempDir = FileManager.default
            .temporaryDirectory
            .appendingPathComponent("swiftfin-e2e-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.protocolClasses = [StubMediaURLProtocol.self]
        let transport = BackgroundDownloadSession(customSessionConfiguration: sessionConfig)
        let layout = DownloadFileLayout(baseDirectory: tempDir)
        let manager = DownloadManager(
            layout: layout,
            transport: transport,
            startNetworkMonitor: false,
            persistsToCoreStore: false
        )

        let userID = "e2e-user-\(UUID().uuidString)"
        let serverURL = try #require(URL(string: "http://download-stub.local"))
        let server = ServerState(urls: [serverURL], currentURL: serverURL, name: "Local Stub", id: "srv-e2e", userIDs: [userID])
        let user = UserState(id: userID, serverID: "srv-e2e", username: "e2e")
        user.accessToken = "e2e-token"
        let session = UserSession(server: server, user: user)
        manager.currentUserSession = session
        manager.loadState(for: userID)
        manager.updateEnvironmentSnapshot(.defaultOnlineWifi)

        let subtitleStream = MediaStream(
            codec: "srt",
            displayTitle: "English",
            index: 2,
            isExternal: true,
            isTextSubtitleStream: true,
            language: "eng",
            type: .subtitle
        )
        let audioStream = MediaStream(codec: "aac", index: 1, language: "eng", type: .audio)
        let videoStream = MediaStream(codec: "h264", index: 0, type: .video)
        let source = MediaSourceInfo(
            container: "mp4",
            id: "movie-e2e",
            mediaStreams: [videoStream, audioStream, subtitleStream],
            path: "/movies/Demo.mp4",
            size: StubMediaURLProtocol.payload.count
        )
        let movie = BaseItemDto(
            id: "movie-e2e",
            mediaSources: [source],
            mediaType: .video,
            name: "Demo Movie",
            runTimeTicks: 600_000_000,
            type: .movie
        )

        var options = DownloadOptions.direct(includeSubtitles: false)
        options.includeTrickplay = false
        try manager.enqueueSingleMediaItem(movie, parentIDs: [], options: options, origin: .manual, userSession: session)
        manager.scheduleNextDownloads()

        // Wait for real URLSessionDownloadDelegate transfer & finalization.
        for _ in 0 ..< 50 {
            if manager.isDownloaded(itemID: "movie-e2e") {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }

        #expect(manager.isDownloaded(itemID: "movie-e2e") == true)
        let localFileURL = try #require(manager.localMediaURL(for: "movie-e2e"))
        let downloadedBytes = try Data(contentsOf: localFileURL)
        #expect(downloadedBytes == StubMediaURLProtocol.payload)

        // Attach a local sidecar subtitle file and verify offline MediaPlayerItem resolution rewrites it to file://.
        let dirPath = try #require(manager.record(for: "movie-e2e")?.relativeDirectoryPath)
        let subRelPath = layout.relativeSubtitleFilePath(
            directoryRelativePath: dirPath,
            streamIndex: 2,
            language: "eng",
            fileExtension: "srt"
        )
        let subURL = layout.absoluteURL(forRelativePath: subRelPath)
        try FileManager.default.createDirectory(at: subURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("1\n00:00:00,000 --> 00:00:02,000\nHello offline!\n".utf8).write(to: subURL)
        manager.recordsByID["movie-e2e"]?.downloadedSubtitles = [
            DownloadedSubtitle(
                streamIndex: 2,
                language: "eng",
                displayTitle: "English",
                codec: "srt",
                isForced: false,
                isDefault: true,
                relativePath: subRelPath
            ),
        ]

        manager.isOfflineMode = true
        let intent = try #require(movie.getPlaybackIntent(userSession: session))
        let playerItem = try #require(
            manager.resolveOfflineMediaPlayerItem(
                intent: intent,
                profile: .local(.mpv),
                userSession: session
            )
        )

        #expect(playerItem.url == localFileURL)
        let resolvedSub = try #require(playerItem.subtitleStreams.first(where: { $0.index == 2 }))
        #expect(resolvedSub.deliveryMethod == .external)
        #expect(resolvedSub.url(with: session.client) == subURL)
    }
}
