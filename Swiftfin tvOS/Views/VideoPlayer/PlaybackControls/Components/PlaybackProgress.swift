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

// TODO: scrubbing snapping behaviors
//       - chapter boundaries
//       - current running time
// TODO: show chapter title under preview image
//       - have max width, on separate offset track

extension VideoPlayer.PlaybackControls {

    struct PlaybackProgressContent: View {

        @Default(.VideoPlayer.Overlay.chapterSlider)
        private var chapterSlider

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @EnvironmentObject
        private var focusCoordinator: FocusCoordinator

        @State
        private var isEditing = false

        let positionAnimation: PlaybackPositionAnimation

        private let previewImageHeight: CGFloat = 200
        private let previewSpacing: CGFloat = 22

        private var canScrub: Bool {
            mediaSession.playbackRequestStatus == .paused && mediaSession.can(.scrub)
                && viewState.isProgressBarFocused && viewState.isPresentingProgress
        }

        private var chapterMask: ChapterTrackMask? {
            guard chapterSlider, let chapters = mediaSession.item.chapters, chapters.isNotEmpty else { return nil }

            return ChapterTrackMask(chapters: chapters, runtime: mediaSession.itemRuntime ?? .zero)
        }

        private var scrubOriginProgress: Double? {
            guard !mediaSession.isRewinding, let origin = viewState.scrubOriginSeconds else { return nil }

            return viewState.playbackPercentage(at: origin)
        }

        @ContentBuilder
        private var liveIndicator: some View {
            Text(L10n.live)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background {
                    Capsule()
                        .fill(Color.gray)
                }
        }

        @ContentBuilder
        private func videoPlayerSlider(origin: Double?) -> some View {
            SliderContainer(
                value: Bindable(viewState).scrubbedPercentage,
                total: 100,
                isScrollingEnabled: canScrub,
                originProgress: origin
            )
            .onEditingChanged { editing in
                isEditing = editing && canScrub
                if isEditing {
                    viewState.beginScrub()
                }
            }
            .onEditingCancelled { viewState.cancelScrub() }
            .onChange(of: canScrub) { _, canScrub in
                if !canScrub, !mediaSession.isRewinding {
                    viewState.cancelScrub()
                }
            }
            .sliderContainerStyle(PlaybackSliderStyle(
                chapterMask: chapterMask,
                positionAnimation: positionAnimation,
                previewSpacing: viewState.scrubPreviewImageProvider == nil ? 0 : previewSpacing
            ))
            .foregroundStyle(mediaSession.can(.seek) ? Color.white : Color.gray)
        }

        @ContentBuilder
        var body: some View {
            let origin = scrubOriginProgress
            let height: CGFloat = if origin == nil {
                14
            } else {
                isEditing ? 20 : 18
            }

            VStack(spacing: 18) {
                if mediaSession.item.isLiveStream {
                    liveIndicator
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    videoPlayerSlider(origin: origin)
                        .frame(height: height)
                        .overlay {
                            PlaybackStatusBubble(isEditing: isEditing && viewState.isScrubbing, positionAnimation: positionAnimation)
                        }

                    SplitTimeStamp(positionAnimation: positionAnimation)
                        .padding(.horizontal, 3)
                        .foregroundStyle(.white)
                        .opacity(focusCoordinator.focusedIDs.contains(ViewState.Focus.progress) ? 1 : 0.5)
                }
            }
            .foregroundStyle(Color.white.opacity(0.75))
            .overlay(alignment: .topLeading) {
                ScrubPreview(height: previewImageHeight, spacing: previewSpacing, positionAnimation: positionAnimation)
                    .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 4)
                    .animation(.easeOut(duration: 0.16), value: viewState.scrubPreviewImageProvider != nil)
            }
            .animation(.smooth(duration: 0.2), value: height)
        }
    }
}

private extension VideoPlayer.PlaybackControls.PlaybackProgressContent {

    struct PlaybackSliderStyle: SliderContainerStyle {

        let chapterMask: ChapterTrackMask?
        let positionAnimation: PlaybackPositionAnimation
        let previewSpacing: CGFloat

        @ContentBuilder
        func makeBody(configuration: SliderContainerStyleConfiguration) -> some View {
            GeometryReader { proxy in
                let width = proxy.size.width
                let progress = configuration.progress
                let origin = configuration.originProgress ?? progress
                let isFocused = configuration.isFocused
                let animation = positionAnimation.animation(at: progress)

                Color.clear
                    .glassEffect(isFocused ? .clear : .regular, in: .capsule)
                    .overlay(alignment: .leading) {
                        if isFocused {
                            HStack(spacing: 0) {
                                Rectangle()
                                    .opacity(0.45)
                                    .frame(width: width * min(progress, origin))

                                Rectangle()
                                    .opacity(0.2)
                                    .frame(width: width * abs(progress - origin))
                            }
                            .animation(animation, value: progress)
                            .animation(animation, value: configuration.originProgress)
                        }
                    }
                    .clipShape(.capsule)
                    .ifLet(chapterMask) { track, mask in
                        track.inverseMask { mask }
                    }
                    .animation(.easeInOut(duration: 0.2), value: isFocused)
                    .overlay(alignment: .leading) {
                        if isFocused, let origin = configuration.originProgress {
                            playhead(at: origin, in: proxy.size, focused: false)
                        }

                        playhead(at: progress, in: proxy.size, focused: isFocused)
                            .animation(animation, value: progress)
                    }
            }
        }

        @ContentBuilder
        private func playhead(at progress: Double, in size: CGSize, focused: Bool) -> some View {
            let width: CGFloat = focused ? 2 : 1
            let height = size.height + (focused ? 3 + previewSpacing : 0)
            let x = clamp(size.width * progress - width / 2, min: 0, max: max(0, size.width - width))

            Capsule()
                .frame(width: width, height: height)
                .shadow(color: .black.opacity(0.25), radius: 3)
                .offset(x: x, y: focused ? -previewSpacing / 2 : 0)
        }
    }
}
