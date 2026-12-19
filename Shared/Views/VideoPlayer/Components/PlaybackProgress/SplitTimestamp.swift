//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

extension VideoPlayer.PlaybackControls {

    struct SplitTimeStamp: PresentationView {

        @AdaptiveLayout
        private var viewLayout

        @Default(.VideoPlayer.Overlay.trailingTimestampType)
        private var trailingTimestampType

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @State
        private var contentSize: CGSize = .zero
        @State
        private var leadingTimestampSize: CGSize = .zero
        @State
        private var trailingTimestampSize: CGSize = .zero

        private let statusIndicatorSize: CGFloat = 22

        private var scrubbedProgress: Double {
            guard let runtime = mediaSession.item.runtime, runtime > .zero else { return 0 }

            return scrubbedSeconds / runtime
        }

        private var previewXOffset: CGFloat {
            let p = contentSize.width * scrubbedProgress - (leadingTimestampSize.width / 2)

            return clamp(p, min: 0, max: contentSize.width - leadingTimestampSize.width)
        }

        private var shouldHideTrailingTimestamp: Bool {
            let leadingTimestampMaxX = previewXOffset + leadingTimestampSize.width
            let trailingTimestampMinX = contentSize.width - trailingTimestampSize.width

            return leadingTimestampMaxX >= trailingTimestampMinX
        }

        private var isScrubbing: Bool {
            viewState.isScrubbing
        }

        private var scrubbedSeconds: Duration {
            viewState.scrubbedSeconds
        }

        private func remainingTime(in runtime: Duration, at position: Duration) -> Duration {
            max(.zero, runtime - position)
        }

        @ContentBuilder
        private var playbackStatusIndicator: some View {
            if mediaSession.activity == .loading || mediaSession.playbackState.isBuffering {
                ProgressView()
                    .progressViewStyle(.circular)
                    .tint(.primary)
                    .visualEffect { content, geometry in
                        content.scaleEffect(statusIndicatorSize / max(geometry.size.width, 1))
                    }
                    .frame(width: statusIndicatorSize, height: statusIndicatorSize)
                    .accessibilityLabel(mediaSession.activity == .loading ? L10n.playerLoading : L10n.playerBuffering)
            } else if mediaSession.playbackRequestStatus == .paused {
                Image(systemName: "pause.circle")
                    .resizable()
                    .scaledToFit()
                    .frame(width: statusIndicatorSize, height: statusIndicatorSize)
                    .accessibilityLabel(L10n.pause)
            }
        }

        @ContentBuilder
        private func timestampLabel(alignment: Alignment, @ContentBuilder content: @escaping (Bool) -> some View) -> some View {
            AlternateLayoutView(alignment: alignment) {
                content(isScrubbing)
            } content: {
                content(true)
                    .fixedSize(horizontal: !isScrubbing, vertical: false)
            }
        }

        @ContentBuilder
        private func leadingTimestamp(includesDetail: Bool) -> some View {
            HStack(spacing: 2) {
                Text(scrubbedSeconds, format: .runtime)
                    .accessibilityIdentifier("playbackElapsedTime")

                if includesDetail {
                    Group {
                        // swiftlint:disable:next hard_coded_display_string
                        Text("/")

                        Text(viewState.playbackSeconds, format: .runtime)
                    }
                    .foregroundStyle(.secondary)
                    .isVisible(isScrubbing)
                }
            }
        }

        @ContentBuilder
        private func trailingTimestamp(includesDetail: Bool) -> some View {
            HStack(spacing: 2) {
                if includesDetail {
                    Group {
                        if let runtime = mediaSession.item.runtime {
                            Text(remainingTime(in: runtime, at: viewState.playbackSeconds), format: .runtime)
                        } else {
                            Text(verbatim: .emptyRuntime)
                        }

                        // swiftlint:disable:next hard_coded_display_string
                        Text("/")
                    }
                    .foregroundStyle(.secondary)
                    .isVisible(isScrubbing)
                }

                if let runtime = mediaSession.item.runtime {
                    switch trailingTimestampType {
                    case .timeLeft:
                        Text(.zero - remainingTime(in: runtime, at: scrubbedSeconds), format: .runtime)
                            .accessibilityIdentifier("playbackRemainingTime")

                    case .totalTime:
                        Text(runtime, format: .runtime)
                    }
                } else {
                    Text(verbatim: .emptyRuntime)
                }
            }
        }

