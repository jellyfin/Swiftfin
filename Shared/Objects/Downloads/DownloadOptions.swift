//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import Foundation
import SwiftUI
import JellyfinAPI

enum DownloadQuality: String, CaseIterable, Codable, Displayable, Hashable, Identifiable, Sendable, Storable {

    case original
    case high1080p
    case medium720p
    case low480p
    case saver360p

    var id: String {
        rawValue
    }

    var displayTitle: String {
        switch self {
        case .original:
            L10n.original
        case .high1080p:
            L10n.downloadQualityHigh
        case .medium720p:
            L10n.downloadQualityMedium
        case .low480p:
            L10n.downloadQualityLow
        case .saver360p:
            L10n.downloadQualitySaver
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }

    var isTranscoded: Bool {
        self != .original
    }

    /// Maximum streaming bitrate in bits/sec for server-side transcoded downloads.
    var maxBitrate: Int? {
        switch self {
        case .original:
            nil
        case .high1080p:
            10_000_000
        case .medium720p:
            4_000_000
        case .low480p:
            1_500_000
        case .saver360p:
            720_000
        }
    }

    var maxVideoHeight: Int? {
        switch self {
        case .original:
            nil
        case .high1080p:
            1080
        case .medium720p:
            720
        case .low480p:
            480
        case .saver360p:
            360
        }
    }

    var maxVideoWidth: Int? {
        switch self {
        case .original:
            nil
        case .high1080p:
            1920
        case .medium720p:
            1280
        case .low480p:
            854
        case .saver360p:
            640
        }
    }

    /// Estimates transcoded file size in bytes with a 10% container overhead margin.
    func estimatedBytes(forRunTimeTicks ticks: Int?, originalSize: Int64?) -> Int64? {
        guard let maxBitrate, let ticks, ticks > 0 else {
            return originalSize
        }

        let seconds = Double(ticks) / 10_000_000.0
        let rawBytes = (Double(maxBitrate) / 8.0) * seconds * 1.10
        let estimated = Int64(rawBytes)

        if let originalSize, originalSize > 0 {
            return min(estimated, originalSize)
        }

        return estimated
    }
}

struct DownloadOptions: Codable, Hashable, Sendable, Storable {

    var quality: DownloadQuality
    var mediaSourceID: String?
    var audioStreamIndex: Int?
    var subtitleStreamIndex: Int?
    var includeSubtitles: Bool
    var includeTrickplay: Bool
    var includeChapters: Bool
    var allowCellularOverride: Bool

    init(
        quality: DownloadQuality = .original,
        mediaSourceID: String? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        includeSubtitles: Bool = true,
        includeTrickplay: Bool = false,
        includeChapters: Bool = false,
        allowCellularOverride: Bool = false
    ) {
        self.quality = quality
        self.mediaSourceID = mediaSourceID
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
        self.includeSubtitles = includeSubtitles
        self.includeTrickplay = includeTrickplay
        self.includeChapters = includeChapters
        self.allowCellularOverride = allowCellularOverride
    }

    /// Direct download initializer (no transcoding).
    static func direct(
        mediaSourceID: String? = nil,
        includeSubtitles: Bool = true,
        includeTrickplay: Bool = false,
        includeChapters: Bool = false,
        allowCellularOverride: Bool = false
    ) -> DownloadOptions {
        DownloadOptions(
            quality: .original,
            mediaSourceID: mediaSourceID,
            includeSubtitles: includeSubtitles,
            includeTrickplay: includeTrickplay,
            includeChapters: includeChapters,
            allowCellularOverride: allowCellularOverride
        )
    }

    /// Transcoded download initializer with quality, stream indices, and companion asset options.
    static func transcoded(
        quality: DownloadQuality,
        mediaSourceID: String? = nil,
        audioStreamIndex: Int? = nil,
        subtitleStreamIndex: Int? = nil,
        includeSubtitles: Bool = true,
        includeTrickplay: Bool = false,
        includeChapters: Bool = false,
        allowCellularOverride: Bool = false
    ) -> DownloadOptions {
        DownloadOptions(
            quality: quality,
            mediaSourceID: mediaSourceID,
            audioStreamIndex: audioStreamIndex,
            subtitleStreamIndex: subtitleStreamIndex,
            includeSubtitles: includeSubtitles,
            includeTrickplay: includeTrickplay,
            includeChapters: includeChapters,
            allowCellularOverride: allowCellularOverride
        )
    }
}

/// Builds non-HLS progressive DeviceProfiles suitable for offline file downloads
/// playable in both MPVMediaPlayer and AVMediaPlayer.
enum DownloadProfileBuilder {

    static func buildDeviceProfile(for options: DownloadOptions) -> DeviceProfile {
        let bitrate = options.quality.maxBitrate ?? 10_000_000
        let maxWidth = options.quality.maxVideoWidth ?? 1920
        let maxHeight = options.quality.maxVideoHeight ?? 1080

        var profile = DeviceProfile()
        profile.name = "Swiftfin Download Profile (\(options.quality.rawValue))"
        profile.maxStreamingBitrate = bitrate
        profile.maxStaticBitrate = bitrate

        // Force server transcoding to progressive MP4 when a transcoded quality is requested.
        profile.directPlayProfiles = []
        profile.transcodingProfiles = [
            TranscodingProfile(
                protocol: .http,
                audioCodec: "aac",
                container: "mp4",
                context: .streaming,
                maxAudioChannels: "2",
                type: .video,
                videoCodec: "h264"
            ),
            TranscodingProfile(
                protocol: .http,
                audioCodec: "aac",
                container: "mp4",
                context: .streaming,
                maxAudioChannels: "2",
                type: .audio
            ),
        ]

        // Keep text subtitles as external sidecars so they can be downloaded alongside the video.
        profile.subtitleProfiles = SubtitleProfile.build(method: .external) {
            SubtitleFormat.subrip
            SubtitleFormat.vtt
            SubtitleFormat.ass
            SubtitleFormat.ssa
        } + SubtitleProfile.build(method: .encode) {
            SubtitleFormat.pgssub
            SubtitleFormat.dvdsub
        }

        profile.codecProfiles = [
            CodecProfile(type: .video) {
                ProfileCondition(
                    condition: .lessThanEqual,
                    isRequired: true,
                    property: .width,
                    value: String(maxWidth)
                )
                ProfileCondition(
                    condition: .lessThanEqual,
                    isRequired: true,
                    property: .height,
                    value: String(maxHeight)
                )
                ProfileCondition(
                    condition: .lessThanEqual,
                    isRequired: true,
                    property: .videoBitrate,
                    value: String(bitrate)
                )
            },
        ]

        return profile
    }
}

struct ResolvedDownloadTransfer: Equatable, Sendable {

