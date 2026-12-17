//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import JellyfinAPI
import SwiftUI

@MainActor
@Observable
final class MediaPlayerItem {

    enum Alert: Displayable {

        case discSource

        var displayTitle: String {
            switch self {
            case .discSource:
                L10n.unsupportedPlayback
            }
        }
    }

    typealias ThumbnailProvider = () async -> UIImage?

    let audioStreams: [MediaStream]
    let subtitleStreams: [MediaStream]
    let videoStreams: [MediaStream]

    let chapters: [ChapterInfo.FullInfo]
    let deviceProfile: DeviceProfile
    private(set) var indexMap: MediaTrackIndexMap

    weak var mediaSession: MediaSession? {
        didSet {
            if mediaSession == nil {
                mediaPreferences = nil
                replaySubtitles = nil
                temporarySubtitleTracks = nil
                segments = nil
                temporaryFiles.remove()
            } else if oldValue == nil, let previewImageProvider {
                temporaryFiles.download(for: previewImageProvider)
            }
        }
    }

    let mediaSource: MediaSourceInfo
    let playSessionID: String
    private let runtimeTicks: Int?

    var configuration: MediaPlaybackConfiguration
    let didSkipMediaSegment = PassthroughSubject<MediaSegmentType, Never>()
    let overlayActions: VideoPlayerOverlayActionStore

    @ObservationIgnored
    private var segments: MediaSegmentObserver?
    @ObservationIgnored
    private(set) var mediaPreferences: MediaPlayerItemPreferences?
    @ObservationIgnored
    private(set) var replaySubtitles: MediaPlayerItemReplaySubtitles?

    private let sharedItem: ItemEntry

    /// Replay captions never change the persistent selection or Jellyfin reports.
    private(set) var temporarySubtitleTracks: SubtitleTrackSelection?

    let previewImageProvider: PreviewImageProvider?
    let temporaryFiles: PlaybackTemporaryFiles
    let thumbnailProvider: ThumbnailProvider?
    let url: URL

    var alerts: [Alert] {
        var alerts: [Alert] = []

        if (mediaSource.videoType ?? baseItem.videoType)?.isDisc == true {
            alerts.append(.discSource)
        }

        return alerts
    }

    var effectiveSubtitleStreamIndex: Int {
        temporarySubtitleTracks?.primary ?? selectedSubtitleStreamIndex ?? -1
    }

    var effectiveSecondarySubtitleStreamIndex: Int {
        temporarySubtitleTracks?.secondary ?? selectedSecondarySubtitleStreamIndex ?? -1
    }

    func setTemporarySubtitleTracks(_ tracks: SubtitleTrackSelection?, apply: Bool = true) {
        temporarySubtitleTracks = tracks

        if apply {
            applySelectedSubtitleTracks()
        }
    }

    private func applySelectedSubtitleTracks() {
        switchTrack(type: .subtitle, index: effectiveSubtitleStreamIndex)

        (mediaSession?.player as? MediaPlayerSecondarySubtitleProviding)?.setSecondarySubtitle(
            indexMap.playerIndex(for: effectiveSecondarySubtitleStreamIndex).flatMap { $0 >= 0 ? $0 : nil }
        )
        requestSubtitlePreparation(effectiveSecondarySubtitleStreamIndex)
    }

    /// Secondary subtitles must play locally without changing the server's burn-in selection.
    var secondarySubtitleStreams: [MediaStream] {
        subtitleStreams.filter {
            guard let index = $0.index,
                  index >= 0,
                  index != selectedSubtitleStreamIndex,
                  $0.deliveryMethod != .encode else { return false }

            return !isRebuildRequired(type: .subtitle, from: -1, to: index)
        }
    }

    /// Applies local playback overrides to the latest shared metadata
    var baseItem: BaseItemDto {
        var value = sharedItem.snapshot
        value.runTimeTicks = runtimeTicks ?? value.runTimeTicks

        if let startPositionTicks = configuration.startSeconds?.ticks {
            var data = value.userData ?? UserItemDataDto(key: value.id ?? "")
            data.playbackPositionTicks = startPositionTicks
            value.userData = data
        }

        return value
    }

    init(
        baseItem: BaseItemDto,
        mediaSource: MediaSourceInfo,
        playSessionID: String,
        url: URL,
        configuration: MediaPlaybackConfiguration,
        deviceProfile: DeviceProfile,
        chapters: [ChapterInfo.FullInfo],
        temporaryFiles: PlaybackTemporaryFiles,
        previewImageProvider: PreviewImageProvider?,
        thumbnailProvider: ThumbnailProvider? = nil
    ) {
        guard let audioStreamIndex = configuration.audioStreamIndex,
              configuration.subtitleStreamIndex != nil,
              configuration.secondarySubtitleStreamIndex != nil,
              configuration.startSeconds != nil,
              configuration.automaticTrackDefaults != nil
        else { preconditionFailure("MediaPlayerItem requires a resolved playback configuration") }

        self.sharedItem = SharedBaseItem(wrappedValue: baseItem).entry
        self.configuration = configuration
        self.overlayActions = VideoPlayerOverlayActionStore(itemID: baseItem.id, resuming: configuration.segmentHistory)
        self.runtimeTicks = mediaSource.runTimeTicks ?? baseItem.runTimeTicks
        self.mediaSource = mediaSource
        self.playSessionID = playSessionID
        self.deviceProfile = deviceProfile
        self.chapters = chapters
        self.temporaryFiles = temporaryFiles
        self.previewImageProvider = previewImageProvider
        self.thumbnailProvider = thumbnailProvider
        self.url = url

        let mediaStreams = mediaSource.mediaStreams
        let isTranscoding = mediaSource.transcodingURL != nil

        // TODO: Fix External Audio Tracks & Re-Enable
        self.audioStreams = mediaStreams?.filter { $0.type == .audio && $0.isExternal != true } ?? []

        self.subtitleStreams = mediaStreams?.filter {
            $0.type == .subtitle
                && $0.deliveryMethod != .drop
        } ?? []

        self.videoStreams = mediaStreams?.filter { $0.type == .video } ?? []

        self.indexMap = MediaTrackIndexMap.build(
            from: mediaStreams ?? [],
            for: isTranscoding ? .transcode : .directPlay,
            selectedAudioStreamIndex: audioStreamIndex
        )
        self.configuration.segmentHistory = overlayActions.segmentHistory

        if !secondarySubtitleStreams.contains(where: { $0.index == configuration.secondarySubtitleStreamIndex }) {
            self.configuration.selectTracks(secondary: -1, preservingPreferences: true)
        }
    }

