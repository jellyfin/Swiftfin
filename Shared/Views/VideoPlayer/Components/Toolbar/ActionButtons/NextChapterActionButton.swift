//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer.PlaybackControls.Toolbar.ActionButtons {

    struct NextChapter: View {

        @Environment(MediaSession.self)
        private var mediaSession

        @ContentBuilder
        var body: some View {
            Button(
                L10n.nextChapter,
                systemImage: VideoPlayerActionButton.nextChapter.systemImage
            ) {
                guard let start = mediaSession.nextChapterStart, mediaSession.seek(to: start) else { return }

                mediaSession.setPlaybackRequestStatus(status: .playing)
            }
            .disabled(!mediaSession.can(.playNextChapter))
        }
    }
}
