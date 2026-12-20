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

    struct PlaybackButtons: View {

        @Default(.VideoPlayer.jumpBackwardInterval)
        private var jumpBackwardInterval
        @Default(.VideoPlayer.jumpForwardInterval)
        private var jumpForwardInterval

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        private var shouldShowJumpButtons: Bool {
            !mediaSession.item.isLiveStream
        }

        @ContentBuilder
        private var playButton: some View {
            Button {
                switch mediaSession.playbackRequestStatus {
                case .playing:
                    mediaSession.setPlaybackRequestStatus(status: .paused)
                case .paused:
                    mediaSession.setPlaybackRequestStatus(status: .playing)
                }
            } label: {
                Label(
                    mediaSession.playbackRequestStatus == .playing ? L10n.pause : L10n.play,
                    systemImage: mediaSession.playbackRequestStatus == .playing ? "pause.fill" : "play.fill"
                )
                .font(.system(size: 36, weight: .bold, design: .default))
                .labelStyle(.iconOnly)
                .frame(width: 92, height: 92)
                .contentShape(.interaction, Rectangle())
            }
            .accessibilityIdentifier("playPauseButton")
            .disabled(!mediaSession.canControlPlayback)
        }

        @ContentBuilder
        private var jumpForwardButton: some View {
            JumpButton(interval: jumpForwardInterval, isForward: true) {
                mediaSession.seek(by: jumpForwardInterval.rawValue)
            }
            .disabled(!mediaSession.canSeek)
        }

        @ContentBuilder
        private var jumpBackwardButton: some View {
            JumpButton(interval: jumpBackwardInterval, isForward: false) {
                mediaSession.seek(by: .zero - (jumpBackwardInterval.rawValue))
            }
            .disabled(!mediaSession.canSeek)
        }

        @ContentBuilder
        var body: some View {
            HStack(spacing: 0) {
                if shouldShowJumpButtons {
                    jumpBackwardButton
                }

                playButton
                    .frame(minWidth: 50, maxWidth: 150)

                if shouldShowJumpButtons {
                    jumpForwardButton
                }
            }
            .modifier(OverlayBarButtonStyleModifier(sizing: .playback))
            .padding(.horizontal, 50)
        }
    }

    private struct JumpButton: View {

        @Environment(\.accessibilityReduceMotion)
        private var reduceMotion

        @State
        private var isRotating = false

        let interval: MediaJumpInterval
        let isForward: Bool
        let action: () -> Void

        @ContentBuilder
        private var icon: some View {
            let symbol = Image(systemName: isForward ? interval.systemImage : interval.secondarySystemImage)
            let rotation: Angle = isRotating ? .degrees(isForward ? 360 : -360) : .zero
            let ringCenter = UnitPoint(x: 0.5, y: 0.545)

            if case .custom = interval {
                symbol.rotationEffect(rotation, anchor: ringCenter)
            } else {
                symbol
                    .foregroundStyle(.clear, .primary)
                    .rotationEffect(rotation, anchor: ringCenter)
                    .overlay {
                        symbol.foregroundStyle(.primary, .clear)
                    }
            }
        }

        @ContentBuilder
        var body: some View {
            Button {
                action()

                guard !reduceMotion, !isRotating else { return }

                withAnimation(.interpolatingSpring(mass: 2, stiffness: 270, damping: 36)) {
                    isRotating = true
                } completion: {
                    isRotating = false
                }
            } label: {
                icon
                    .symbolRenderingMode(.palette)
                    .font(.system(size: 28, weight: .regular))
                    .frame(width: 64, height: 64)
                    .contentShape(.interaction, Rectangle())
            }
            .foregroundStyle(.primary)
            .accessibilityIdentifier(isForward ? "jumpForwardButton" : "jumpBackwardButton")
            .accessibilityLabel(isForward ? L10n.jumpForward : L10n.jumpBackward)
            .accessibilityValue(interval.rawValue.formatted(Duration.UnitsFormatStyle(allowedUnits: [.seconds], width: .wide)))
        }
    }
}
