//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

extension VideoPlayer {

    /// Sends the video to a connected display while the device keeps the playback controls.
    struct ExternalDisplayPlayback: ViewModifier {

        @Default(.VideoPlayer.playOnExternalDisplay)
        private var playOnExternalDisplay

        let viewState: ViewState
        let mediaSession: MediaSession

        private var isPiPActive: Bool {
            (mediaSession.player as? MediaPlayerPictureInPictureProviding)?.isPiPActive == true
        }

        /// Picture in Picture takes the video away from the display, which returns to mirroring until it ends.
        private var shouldPresent: Bool {
            playOnExternalDisplay
                && !isPiPActive
                && mediaSession.state != .stopped
                && mediaSession.can(.changeVideoLayout)
                && mediaSession.player is any VideoMediaPlayer
        }

        private func update() {
            if shouldPresent {
                ExternalDisplay.shared.present(
                    ExternalDisplayVideoView(viewState: viewState, mediaSession: mediaSession),
                    for: viewState
                )
            } else {
                ExternalDisplay.shared.dismiss(for: viewState)
            }
        }

        @ContentBuilder
        func body(content: Content) -> some View {
            content
                .background {
                    if #available(iOS 27.0, *), shouldPresent {
                        ExternalDisplaySceneAccessory()
                    }
                }
                .onAppear(perform: update)
                .onChange(of: shouldPresent, update)
                .onDisappear {
                    ExternalDisplay.shared.dismiss(for: viewState)
                }
        }
    }

    private struct ExternalDisplayVideoView: View {

        let viewState: ViewState
        let mediaSession: MediaSession

        @ContentBuilder
        var body: some View {
            GeometryReader { geometry in
                if let player = mediaSession.player as? any VideoMediaPlayer {
                    // Pinch zoom is measured against the device's screen, only its fit or fill intent carries over.
                    player.videoPlayerBody(
                        layout: VideoLayout(
                            videoSize: player.videoState.videoSize,
                            viewportSize: geometry.size,
                            behavior: viewState.isVideoEnlarged ? .fill : .fit
                        )
                    )
                    .eraseToAnyView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Matches the subtitle size used by the large layout on a 1080 point high display.
                    .environment(\.textSubtitleBaseSize, geometry.size.height / 30)
                }
            }
            .background(.black)
            .clipped()
            .ignoresSafeArea()
            // The hosting window is outside of the SwiftUI scene that provides the phase.
            .environment(\.scenePhase, .active)
            .environment(\.colorScheme, .dark)
        }
    }
}
