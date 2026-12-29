//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer.PlaybackControls {

    struct PlaybackStatusBubble: View {

        private enum Status: Equatable {

            case jump(Duration)
            case pause
            case speed(rate: Double, rewinding: Bool)
        }

        @AdaptiveLayout
        private var viewLayout

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        let isEditing: Bool
        let positionAnimation: PlaybackPositionAnimation

        private var status: Status? {
            if viewLayout.isLarge, let rate = mediaSession.rewindRate ?? mediaSession.speedBoostRate {
                return .speed(rate: rate, rewinding: mediaSession.isRewinding)
            }

            guard !isEditing else { return nil }

            let amount = viewState.jumpProgressObserver.amount
            if amount != .zero {
                return .jump(amount)
            }

            if viewLayout.isLarge,
               mediaSession.playbackRequestStatus == .paused,
               mediaSession.activity != .loading,
               !mediaSession.playbackState.isBuffering {
                return .pause
            }

            return nil
        }

        @ContentBuilder
        var body: some View {
            let status = status
            GeometryReader { proxy in
                let progress = viewState.scrubbedPercentage / 100
                let width = proxy.size.width
                let position = width * progress

                ZStack {
                    if let status {
                        bubble(for: status)
                            .visualEffect { bubble, geometry in
                                let inset = (geometry.size.width - geometry.size.height) / 2
                                let center = clamp(position, min: inset, max: width - inset)
                                return bubble.offset(x: center - position)
                            }
                            .frame(width: 0, height: 0)
                            .transition(.scale(scale: 0.5).combined(with: .opacity))
                    }
                }
                .animation(status == nil ? .easeOut(duration: 0.13) : .easeInOut(duration: 0.18), value: status)
                .position(x: position, y: proxy.size.height / 2)
                .animation(positionAnimation.animation(at: progress), value: progress)
            }
            .allowsHitTesting(false)
        }

        @ContentBuilder
        private func bubble(for status: Status) -> some View {
            let height: CGFloat = viewLayout.value(standard: 24, large: 44)
            let padding: CGFloat = viewLayout.value(standard: 7, large: 14)

            HStack(spacing: 0) {
                switch status {
                case let .jump(amount):
                    let seconds = amount.seconds.rounded(.awayFromZero)
                    Text(seconds, format: .number.sign(strategy: .always()).grouping(.never))
                        .contentTransition(.numericText(value: seconds))
                        .padding(.horizontal, padding)
                        .accessibilityLabel(amount > .zero ? L10n.jumpForward : L10n.jumpBackward)
                        .accessibilityValue(Text(Duration.seconds(abs(seconds)), format: .units(allowed: [.seconds])))

                case .pause:
                    Image(systemName: "pause.fill")
                        .accessibilityLabel(L10n.pause)

                case let .speed(rate, rewinding):
                    let speed = Text(rate, format: .playbackRate)
                    HStack(spacing: 6) {
                        Image(systemName: rewinding ? "backward.fill" : "forward.fill")
                            .imageScale(.small)
                        speed
                    }
                    .padding(.horizontal, padding)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(rewinding ? L10n.rewind : L10n.fastForward)
                    .accessibilityValue(speed)
                }
            }
            .font(viewLayout.value(standard: Font.footnote, large: .caption2).bold())
            .monospacedDigit()
            .foregroundStyle(.black)
            .frame(minWidth: height)
            .frame(height: height)
            .fixedSize()
            .background {
                Capsule()
                    .fill(.white)
                    .shadow(color: .black.opacity(0.25), radius: 3)
            }
        }
    }
}
