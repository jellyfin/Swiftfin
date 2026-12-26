//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(iOS)

import SwiftUI

extension VideoPlayer.PlaybackControls.Toolbar.ActionButtons {

    struct AudioOnly: View {

        @ViewContextContains(.isInMenu)
        private var isInMenu

        @Environment(MediaSession.self)
        private var mediaSession

        @Toaster
        private var toaster

        @ContentBuilder
        var body: some View {
            if !mediaSession.isRemotePlayback {
                let isAudioOnly = mediaSession.isAudioOnly
                let audioOnly = VideoPlayerActionButton.audioOnly

                Button {
                    let enabled = !mediaSession.isAudioOnly
                    toaster.present(
                        "\(L10n.audioOnly) \(enabled ? L10n.on : L10n.off)",
                        systemName: enabled ? audioOnly.systemImage : audioOnly.secondarySystemImage
                    )

                    mediaSession.setAudioOnly(enabled)
                } label: {
                    Label(
                        L10n.audioOnly,
                        systemImage: isAudioOnly ? audioOnly.secondarySystemImage : audioOnly.systemImage
                    )

                    if isInMenu {
                        Text(isAudioOnly ? L10n.on : L10n.off)
                    }
                }
                .accessibilityValue(isAudioOnly ? L10n.on : L10n.off)
            }
        }
    }
}

#endif
