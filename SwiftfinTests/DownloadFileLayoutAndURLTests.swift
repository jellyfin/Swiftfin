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

@Suite("DownloadFileLayoutAndURLBuilder")
struct DownloadFileLayoutAndURLTests {

    @Test
    func `Filename sanitization removes forbidden characters and collapses whitespace`() {
        #expect("Spider-Man: No Way Home / 4K?".sanitizedForFilename() == "Spider-Man No Way Home 4K")
        #expect("   ...   ".sanitizedForFilename(fallback: "Fallback") == "Fallback")
        let longName = String(repeating: "a", count: 120)
        #expect(longName.sanitizedForFilename(maxLength: 50).count == 50)
    }

    @Test
    func `Human-readable directory layout handles movies, episodes, and empty parent pruning`() throws {
        let tempRoot = FileManager.default
            .temporaryDirectory
            .appendingPathComponent("swiftfin-layout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let layout = DownloadFileLayout(baseDirectory: tempRoot)

        let movie = BaseItemDto(
            id: "12345678-abcd",
            name: "The Matrix",
            productionYear: 1999,
            type: .movie
        )
        let movieDir = layout.relativeDirectoryPath(for: movie, userID: "user-abc")
        #expect(movieDir == "Downloads/user-abc/Movies/The Matrix (1999) [12345678]")

        let episode = BaseItemDto(
            id: "ep998877-0001",
            indexNumber: 1,
            name: "Pilot",
            parentIndexNumber: 1,
            seriesName: "Breaking Bad",
            type: .episode
        )
        let episodeDir = layout.relativeDirectoryPath(for: episode, userID: "user-abc")
        #expect(episodeDir == "Downloads/user-abc/Series/Breaking Bad/Season 01/S01E01 - Pilot [ep998877]")

        let createdDir = try layout.ensureDirectory(relativePath: episodeDir)
        let values = try layout.downloadsRootURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)

        let mediaRelPath = layout.relativeMediaFilePath(for: episode, directoryRelativePath: episodeDir, fileExtension: "mkv")
        let mediaURL = layout.absoluteURL(forRelativePath: mediaRelPath)
        try Data(repeating: 0xAB, count: 2048).write(to: mediaURL)

        #expect(layout.fileExistsAndNonEmpty(relativePath: mediaRelPath) == true)
        #expect(layout.fileSize(relativePath: mediaRelPath) == 2048)
        #expect(layout.directorySize(relativePath: episodeDir) == 2048)

        layout.removeDirectoryAndPruneEmptyParents(relativePath: episodeDir, userID: "user-abc")
        #expect(!FileManager.default.fileExists(atPath: createdDir.path))
        // Empty Series/Breaking Bad/Season 01 and Series/Breaking Bad should be pruned, leaving Downloads/user-abc intact.
        let seasonURL = createdDir.deletingLastPathComponent()
        #expect(!FileManager.default.fileExists(atPath: seasonURL.path))
        #expect(FileManager.default.fileExists(atPath: layout.absoluteURL(forRelativePath: "Downloads/user-abc").path))
    }

    @Test
    func `DownloadProfileBuilder outputs progressive non-HLS MP4 profile with resolution and bitrate caps`() {
        let options = DownloadOptions.transcoded(quality: .medium720p)
        let profile = DownloadProfileBuilder.buildDeviceProfile(for: options)

        #expect(profile.maxStreamingBitrate == 4_000_000)
        #expect(profile.directPlayProfiles?.isEmpty == true)
        #expect(profile.transcodingProfiles?.allSatisfy { $0.protocol != .hls } == true)
        #expect(profile.transcodingProfiles?.contains(where: { $0.container == "mp4" && $0.videoCodec == "h264" }) == true)
        #expect(profile.subtitleProfiles?.contains(where: { $0.format == "subrip" && $0.method == .external }) == true)
    }

    @Test
    func `DownloadURLBuilder resolves direct, multi-version static stream, and transcoded transfers`() throws {
        let client = try JellyfinClient(
            configuration: .swiftfinConfiguration(
                url: #require(URL(string: "https://jellyfin.example.com")),
                accessToken: "secret-token"
            )
        )

        let defaultSource = MediaSourceInfo(container: "matroska,webm", id: "item-1", path: "/movies/Dune.mkv", size: 5_000_000_000)
        let direct = DownloadURLBuilder.directDownloadURL(
            itemID: "item-1",
            mediaSource: defaultSource,
            mediaType: .video,
            client: client
        )
        #expect(direct != nil)
        #expect(direct?.isTranscoded == false)
        #expect(direct?.fileExtension == "mkv")
        #expect(direct?.url.absoluteString.contains("/Items/item-1/Download") == true)

        let altSource = MediaSourceInfo(container: "mp4", id: "alt-source-2", path: "/movies/Dune-1080p.mp4", size: 2_000_000_000)
        let multiVersion = DownloadURLBuilder.directDownloadURL(
            itemID: "item-1",
            mediaSource: altSource,
            mediaType: .video,
            client: client
        )
        #expect(multiVersion?.url.absoluteString.contains("/Videos/item-1/stream") == true)
        #expect(multiVersion?.url.absoluteString.contains("mediaSourceId=alt-source-2") == true)
        #expect(multiVersion?.fileExtension == "mp4")

        var transcodedSource = MediaSourceInfo(id: "src-1", runTimeTicks: 36_000_000_000, size: 10_000_000_000)
        transcodedSource.transcodingContainer = "mp4"
        transcodedSource.transcodingURL = "/Videos/item-1/stream.mp4?TranscodeReasons=ContainerBitrateExceedsLimit"
        let playbackInfo = PlaybackInfoResponse(mediaSources: [transcodedSource], playSessionID: "play-sess-42")
        let item = BaseItemDto(id: "item-1", mediaType: .video, name: "Dune", runTimeTicks: 36_000_000_000, type: .movie)

        let transcoded = DownloadURLBuilder.transcodedTransfer(
            from: playbackInfo,
            item: item,
            options: .transcoded(quality: .medium720p),
            client: client
        )
        #expect(transcoded?.isTranscoded == true)
        #expect(transcoded?.playSessionID == "play-sess-42")
        #expect(transcoded?.fileExtension == "mp4")
        #expect(transcoded?.url.absoluteString.contains("TranscodeReasons") == true)
        #expect((transcoded?.expectedSize ?? 0) > 0)
    }
}
