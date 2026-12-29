//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

struct VideoPlayerCommandsModifier: ViewModifier {

    @Default(.VideoPlayer.jumpBackwardInterval)
    private var jumpBackwardInterval
    @Default(.VideoPlayer.jumpForwardInterval)
    private var jumpForwardInterval

    let viewState: VideoPlayer.ViewState
    let mediaSession: MediaSession

    @ContentBuilder
    func body(content: Content) -> some View {
        let toaster = viewState.toastProxy

        content
            .keyCommands {
                if mediaSession.can(.changeVideoLayout) {
                    KeyCommandAction(title: "Aspect Fill", input: "f", modifierFlags: .command) {
                        viewState.toggleAspectFillBehavior()
                    }
                }

                if mediaSession.can(.controlPlayback) {
                    KeyCommandAction(title: L10n.playAndPause, input: " ") {
                        mediaSession.togglePlayPause()

                        if !viewState.isPresentingControls {
                            let paused = mediaSession.playbackRequestStatus == .paused
                            toaster.present(
                                paused ? L10n.pause : L10n.play,
                                systemName: paused ? "pause.circle" : "play.circle"
                            )
                        }
                    }
                }

                if mediaSession.can(.changePlaybackRate) {
                    KeyCommandAction(title: "Decrease Playback Speed", input: "[", modifierFlags: .command) {
                        setPlaybackRate(mediaSession.rate - 0.25)
                    }

                    KeyCommandAction(title: "Increase Playback Speed", input: "]", modifierFlags: .command) {
                        setPlaybackRate(mediaSession.rate + 0.25)
                    }

                    KeyCommandAction(title: "Reset Playback Speed", input: "\\", modifierFlags: .command) {
                        setPlaybackRate(1)
                    }
                }

                if mediaSession.can(.playNextItem) {
                    KeyCommandAction(title: L10n.nextItem, input: UIKeyCommand.inputRightArrow, modifierFlags: .command) {
                        if let nextItem = mediaSession.queue?.nextItem {
                            mediaSession.playNewItem(intent: nextItem)
                        }
                    }
                }

                if mediaSession.can(.playPreviousItem) {
                    KeyCommandAction(title: L10n.previousItem, input: UIKeyCommand.inputLeftArrow, modifierFlags: .command) {
                        if let previousItem = mediaSession.queue?.previousItem {
                            mediaSession.playNewItem(intent: previousItem)
                        }
                    }
                }

                if mediaSession.can(.seek) {
                    KeyCommandAction(title: L10n.jumpBackward, input: UIKeyCommand.inputLeftArrow) {
                        mediaSession.seek(by: .zero - jumpBackwardInterval.rawValue)
                    }

                    KeyCommandAction(title: L10n.jumpForward, input: UIKeyCommand.inputRightArrow) {
                        mediaSession.seek(by: jumpForwardInterval.rawValue)
                    }
                }
            }
    }

    private func setPlaybackRate(_ rate: Double) {
        mediaSession.rate = clamp(rate, min: 0.25, max: 4)

        viewState.toastProxy.present(
            Text(mediaSession.effectiveRate, format: .playbackRate),
            systemName: VideoPlayerActionButton.playbackSpeed.systemImage
        )
    }
}
