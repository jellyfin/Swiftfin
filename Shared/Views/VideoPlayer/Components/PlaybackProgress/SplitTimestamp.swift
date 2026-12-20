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

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @State
        private var contentSize: CGSize = .zero
        @State
        private var leadingTimestampSize: CGSize = .zero
        @State
        private var elapsedTimeSize: CGSize = .zero
        @State
        private var trailingTimestampSize: CGSize = .zero

        let positionAnimation: PlaybackPositionAnimation

        private func previewXOffset(at progress: Double) -> CGFloat {
            let offset = contentSize.width * progress - elapsedTimeSize.width / 2
            return clamp(offset, min: 0, max: max(0, contentSize.width - elapsedTimeSize.width))
        }

        private struct Timestamps {

            let elapsed: Duration
            let remaining: Duration?

            init(position: Duration, runtime: Duration?) {
                elapsed = Self.displayTime(position)
                remaining = runtime.map { Self.displayTime(max(.zero, $0 - position)) }
            }

            private static func displayTime(_ time: Duration) -> Duration {
                let seconds = time.components.seconds
                let fraction = time - .seconds(seconds)
                let half = Duration.milliseconds(500)
                let roundsUp = fraction > half || (fraction == half && !seconds.isMultiple(of: 2))
                let rounded = Duration.seconds(roundsUp ? seconds + 1 : seconds)
                return time < .hours(1) && rounded == .hours(1) ? time : rounded
            }
        }

        private struct LoadingIndicator: View {

            @Environment(MediaSession.self)
            private var mediaSession

            private let spinnerSize: CGFloat = 24

            @ContentBuilder
            var body: some View {
                if !mediaSession.isRewinding,
                   mediaSession.speedBoostRate == nil,
                   mediaSession.activity == .loading || mediaSession.playbackState.isBuffering {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.primary)
                        .visualEffect { content, geometry in
                            content.scaleEffect(spinnerSize / max(geometry.size.width, 1))
                        }
                        .frame(width: 30, height: 30)
                        .accessibilityLabel(mediaSession.activity == .loading ? L10n.playerLoading : L10n.playerBuffering)
                }
            }
        }

        private struct TimestampButtons: View {

            @Default(.VideoPlayer.Overlay.trailingTimestampType)
            private var trailingTimestampType

            let position: Timestamps
            let playback: Timestamps?
            let runtime: Duration?

            private func toggleTrailingTimestamp() {
                trailingTimestampType = trailingTimestampType == .timeLeft ? .totalTime : .timeLeft
            }

            private var trailingTime: Duration? {
                trailingTimestampType == .timeLeft ? position.remaining : runtime
            }

            @ContentBuilder
            var body: some View {
                HStack {
                    Button(action: toggleTrailingTimestamp) {
                        HStack(spacing: 2) {
                            Text(position.elapsed, format: .runtime)
                                .accessibilityIdentifier("playbackElapsedTime")

                            if let playback {
                                Group {
                                    // swiftlint:disable:next hard_coded_display_string
                                    Text("/")
                                    Text(playback.elapsed, format: .runtime)
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .foregroundStyle(.primary, .secondary)
                    .accessibilityLabel(L10n.timeElapsed)
                    .accessibilityValue(Text(position.elapsed, format: .runtime))
                    .accessibilityHint(L10n.trailingTimestampAccessibilityHint)

                    Spacer()

                    Button(action: toggleTrailingTimestamp) {
                        HStack(spacing: 2) {
                            if let playback {
                                Group {
                                    if let remaining = playback.remaining {
                                        Text(remaining, format: .runtime)
                                    } else {
                                        Text(verbatim: .emptyRuntime)
                                    }

                                    // swiftlint:disable:next hard_coded_display_string
                                    Text("/")
                                }
                                .foregroundStyle(.secondary)
                            }

                            if let trailingTime {
                                switch trailingTimestampType {
                                case .timeLeft:
                                    Text(.zero - trailingTime, format: .runtime)
                                        .accessibilityIdentifier("playbackRemainingTime")

                                case .totalTime:
                                    Text(trailingTime, format: .runtime)
                                }
                            } else {
                                Text(verbatim: .emptyRuntime)
                            }
                        }
                    }
                    .foregroundStyle(.primary, .secondary)
                    .accessibilityLabel(trailingTimestampType.displayText)
                    .accessibilityValue(trailingTime.map { Text($0, format: .runtime) } ?? Text(L10n.unknown))
                    .accessibilityHint(L10n.trailingTimestampAccessibilityHint)
                }
                .font(.caption2)
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(playback == nil ? .secondary : .primary, .secondary)
            }
        }

        @ContentBuilder
        var standardView: some View {
            let runtime = mediaSession.itemRuntime

            TimestampButtons(
                position: Timestamps(position: viewState.scrubbedSeconds, runtime: runtime),
                playback: viewState.isScrubbing ? Timestamps(position: viewState.playbackSeconds, runtime: runtime) : nil,
                runtime: runtime
            )
        }

        @ContentBuilder
        var largeView: some View {
            let position = viewState.scrubbedSeconds
            let runtime = mediaSession.itemRuntime
            let timestamps = Timestamps(position: position, runtime: runtime)
            let progress = if let runtime, runtime > .zero { position / runtime } else { 0.0 }
            let offset = previewXOffset(at: progress)
            let shouldHideTrailingTimestamp = offset + leadingTimestampSize.width >= contentSize.width - trailingTimestampSize.width

            ZStack {
                if let remaining = timestamps.remaining {
                    Text(.zero - remaining, format: .paddedRuntime)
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
                HStack(spacing: 12) {
                    Text(timestamps.elapsed, format: .paddedRuntime)
                        .accessibilityIdentifier("playbackElapsedTime")
                        .contentTransition(.identity)
                        .trackingSize($elapsedTimeSize)

                    LoadingIndicator()
                }
                .trackingSize($leadingTimestampSize)
                .offset(x: offset)
                .animation(positionAnimation.animation(at: progress), value: progress)
            }
            .font(.caption2.bold())
            .monospacedDigit()
            .trackingSize($contentSize)
        }
    }
}
