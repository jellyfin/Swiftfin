//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

@MainActor
protocol IndexedMediaPlayerQueue: MediaPlayerQueue {

    var currentIndex: Int? { get }
    var mediaSession: MediaSession? { get }
}

extension IndexedMediaPlayerQueue {

    var currentEntryID: ItemEntry.ID? {
        currentIndex.map { items[$0].id }
    }

    private var nextEntry: ItemEntry? {
        currentIndex.flatMap { items[safe: $0 + 1] }
    }

    private var previousEntry: ItemEntry? {
        currentIndex.flatMap { items[safe: $0 - 1] }
    }

    var hasNextItem: Bool {
        nextEntry != nil
    }

    var hasPreviousItem: Bool {
        previousEntry != nil
    }

    var nextItem: PlaybackIntent? {
        nextEntry.map(makeIntent(for:))
    }

    var previousItem: PlaybackIntent? {
        previousEntry.map(makeIntent(for:))
    }

    func select(_ entry: ItemEntry) {
        guard items.contains(entry) else { return }

        mediaSession?.playNewItem(intent: makeIntent(for: entry))
    }

    private func makeIntent(for entry: ItemEntry) -> PlaybackIntent {
        var configuration = MediaPlaybackConfiguration()
        configuration.startSeconds = .zero
        if let mediaSession {
            configuration.requestedBitrate = mediaSession.playbackBitrate
        }

        return PlaybackIntent(item: entry.snapshot, configuration: configuration, queue: self)
    }
}
