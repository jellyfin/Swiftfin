//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import Foundation
import JellyfinAPI

/// Queued user-data or watch-progress mutation recorded while offline,
/// flushed automatically to Jellyfin once connectivity is restored.
struct OfflineProgressMutation: Codable, Hashable, Identifiable, Sendable, Storable {

    enum Category: String, Codable, Hashable, Sendable {

        case playbackPosition
        case playedStatus
        case favoriteStatus
    }

    enum Kind: Codable, Hashable, Sendable {

        case playbackPosition(ticks: Int64, played: Bool)
        case markPlayed(Bool)
        case markFavorite(Bool)

        var category: Category {
            switch self {
            case .playbackPosition:
                .playbackPosition
            case .markPlayed:
                .playedStatus
            case .markFavorite:
                .favoriteStatus
            }
        }
    }

    let id: UUID
    let userID: String
    let itemID: String
    let kind: Kind
    let timestamp: Date

    init(
        id: UUID = UUID(),
        userID: String,
        itemID: String,
        kind: Kind,
        timestamp: Date = .now
    ) {
        self.id = id
        self.userID = userID
        self.itemID = itemID
        self.kind = kind
        self.timestamp = timestamp
    }
}

/// Pure coalescing logic and local UserData applier for offline watch state & progress sync.
enum OfflineProgressSyncEngine {

    /// Percentage threshold matching Jellyfin's default watched cutoff (90%).
    static let watchedCompletionThreshold: Double = 0.90

    /// Enqueues a mutation while coalescing any older pending mutation for the same `(userID, itemID, category)`.
    static func enqueue(
        _ mutation: OfflineProgressMutation,
        into queue: [OfflineProgressMutation]
    ) -> [OfflineProgressMutation] {
        var result = queue.filter { existing in
            !(existing.userID == mutation.userID &&
                existing.itemID == mutation.itemID &&
                existing.kind.category == mutation.kind.category)
        }
        result.append(mutation)
        return result.sorted { $0.timestamp < $1.timestamp }
    }

    /// Applies a playback position update to a local `BaseItemDto` and returns whether it transitioned to watched.
    static func applyPlaybackPosition(
        ticks: Int64,
        runtimeTicks: Int64?,
        to item: inout BaseItemDto,
        now: Date = .now
    ) -> Bool {
        var userData = item.userData ?? UserItemDataDto(key: item.id ?? "")
        let isCompleted: Bool = if let runtimeTicks, runtimeTicks > 0 {
            Double(ticks) / Double(runtimeTicks) >= watchedCompletionThreshold
        } else {
            false
        }

        if isCompleted {
            userData.isPlayed = true
            userData.playbackPositionTicks = 0
            userData.playedPercentage = 100
            userData.playCount = (userData.playCount ?? 0) + 1
            userData.lastPlayedDate = now
        } else {
            userData.playbackPositionTicks = Int(max(0, ticks))
            if let runtimeTicks, runtimeTicks > 0 {
                userData.playedPercentage = min(100, (Double(ticks) / Double(runtimeTicks)) * 100)
            }
            userData.lastPlayedDate = now
        }

        item.userData = userData
        return isCompleted
    }

    static func applyPlayed(_ isPlayed: Bool, to item: inout BaseItemDto, now: Date = .now) {
        var userData = item.userData ?? UserItemDataDto(key: item.id ?? "")
        userData.isPlayed = isPlayed
        userData.playbackPositionTicks = 0
        userData.playedPercentage = isPlayed ? 100 : 0
        if isPlayed {
            userData.lastPlayedDate = now
        }
        item.userData = userData
    }

    static func applyFavorite(_ isFavorite: Bool, to item: inout BaseItemDto) {
        var userData = item.userData ?? UserItemDataDto(key: item.id ?? "")
        userData.isFavorite = isFavorite
        item.userData = userData
    }
}