    /// Observer cancellation must stay on the actor that owns playback.
    isolated deinit {}

    /// Begin observations after the mediaSession has completed installation.
    func activate() {
        guard let mediaSession, mediaSession.playbackItem === self else { return }

        segments = MediaSegmentObserver(item: self)

        if baseItem.mediaType != .audio, subtitleStreams.isNotEmpty {
            replaySubtitles = MediaPlayerItemReplaySubtitles(item: self, events: mediaSession.playbackEvents)
        }

        let preferences = MediaPlayerItemPreferences(item: self)
        mediaPreferences = preferences
        preferences.start()
    }

    func resumingIntent(at position: Duration) -> PlaybackIntent {
        PlaybackIntent(item: baseItem, configuration: with(configuration) {
            $0.startSeconds = max(.zero, position)
        })
    }

    var canSelectTracks: Bool {
        mediaSession?.playbackItem === self && mediaSession?.canControlPlayback == true
    }

    /// Decides whether a track change can be performed by the player in place, or whether the server must produce a new stream.
    func isRebuildRequired(type: MediaStreamType, from oldIndex: Int?, to newIndex: Int?) -> Bool {
        guard oldIndex != newIndex else { return false }

        if mediaSession?.isRemotePlayback == true, type == .audio || type == .subtitle {
            return true
        }

        let isTranscoding = mediaSource.transcodingURL != nil

        // Removing a burned-in subtitle needs a new stream too.
        if type == .subtitle,
           isTranscoding,
           subtitleStreams.first(property: \.index, equalTo: oldIndex)?.deliveryMethod == .encode {
            return true
        }

        guard let newIndex, newIndex != -1 else { return false }

        switch type {
        case .audio:
            if isTranscoding {
                return true
            }

            guard let newStream = audioStreams.first(where: { $0.index == newIndex }) else { return true }

            return !deviceProfile.canPlay(
                type: baseItem.mediaType == .audio ? .audio : .video,
                audioCodec: newStream.codec,
                container: mediaSource.container
            )

        case .subtitle:
            guard let newStream = subtitleStreams.first(property: \.index, equalTo: newIndex) else { return false }

            // Honor the negotiated delivery, including extracted/converted embedded subtitles.
            // Their original codec and `isExternal` flag do not describe the sidecar file.
            switch newStream.deliveryMethod {
            case .encode:
                return true
            case .external:
                return !newStream.isSidecarSubtitle
            case .hls:
                return indexMap.playerIndex(for: newIndex) == nil
            case .drop:
                return false
            case .embed, nil:
                break
            }

            if newStream.isExternal == true {
                // External subtitles can only be loaded as sidecars when the profile allows external or HLS delivery for the format.
                return !(deviceProfile.canPlay(subtitleFormat: newStream.codec, method: .external)
                    || deviceProfile.canPlay(subtitleFormat: newStream.codec, method: .hls))
            }

            // Embedded subtitles are in the source container.
            // Only reachable while direct-playing AND when the profile supports embed delivery.
            return isTranscoding || !deviceProfile.canPlay(subtitleFormat: newStream.codec, method: .embed)

        default:
            return false
        }
    }

    func switchTrack(type: MediaStreamType, index: Int?) {
        guard let player = mediaSession?.player as? any MediaPlayerTrackProviding else {
            return
        }

        let playerIndex = indexMap.playerIndex(for: index)

        switch type {
        case .audio:
            guard let playerIndex else {
                return
            }

            player.setStream(.init(index: playerIndex, type: .audio))

        case .subtitle:
            // Disable subtitles until the requested track is available.
            player.setStream(.init(index: playerIndex ?? -1, type: .subtitle))
            requestSubtitlePreparation(index)

        default:
            return
        }
    }

    /// Makes a requested sidecar available without changing persistent or temporary choices.
    func prepareSubtitle(at index: Int) async -> Bool {
        guard !Task.isCancelled, mediaSession?.playbackItem === self else {
            return false
        }

        if let playerIndex = indexMap.playerIndex(for: index), playerIndex >= 0 {
            return true
        }

        guard let stream = subtitleStreams.first(where: { $0.index == index && $0.isSidecarSubtitle }),
              let provider = mediaSession?.player as? MediaPlayerExternalSubtitleProviding
        else {
            return false
        }

        return await provider.prepareSubtitle(stream)
    }

    /// Replaces estimated track indexes with those reported by the player.
    func setTrackIndexes(_ indexMap: MediaTrackIndexMap) {
        self.indexMap = indexMap
        switchTrack(type: .audio, index: selectedAudioStreamIndex)
        applySelectedSubtitleTracks()
    }

    private func requestSubtitlePreparation(_ index: Int?) {
        guard let index, index >= 0, indexMap.playerIndex(for: index) == nil else {
            return
        }

        Task { [weak self] in
            _ = await self?.prepareSubtitle(at: index)
        }
    }
}
