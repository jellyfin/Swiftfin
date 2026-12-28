//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

extension VideoPlayer.PlaybackControls.Toolbar {

    struct ActionButtons: View {

        typealias ViewState = VideoPlayer.ViewState

        @AdaptiveLayout
        private var viewLayout

        @Default(.VideoPlayer.barActionButtons)
        private var rawBarActionButtons
        @Default(.VideoPlayer.menuActionButtons)
        private var rawMenuActionButtons

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        @FocusState
        private var focusedButton: String?

        private func isVisible(_ button: VideoPlayerActionButton) -> Bool {
            guard button.isSupported else { return false }

            switch button {
            case .aspectFill:
                return mediaSession.can(.changeVideoLayout)

            case .audio:
                return mediaSession.can(.selectAudioTrack)

            case .audioOffset:
                return mediaSession.can(.adjustAudioOffset)

            case .autoPlay:
                return mediaSession.can(.toggleAutoPlay)

            case .pictureInPicture:
                #if os(iOS)
                // The system doesn't reliably start Picture in Picture from a connected display.
                guard !ExternalDisplay.shared.isPresenting else { return false }
                #endif

                return mediaSession.can(.togglePictureInPicture)

            case .playbackSpeed:
                return mediaSession.can(.changePlaybackRate)

            case .playbackSettings:
                return mediaSession.can(.changePlaybackSettings)

            case .playNextItem, .playPreviousItem:
                return mediaSession.queue != nil

            case .nextChapter, .previousChapter:
                return (mediaSession.playbackItem?.chapters.count ?? 0) > 1

            case .sleepTimer:
                return true

            case .subtitles:
                return mediaSession.can(.selectSubtitleTrack)

            case .subtitleOffset:
                return mediaSession.can(.adjustSubtitleOffset)

            #if os(iOS)
            case .gestureLock:
                return true

            case .playbackDestination:
                return mediaSession.can(.cast) || mediaSession.can(.returnToLocalPlayback)

            case .rotate:
                return mediaSession.can(.changeVideoLayout)
            #endif
            }
        }

        private var barActionButtons: [VideoPlayerActionButton] {
            rawBarActionButtons.filter(isVisible)
        }

        private var menuActionButtons: [VideoPlayerActionButton] {
            rawMenuActionButtons.filter(isVisible)
        }

        private var menuSystemImage: String {
            if viewLayout.isLarge || UIDevice.supportsLiquidGlass {
                "ellipsis"
            } else {
                "ellipsis.circle"
            }
        }

        @ContentBuilder
        private var menuLabel: some View {
            Label(L10n.menu, systemImage: menuSystemImage)
        }

        @ContentBuilder
        private func view(for button: VideoPlayerActionButton) -> some View {
            switch button {
            case .aspectFill:
                AspectFill()
            case .audio:
                Audio()
            case .audioOffset:
                AudioOffset()
            case .autoPlay:
                AutoPlay()
            case .pictureInPicture:
                PictureInPicture()
            case .playbackSpeed:
                PlaybackRateMenu()
            case .playbackSettings:
                PlaybackSettings()
            case .playNextItem:
                PlayNextItem()
            case .playPreviousItem:
                PlayPreviousItem()
            case .nextChapter:
                NextChapter()
            case .previousChapter:
                PreviousChapter()
            case .sleepTimer:
                SleepTimerMenu()
            case .subtitles:
                Subtitles()
            #if os(iOS)
            case .gestureLock:
                GestureLock()
            case .playbackDestination:
                PlaybackDestination()
            case .rotate:
                Rotate()
            #endif
            case .subtitleOffset:
                SubtitleOffset()
            }
        }

        @ContentBuilder
        private var compactView: some View {
            let barButtons = barActionButtons
            let menuButtons = menuActionButtons.subtracting(barButtons)

            if barButtons.isNotEmpty || menuButtons.isNotEmpty {
                Menu {
                    ForEach(barButtons, content: view(for:))

                    if barButtons.isNotEmpty, menuButtons.isNotEmpty {
                        Divider()
                    }

                    ForEach(menuButtons, content: view(for:))
                } label: {
                    menuLabel
                }
                .frame(width: viewLayout.toolbarButtonSize, height: viewLayout.toolbarButtonSize)
                .withViewContext(.isInMenu)
            }
        }

        @ContentBuilder
        private var regularView: some View {
            let barButtons = barActionButtons
            let menuButtons = menuActionButtons

            HStack(spacing: viewLayout.toolbarButtonSpacing) {
                ForEach(barButtons) { button in
                    view(for: button)
                        .frame(width: viewLayout.toolbarButtonSize, height: viewLayout.toolbarButtonSize)
                        .coordinatedFocus(ViewState.Focus.action(button.rawValue), selection: $focusedButton)
                }

                if menuButtons.isNotEmpty {
                    Menu {
                        ForEach(
                            menuButtons,
                            content: view(for:)
                        )
                        .withViewContext(.isInMenu)
                    } label: {
                        menuLabel
                    }
                    .frame(width: viewLayout.toolbarButtonSize, height: viewLayout.toolbarButtonSize)
                    .coordinatedFocus(ViewState.Focus.action("menu"), selection: $focusedButton)
                }
            }
            .defaultFocus(
                $focusedButton,
                ViewState.Focus.action(barButtons.first?.rawValue ?? "menu"),
                priority: .userInitiated
            )
            .focusSection()
        }

        @ContentBuilder
        var body: some View {
            Group {
                if viewState.isCompact {
                    compactView
                } else {
                    regularView
                }
            }
            .modifier(VideoPlayer.PlaybackControls.OverlayBarButtonStyleModifier())
        }
    }
}
