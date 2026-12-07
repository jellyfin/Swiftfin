//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

/// Hosts an `ItemView` for a navigation route.
///
/// When playback started from an episode's page moves on to other episodes,
/// the page is swapped for the episode that was last playing once the player stops,
/// so backing out of the player lands on what was just watched.
struct ItemRouteView: View {

    @State
    private var provider: ItemContentGroupProvider
    @State
    private var playbackSession: MediaSession?

    init(provider: ItemContentGroupProvider) {
        self._provider = State(initialValue: provider)
    }

    private func playbackDidStart(_ session: MediaSession) {
        // Only follow playback that this page started for its own item
        guard session.intent.item.id == provider.id else { return }

        playbackSession = session
    }

    private func playbackDidStop() {
        guard let playbackSession else { return }

        self.playbackSession = nil

        let lastItem = playbackSession.item

        guard provider.item.type == .episode,
              lastItem.type == .episode,
              let lastItemID = lastItem.id,
              lastItemID != provider.id
        else { return }

        provider = ItemContentGroupProvider(item: lastItem)
    }

    var body: some View {
        ItemView(provider: provider)
            .id(provider.id)
            .environment(\.playbackDidStart, playbackDidStart)
            .onChange(of: playbackSession?.state) { _, newState in
                if newState == .stopped {
                    playbackDidStop()
                }
            }
    }
}
