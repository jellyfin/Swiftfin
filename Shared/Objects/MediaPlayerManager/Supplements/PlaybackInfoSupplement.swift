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
struct PlaybackInfoSupplement {

    let itemID: String
    let presentationStyle: VideoPlayerSupplementPresentationStyle = .expanded

    nonisolated var id: String {
        "PlaybackInformation-\(itemID)"
    }
}

extension PlaybackInfoSupplement: VideoPlayerSupplement {

    nonisolated var displayText: Text {
        L10n.session
    }

    @ContentBuilder
    var body: some View {
        OverlayView(itemID: itemID)
    }

    private struct OverlayView: View {

        @AdaptiveLayout
        private var viewLayout

        @Environment(VideoPlayer.ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        let itemID: String

        @State
        private var sessionInfo: SessionInfoDto?

        private var mediaSource: MediaSourceInfo? {
            mediaSession.playbackItem?.mediaSource
        }

        private var videoStream: MediaStream? {
            mediaSession.playbackItem?.videoStreams.first
        }

        private var audioStream: MediaStream? {
            guard let playbackItem = mediaSession.playbackItem else { return nil }

            if let selectedIndex = playbackItem.selectedAudioStreamIndex {
                return playbackItem.audioStreams.first { $0.index == selectedIndex }
            }

            return playbackItem.audioStreams.first
        }

        @ContentBuilder
        private var playbackInfoSection: some View {
            Text(L10n.mediaPlayback)
                .font(.subheadline)
                .fontWeight(.semibold)
                .padding(.vertical, 4)

            LabeledContent(L10n.videoPlayer, value: mediaSession.player?.displayTitle ?? .emptyDash)

            if let playbackItem = mediaSession.playbackItem {
                if let stream = playbackItem.subtitleStreams.first(property: \.index, equalTo: playbackItem.selectedSubtitleStreamIndex) {
                    LabeledContent(L10n.primarySubtitles) {
                        stream.displayText
                    }
                }

                if let stream = playbackItem.subtitleStreams
                    .first(property: \.index, equalTo: playbackItem.selectedSecondarySubtitleStreamIndex) {
                    LabeledContent(L10n.secondarySubtitles) {
                        stream.displayText
                    }
                }
            }

            if let playMethod = sessionInfo?.playMethodDisplayTitle {
                LabeledContent(L10n.method, value: playMethod)
            }

            if let deliveryProtocol = mediaSource?.protocol {
                LabeledContent(L10n.source, value: deliveryProtocol.rawValue.uppercased())
            }

            if let transcodingSubProtocol = mediaSource?.transcodingSubProtocol {
                LabeledContent(L10n.protocol, value: transcodingSubProtocol.rawValue.uppercased())
            }
        }

        @ContentBuilder
        private var videoInfoSection: some View {
            if let width = videoStream?.width, let height = videoStream?.height {
                Text(L10n.video)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .padding(.vertical, 4)

                LabeledContent(L10n.videoResolution) {
                    Text(.init(width: width, height: height), format: .pixelDimensions)
                }
            }
        }

        @ContentBuilder
        private var streamingInfoSection: some View {
            if let transcodingInfo = sessionInfo?.transcodingInfo {
                Text(sessionInfo?.playMethodDisplayTitle.map { L10n.streamInfoWithMethod($0) } ?? L10n.streamInfo)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .padding(.vertical, 4)

                if let videoCodec = transcodingInfo.videoCodec {
                    LabeledContent(
                        L10n.videoCodec,
                        value: transcodingInfo.isVideoDirect == true
                            ? "\(videoCodec.uppercased()) (\(L10n.direct))"
                            : videoCodec.uppercased()
                    )
                }

                if let audioCodec = transcodingInfo.audioCodec {
                    LabeledContent(
                        L10n.audioCodec,
                        value: transcodingInfo.isAudioDirect == true
                            ? "\(audioCodec.uppercased()) (\(L10n.direct))"
                            : audioCodec.uppercased()
                    )
                }

                if let hwAccel = transcodingInfo.hardwareAccelerationType {
                    LabeledContent(L10n.hardwareAcceleration, value: hwAccel.rawValue)
                }

                if let completion = transcodingInfo.completionPercentage {
                    LabeledContent(L10n.transcodeProgress, value: "\(Int(completion))%")
                }
            }
        }

        @ContentBuilder
        private var originalMediaInfoSection: some View {
            if mediaSource != nil || videoStream != nil || audioStream != nil {
                Text(L10n.originalMediaInfo)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .padding(.vertical, 4)

                if let container = mediaSource?.container {
                    LabeledContent(L10n.container, value: container)
                }

                if let size = mediaSource?.size {
                    LabeledContent(L10n.size, value: Int64(size), format: .byteCount(style: .file))
                }

                if let bitrate = mediaSource?.bitrate {
                    LabeledContent(L10n.bitrate) {
                        Text(bitrate, format: .bitRate)
                    }
                }

                if let codec = videoStream?.codec {
                    let display = videoStream?.profile.map { "\(codec.uppercased()) \($0)" } ?? codec.uppercased()
                    LabeledContent(L10n.videoCodec, value: display)
                }

                if let bitRate = videoStream?.bitRate {
                    LabeledContent(L10n.videoBitRate) {
                        Text(bitRate, format: .bitRate)
                    }
                }

                if let videoRangeType = videoStream?.videoRangeType {
                    LabeledContent(L10n.videoRangeType, value: videoRangeType.rawValue)
                }

                if let codec = audioStream?.codec {
                    LabeledContent(L10n.audioCodec, value: codec.uppercased())
                }

                if let bitRate = audioStream?.bitRate {
                    LabeledContent(L10n.audioBitrate) {
                        Text(bitRate, format: .bitRate)
                    }
                }

                if let channels = audioStream?.channels {
                    LabeledContent(L10n.channels, value: "\(channels)")
                }

                if let sampleRate = audioStream?.sampleRate {
                    LabeledContent(L10n.audioSampleRate) {
                        Text(Measurement(value: Double(sampleRate), unit: UnitFrequency.hertz), format: .sampleRate)
                    }
                }
            }
        }

        @ContentBuilder
        private var transcodeReasonsSection: some View {
            if let transcodeReasons = sessionInfo?.transcodingInfo?.transcodeReasons, transcodeReasons.isNotEmpty {
                Text(L10n.transcodeReasons)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .padding(.vertical, 4)

                ForEach(transcodeReasons, id: \.self) { reason in
                    reason.displayText
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }

        @ContentBuilder
        var body: some View {
            PresentationContent {
                CompactOrRegularView(isCompact: viewState.isCompact) {
                    compactView
                } regularView: {
                    regularView
                }
            } largeView: {
                regularView.focusSection()
            }
            .labeledContentStyle(.playbackInfo)
            .task(id: itemID) {
                sessionInfo = nil
                let userSession = mediaSession.userSession
                let deviceID = userSession.client.configuration.deviceID
                for await sessions in userSession.serverSocketManager.sessions().values {
                    guard !Task.isCancelled else { return }

                    let deviceSessions = sessions.filter { $0.deviceID == deviceID }
                    sessionInfo = deviceSessions.first { $0.nowPlayingItem?.id == itemID } ?? deviceSessions.first
                }
            }
        }

        @ContentBuilder
        private var compactView: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    playbackInfoSection
                    videoInfoSection
                    originalMediaInfoSection
                    streamingInfoSection
                    transcodeReasonsSection
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .padding(viewLayout.supplementContentInsets(safeArea: viewState.supplementInsets))
        }

        @ContentBuilder
        private var regularView: some View {
            ScrollView {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        playbackInfoSection
                        videoInfoSection
                        streamingInfoSection
                        transcodeReasonsSection
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)

                    VStack(alignment: .leading, spacing: 4) {
                        originalMediaInfoSection
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .scrollIndicators(.hidden)
            .padding(viewLayout.supplementContentInsets(safeArea: viewState.supplementInsets))
        }
    }
}