    let url: URL
    let fileExtension: String
    let isTranscoded: Bool
    let playSessionID: String?
    let mediaSourceID: String?
    let expectedSize: Int64?
}

/// Pure helpers for building direct and transcoded download requests.
enum DownloadURLBuilder {

    static func directDownloadURL(
        itemID: String,
        mediaSource: MediaSourceInfo?,
        mediaType: MediaType?,
        client: JellyfinClient
    ) -> ResolvedDownloadTransfer? {
        let inferredExtension = fileExtension(
            fromContainer: mediaSource?.container,
            path: mediaSource?.path,
            defaultExtension: mediaType == .audio ? "m4a" : "mkv"
        )

        // When a specific MediaSource is chosen (e.g., multi-version movies), use static video/audio stream
        // so Jellyfin serves the exact requested MediaSourceID rather than only the default file.
        if let mediaSourceID = mediaSource?.id, mediaSourceID != itemID {
            if mediaType == .audio {
                let params = Paths.GetAudioStreamParameters(
                    isStatic: true,
                    tag: mediaSource?.eTag,
                    mediaSourceID: mediaSourceID
                )
                let request = Paths.getAudioStream(itemID: itemID, parameters: params)
                if let url = client.url(with: request, queryAPIKey: true) {
                    return ResolvedDownloadTransfer(
                        url: url,
                        fileExtension: inferredExtension,
                        isTranscoded: false,
                        playSessionID: nil,
                        mediaSourceID: mediaSourceID,
                        expectedSize: mediaSource?.size.map(Int64.init)
                    )
                }
            } else {
                let params = Paths.GetVideoStreamParameters(
                    isStatic: true,
                    tag: mediaSource?.eTag,
                    mediaSourceID: mediaSourceID
                )
                let request = Paths.getVideoStream(itemID: itemID, parameters: params)
                if let url = client.url(with: request, queryAPIKey: true) {
                    return ResolvedDownloadTransfer(
                        url: url,
                        fileExtension: inferredExtension,
                        isTranscoded: false,
                        playSessionID: nil,
                        mediaSourceID: mediaSourceID,
                        expectedSize: mediaSource?.size.map(Int64.init)
                    )
                }
            }
        }

        let request = Paths.getDownload(itemID: itemID)
        guard let url = client.url(with: request, queryAPIKey: true) else { return nil }

        return ResolvedDownloadTransfer(
            url: url,
            fileExtension: inferredExtension,
            isTranscoded: false,
            playSessionID: nil,
            mediaSourceID: mediaSource?.id,
            expectedSize: mediaSource?.size.map(Int64.init)
        )
    }

    static func transcodedTransfer(
        from playbackInfo: PlaybackInfoResponse,
        item: BaseItemDto,
        options: DownloadOptions,
        client: JellyfinClient
    ) -> ResolvedDownloadTransfer? {
        guard let mediaSources = playbackInfo.mediaSources, !mediaSources.isEmpty else {
            return nil
        }

        let selectedSource: MediaSourceInfo = if let preferredID = options.mediaSourceID,
                                                 let match = mediaSources.first(where: { $0.id == preferredID }) {
            match
        } else {
            mediaSources[0]
        }

        if let transcodingPath = selectedSource.transcodingURL,
           let url = client.url(path: transcodingPath) {
            let ext = fileExtension(
                fromContainer: selectedSource.transcodingContainer,
                path: nil,
                defaultExtension: "mp4"
            )
            let estimated = options.quality.estimatedBytes(
                forRunTimeTicks: selectedSource.runTimeTicks ?? item.runTimeTicks,
                originalSize: selectedSource.size.map(Int64.init)
            )
            return ResolvedDownloadTransfer(
                url: url,
                fileExtension: ext,
                isTranscoded: true,
                playSessionID: playbackInfo.playSessionID,
                mediaSourceID: selectedSource.id,
                expectedSize: estimated
            )
        }

        // Fallback to direct download if server decided direct stream is already below bitrate cap.
        guard let itemID = item.id else { return nil }

        return directDownloadURL(
            itemID: itemID,
            mediaSource: selectedSource,
            mediaType: item.mediaType,
            client: client
        )
    }

    static func fileExtension(
        fromContainer container: String?,
        path: String?,
        defaultExtension: String
    ) -> String {
        if let path, !path.isEmpty {
            let pathExt = (path as NSString).pathExtension.lowercased()
            if !pathExt.isEmpty, pathExt.count <= 6 {
                return pathExt
            }
        }

        if let container, !container.isEmpty {
            let first = container
                .split(separator: ",")
                .first
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? ""
            if !first.isEmpty {
                return first == "matroska" ? "mkv" : first
            }
        }

        return defaultExtension
    }
}
