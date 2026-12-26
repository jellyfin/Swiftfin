//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import SwiftUI

struct VideoPlayer: View {

    @Injected(\.mediaPlayerManager)
    private var mediaPlayerManager

    @Router
    private var router

    @State
    private var viewState: ViewState = .init()

    let mediaSession: MediaSession

    @ContentBuilder
    private var audioOnlyArtwork: some View {
        ZStack {
            Color.black

            ImageView(mediaSession.item.imageSources(
                for: .portrait,
                environment: .init(maxWidth: 1920)
            ))
            .failure {
                Color.black
            }
            .aspectRatio(contentMode: .fit)
        }
        .accessibilityHidden(true)
    }

    #if os(iOS)
    @ContentBuilder
    private var remotePlaybackBody: some View {
        VStack(spacing: 16) {
            Image(systemName: "tv")
                .font(.system(size: 56))

            // swiftlint:disable:next nested_l10n
            Text(L10n.castingTo(mediaSession.player?.displayTitle ?? L10n.unknown))
                .font(.title2)

            if mediaSession.state == .playback, !mediaSession.playbackState.isReady {
                Text(L10n.castConnectionSuspended)
                    .font(.callout)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
    }
    #endif

    @ContentBuilder
    var body: some View {
        Container(
            viewState: viewState,
            mediaSession: mediaSession,
            videoSize: { (mediaSession.player as? any VideoMediaPlayer)?.videoState.videoSize ?? .zero }
        ) { videoLayout in
            if mediaSession.isAudioOnly {
                // Keep the video surface mounted and cover it, so the last frame cannot show
                // through when the surface is torn down.
                if let player = mediaSession.player as? any VideoMediaPlayer {
                    return ZStack {
                        player.videoPlayerBody(layout: videoLayout)
                            .eraseToAnyView()
                            .accessibilityHidden(true)
                        audioOnlyArtwork
                    }
                    .eraseToAnyView()
                }

                return audioOnlyArtwork.eraseToAnyView()
            }

            if let player = mediaSession.player as? any VideoMediaPlayer {
                return player.videoPlayerBody(layout: videoLayout)
                    .eraseToAnyView()
                    .accessibilityHidden(true)
                    .eraseToAnyView()
            }

            #if os(iOS)
            if mediaSession.isRemotePlayback {
                return remotePlaybackBody.eraseToAnyView()
            }
            #endif

            return Color.black.eraseToAnyView()
        } playbackControls: {
            PlaybackControls()
        }
        .onAppear {
            if mediaSession.player == nil, mediaSession.state != .stopped {
                mediaSession.attach(player: Defaults[.VideoPlayer.mediaPlayerType].makePlayer())
            }
        }
        .prefersStatusBarHidden(!viewState.isPresentingControls)
        .onChange(of: mediaSession.commandError, initial: true) { _, message in
            guard let message else { return }

            viewState.toastProxy.present(message, systemName: "exclamationmark.triangle")
        }
        .onReceive(mediaSession.playbackItem?.didSkipMediaSegment ?? .init()) { type in
            viewState.toastProxy.present(L10n.skippedSegment(type.displayTitle), systemName: "forward.end.fill")
        }
        .onChange(of: mediaPlayerManager.sleepTimer.deadline) { oldDeadline, newDeadline in
            guard Defaults[.VideoPlayer.sleepTimerAction] == .pause && newDeadline == nil,
                  let oldDeadline,
                  oldDeadline <= .now
            else { return }

            viewState.toastProxy.present(
                L10n.sleepTimer,
                systemName: VideoPlayerActionButton.sleepTimer.secondarySystemImage
            )
        }
        .preference(
            key: PresentationControllerShouldDismissPreferenceKey.self,
            value: viewState.presentationControllerShouldDismiss
        )
        .onChange(of: mediaSession.state, initial: true) { _, newState in
            if newState == .stopped, !viewState.isBeingDismissed {
                router.dismiss()
            }
        }
        .alert(
            L10n.error,
            isPresented: .constant(mediaSession.state == .error)
        ) {
            Button(L10n.retry) { mediaSession.retry() }

            Button(L10n.close, role: .cancel) {
                mediaSession.stop()
                router.dismiss()
            }
        } message: {
            Text(L10n.unableToLoadThisItem)
        }
        .colorScheme(.dark)
        .trackingFrame(for: .layoutContainer)
        .supportedOrientations(.all)
        .ignoresSafeArea()
        .persistentSystemOverlays(.hidden)
        .toolbar(.hidden, for: .navigationBar)
    }
}