        private var trailingAccessibilityLabel: String {
            switch trailingTimestampType {
            case .timeLeft: L10n.timeLeft
            case .totalTime: L10n.totalTime
            }
        }

        private var trailingAccessibilityValue: Text {
            guard let runtime = mediaSession.item.runtime else { return Text(L10n.unknown) }

            return switch trailingTimestampType {
            case .timeLeft: Text(remainingTime(in: runtime, at: scrubbedSeconds), format: .runtime)
            case .totalTime: Text(runtime, format: .runtime)
            }
        }

        @ContentBuilder
        var standardView: some View {
            HStack {
                Button {
                    switch trailingTimestampType {
                    case .timeLeft:
                        trailingTimestampType = .totalTime
                    case .totalTime:
                        trailingTimestampType = .timeLeft
                    }
                } label: {
                    timestampLabel(alignment: .leading, content: leadingTimestamp)
                }
                .foregroundStyle(.primary, .secondary)
                .accessibilityLabel(L10n.timeElapsed)
                .accessibilityValue(Text(scrubbedSeconds, format: .runtime))
                .accessibilityHint(L10n.trailingTimestampAccessibilityHint)

                Spacer()

                Button {
                    switch trailingTimestampType {
                    case .timeLeft:
                        trailingTimestampType = .totalTime
                    case .totalTime:
                        trailingTimestampType = .timeLeft
                    }
                } label: {
                    timestampLabel(alignment: .trailing, content: trailingTimestamp)
                }
                .foregroundStyle(.primary, .secondary)
                .accessibilityLabel(trailingAccessibilityLabel)
                .accessibilityValue(trailingAccessibilityValue)
                .accessibilityHint(L10n.trailingTimestampAccessibilityHint)
            }
            .font(.caption2)
            .monospacedDigit()
            .lineLimit(1)
            .foregroundStyle(isScrubbing ? .primary : .secondary, .secondary)
        }

        @ContentBuilder
        var largeView: some View {
            ZStack {
                if let runtime = mediaSession.item.runtime {
                    let remaining = remainingTime(in: runtime, at: scrubbedSeconds)
                    Text(.zero - remaining, format: .runtime)
                        .accessibilityLabel(L10n.timeLeft)
                        .accessibilityValue(Text(remaining, format: .runtime))
                        .accessibilityIdentifier("playbackRemainingTime")
                } else {
                    Text(verbatim: .emptyRuntime)
                        .accessibilityLabel(L10n.timeLeft)
                        .accessibilityValue(L10n.unknown)
                }
            }
            .opacity(shouldHideTrailingTimestamp ? 0 : 1)
            .animation(.linear(duration: 0.1), value: shouldHideTrailingTimestamp)
            .trackingSize($trailingTimestampSize)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .overlay(alignment: .leading) {
                HStack(spacing: 8) {
                    playbackStatusIndicator
                    Text(scrubbedSeconds, format: .runtime)
                        .accessibilityIdentifier("playbackElapsedTime")
                }
                .trackingSize($leadingTimestampSize)
                .offset(x: previewXOffset)
            }
            .font(.caption)
            .fontWeight(viewLayout.value(standard: nil, large: .medium))
            .monospacedDigit()
            .trackingSize($contentSize)
            .foregroundStyle(viewState.isProgressBarFocused ? .primary : .secondary)
            .opacity(viewState.isProgressBarFocused ? 1 : 0.7)
        }
    }
}
