//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

#if os(iOS)
extension VideoPlayer.PlaybackControls.Toolbar.ActionButtons {

    struct Rotate: View {

        @Environment(ViewState.self)
        private var viewState

        @ContentBuilder
        var body: some View {
            Button(
                L10n.rotate,
                systemImage: VideoPlayerActionButton.rotate.systemImage
            ) {
                viewState.rotate()
            }
            .accessibilityIdentifier("rotatePlayerButton")
        }
    }
}
#endif
