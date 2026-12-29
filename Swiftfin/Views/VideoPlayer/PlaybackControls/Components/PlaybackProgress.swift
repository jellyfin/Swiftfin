//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import JellyfinAPI
import SwiftUI

// TODO: enabled/disabled state
// TODO: scrubbing snapping behaviors
//       - chapter boundaries
//       - current running time
// TODO: show chapter title under preview image
//       - have max width, on separate offset track

extension VideoPlayer.PlaybackControls {

    struct PlaybackProgressContent: View {

        private struct GlassSliderStyle: SliderContainerStyle {

            let positionAnimation: PlaybackPositionAnimation

            @ContentBuilder
            func makeBody(configuration: SliderContainerStyleConfiguration) -> some View {
                CapsuleSliderStyle()
                    .makeBody(configuration: configuration)
                    .animation(positionAnimation.animation(at: configuration.progress), value: configuration.progress)
                    .background {
                        // Glass must not composite or clip the expanding progress fill.
                        Color.clear
                            .backport
                            .glassEffect(.regular.interactive(false), in: .capsule)
                            .allowsHitTesting(false)
                    }
            }
        }

        @AdaptiveLayout
        private var viewLayout

        @Default(.VideoPlayer.Overlay.chapterSlider)
        private var chapterSlider
        @Default(.VideoPlayer.jumpBackwardInterval)
        private var jumpBackwardInterval
        @Default(.VideoPlayer.jumpForwardInterval)
        private var jumpForwardInterval

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @AccessibilityFocusState
        private var isAccessibilityFocused: Bool

        @State
        private var focusedSeconds: Duration?

        @State
        private var currentTranslation: CGPoint = .zero
        @GestureState
        private var isPressed = false

        let positionAnimation: PlaybackPositionAnimation

        private var isScrubbing: Bool {
            viewState.isScrubbing
        }

        private var isActive: Bool {
            isScrubbing || (isPressed && mediaSession.can(.seek))
        }

        private var isLoading: Bool {
            mediaSession.activity == .loading || mediaSession.playbackState.isBuffering
        }

        private var isSlowScrubbing: Bool {
            isScrubbing && (currentTranslation.y >= 60)
        }

        private var scrubbedSeconds: Duration {
            viewState.scrubbedSeconds
        }

        @ContentBuilder
        private var liveIndicator: some View {
            Text(L10n.live)
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background {
                    Capsule()
                        .fill(Color.gray)
                }
        }

        @ContentBuilder
        private var slowScrubbingIndicator: some View {
            HStack {
                Image(systemName: "backward.fill")
                Text(L10n.slowScrubbing.localizedCapitalized)
                Image(systemName: "forward.fill")
            }
            .font(.caption)
        }

        @ContentBuilder
        private var capsuleSlider: some View {
            AlternateLayoutView {
                EmptyHitTestView()
                    .frame(height: 10)
            } content: {
                SliderContainer(
                    value: Bindable(viewState).scrubbedPercentage,
                    total: 100,
                    isScrollingEnabled: mediaSession.can(.seek)
                )
                .translation($currentTranslation)
                .valueDamping(isSlowScrubbing ? 0.1 : 1)
                .gesturePadding(30)
                .minimumDragDistance(3)
                .onEditingChanged { newValue in
                    if newValue {
                        viewState.beginScrub()
                    } else {
                        viewState.commitScrub()
                    }
                }
                .onEditingCancelled { viewState.cancelScrub() }
                .sliderContainerStyle(GlassSliderStyle(positionAnimation: positionAnimation))
                .if(chapterSlider) { view in
                    view.ifLet(mediaSession.item.chapters) { view, chapters in
                        if chapters.isEmpty {
                            view
                        } else {
                            view.inverseMask { ChapterTrackMask(chapters: chapters, runtime: mediaSession.itemRuntime ?? .zero) }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: isActive ? 20 : 10)
                .simultaneousGesture(
                    SpatialEventGesture().updating($isPressed) { events, pressed, _ in
                        pressed = events.contains { $0.phase == .active }
                    },
                    isEnabled: mediaSession.can(.seek)
                )
                .foregroundStyle(mediaSession.can(.seek) ? Color.white : Color.gray)
                .phaseAnimator(isLoading ? [false, true] : [false]) { content, dimmed in
                    content.opacity(dimmed ? 0.8 : 1)
                } animation: { _ in
                    .easeInOut(duration: 1.1)
                }
            }
            .frame(height: 10)
            .disabled(!mediaSession.can(.seek))
        }

        private func accessibilityAdjust(_ direction: AccessibilityAdjustmentDirection) {
            let interval: Duration = switch direction {
            case .increment: jumpForwardInterval.rawValue
            case .decrement: .zero - jumpBackwardInterval.rawValue
            @unknown default: .zero
            }

            guard interval != .zero, mediaSession.seek(by: interval) else { return }

            focusedSeconds = isAccessibilityFocused ? mediaSession.seconds : nil
        }

        @ContentBuilder
        var body: some View {
            VStack(spacing: 9) {
                if mediaSession.item.isLiveStream {
                    liveIndicator
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    capsuleSlider
                        .accessibilityElement()
                        .accessibilityLabel(L10n.playbackPosition)
                        .modifier(VideoPlayer.PlaybackPositionAccessibilityValue { focusedSeconds ?? scrubbedSeconds })
                        .if(mediaSession.can(.seek)) { $0.accessibilityAdjustableAction(accessibilityAdjust) }
                        .accessibilityFocused($isAccessibilityFocused)
                        .contentShape(.accessibility, Rectangle().inset(by: -15))
                        .overlay {
                            PlaybackStatusBubble(isEditing: isScrubbing, positionAnimation: positionAnimation)
                        }

                    SplitTimeStamp(positionAnimation: positionAnimation)
                        .offset(y: isActive ? 5 : 0)
                }
            }
            .frame(maxWidth: .infinity)
            .animation(.bouncy(duration: 0.25, extraBounce: 0.1), value: isActive)
            .overlay(alignment: .topLeading) {
                ScrubPreview(height: 85, spacing: 15, positionAnimation: positionAnimation)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .bottom) {
                if isSlowScrubbing {
                    slowScrubbingIndicator
                        .offset(y: viewLayout.edgePadding * 2)
                        .transition(.opacity.animation(.linear(duration: 0.1)))
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: isPressed && mediaSession.can(.seek)) { _, pressed in
                viewState.setInteraction(.seekPress, active: pressed)
            }
            .onDisappear {
                viewState.setInteraction(.seekPress, active: false)
            }
            .onChange(of: isSlowScrubbing) {
                guard isScrubbing else { return }

                UIDevice.impact(.soft)
            }
            .onChange(of: isAccessibilityFocused, initial: true) {
                focusedSeconds = isAccessibilityFocused ? scrubbedSeconds : nil
            }
        }
    }
}

extension VideoPlayer {

    struct PlaybackPositionAccessibilityValue: ViewModifier {

        @Environment(MediaSession.self)
        private var mediaSession

        let position: () -> Duration

        @ContentBuilder
        func body(content: Content) -> some View {
            content.accessibilityValue(Text(position(), format: .playbackPosition(total: mediaSession.itemRuntime)))
        }
    }
}
