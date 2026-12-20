//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer.PlaybackControls.Toolbar.ActionButtons {

    struct AutoPlay: View {

        @AdaptiveLayout
        private var viewLayout

        @ViewContextContains(.isInMenu)
        private var isInMenu

        @Environment(MediaSession.self)
        private var mediaSession

        @Toaster
        private var toaster

        @ContentBuilder
        var body: some View {
            let userSession = mediaSession.userSession
            let isAutoPlayEnabled = userSession.isAutoPlayEnabled
            let autoPlay = VideoPlayerActionButton.autoPlay

            Button {
                Task { [toaster] in
                    let enabled = !userSession.isAutoPlayEnabled
                    toaster.present(
                        "\(L10n.autoPlay) \(enabled ? L10n.on : L10n.off)",
                        systemName: enabled ? "play.circle.fill" : "stop.circle"
                    )

                    do {
                        try await userSession.setAutoPlay(enabled)
                    } catch {
                        toaster.present(error.localizedDescription, systemName: "exclamationmark.triangle")
                    }
                }
            } label: {
                Label(
                    L10n.autoPlay,
                    systemImage: isAutoPlayEnabled ? autoPlay.systemImage : autoPlay.secondarySystemImage
                )

                if isInMenu {
                    Text(isAutoPlayEnabled ? L10n.on : L10n.off)
                }
            }
            .accessibilityValue(isAutoPlayEnabled ? L10n.on : L10n.off)
            .if(isInMenu && !viewLayout.isLarge) { button in
                button
                    .id(isAutoPlayEnabled)
            }
            .disabled(mediaSession.queue == nil)
        }
    }
}
