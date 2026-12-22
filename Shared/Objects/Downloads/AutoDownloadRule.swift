//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import Foundation
import SwiftUI
import JellyfinAPI

enum AutoDownloadSourceKind: String, CaseIterable, Codable, Displayable, Hashable, Identifiable, Sendable, Storable {

    case library
    case folder
    case collection
    case playlist
    case series
    case season

    var id: String {
        rawValue
    }

    var displayTitle: String {
        switch self {
        case .library:
            L10n.library
        case .folder:
            L10n.folder
        case .collection:
            L10n.collection
        case .playlist:
            L10n.playlist
        case .series:
            L10n.series
        case .season:
            L10n.season
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }

    var systemImage: String {
        switch self {
        case .library:
            "rectangle.stack.fill"
        case .folder:
            "folder.fill"
        case .collection:
            "square.grid.2x2.fill"
        case .playlist:
            "music.note.list"
        case .series:
            "tv.fill"
        case .season:
            "list.number"
        }
    }

    static func infer(from item: BaseItemDto) -> AutoDownloadSourceKind? {
        switch item.type {
        case .series:
            .series
        case .season:
            .season
        case .boxSet:
            .collection
        case .playlist:
            .playlist
        case .collectionFolder, .userView:
            .library
        case .folder, .aggregateFolder, .manualPlaylistsFolder, .playlistsFolder:
            .folder
        default:
            nil
        }
    }
}

enum AutoDownloadScope: Codable, Displayable, Hashable, Sendable, Storable {

    case allItems
    case unwatchedOnly
    case latestUnwatched(Int)

    var displayTitle: String {
        switch self {
        case .allItems:
            L10n.autoDownloadScopeAll
        case .unwatchedOnly:
            L10n.autoDownloadScopeUnwatched
        case let .latestUnwatched(count):
            L10n.autoDownloadScopeLatestUnwatched(count)
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }

    static let presets: [AutoDownloadScope] = [
        .allItems,
        .unwatchedOnly,
        .latestUnwatched(3),
        .latestUnwatched(5),
        .latestUnwatched(10),
    ]
}

enum WatchedPurgePolicy: String, CaseIterable, Codable, Displayable, Hashable, Identifiable, Sendable, Storable {

    case never
    case immediately
    case after24Hours
    case after7Days

    var id: String {
        rawValue
    }

    var displayTitle: String {
        switch self {
        case .never:
            L10n.never
        case .immediately:
            L10n.deleteAfterWatchedImmediately
        case .after24Hours:
            L10n.deleteAfterWatched24Hours
        case .after7Days:
            L10n.deleteAfterWatched7Days
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }

    var graceInterval: TimeInterval? {
        switch self {
        case .never:
            nil
        case .immediately:
            0
        case .after24Hours:
            86400
        case .after7Days:
            86400 * 7
        }
    }
}

enum DownloadRetentionPreset: Int, CaseIterable, Codable, Displayable, Hashable, Identifiable, Sendable, Storable {

    case never = 0
    case days7 = 7
    case days14 = 14
    case days30 = 30
    case days60 = 60
    case days90 = 90
    case days180 = 180
    case days365 = 365

    var id: Int {
        rawValue
    }

    var days: Int? {
        rawValue > 0 ? rawValue : nil
    }

    var displayTitle: String {
        switch self {
        case .never:
            L10n.never
        case .days365:
            L10n.autoPurgeAfter1Year
        default:
            L10n.autoPurgeAfterDays(rawValue)
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }
}

enum DownloadStorageBudgetPreset: Int64, CaseIterable, Codable, Displayable, Hashable, Identifiable, Sendable, Storable {

    case unlimited = 0
    case gb5 = 5_368_709_120
    case gb10 = 10_737_418_240
    case gb25 = 26_843_545_600
    case gb50 = 53_687_091_200
    case gb100 = 107_374_182_400

    var id: Int64 {
        rawValue
    }

    var bytes: Int64? {
        rawValue > 0 ? rawValue : nil
    }

    var displayTitle: String {
        switch self {
        case .unlimited:
            L10n.unlimited
        default:
            ByteCountFormatter.string(fromByteCount: rawValue, countStyle: .file)
        }
    }

    var displayText: Text {
        Text(displayTitle)
    }
}

/// Subscription rule that automatically keeps a Jellyfin library, folder (e.g. Jellyseerr "Requested"),
/// collection, playlist, series, or season synced offline with an optional retention policy.
struct AutoDownloadRule: Codable, Hashable, Identifiable, Sendable, Storable {

    let id: UUID
    let sourceID: String
    var sourceName: String
    var sourceKind: AutoDownloadSourceKind
    var scope: AutoDownloadScope
    var quality: DownloadQuality
    /// Number of days to keep auto-downloaded files before purging.
    /// `nil` inherits the global default (90 days); `0` keeps forever.
    var retentionDays: Int?
    /// Optional per-rule watched purge override (`nil` inherits global setting).
    var watchedPurgeOverride: WatchedPurgePolicy?
    var isEnabled: Bool
    let createdAt: Date
    var lastSyncedAt: Date?
    var lastSyncedItemCount: Int
    /// Items manually deleted by the user so future syncs do not re-download them.
    var excludedItemIDs: Set<String>

    init(
        id: UUID = UUID(),
        sourceID: String,
        sourceName: String,
        sourceKind: AutoDownloadSourceKind,
        scope: AutoDownloadScope = .allItems,
        quality: DownloadQuality = .original,
        retentionDays: Int? = DownloadRetentionPreset.days90.rawValue,
        watchedPurgeOverride: WatchedPurgePolicy? = nil,
        isEnabled: Bool = true,
        createdAt: Date = .now,
        lastSyncedAt: Date? = nil,
        lastSyncedItemCount: Int = 0,
        excludedItemIDs: Set<String> = []
    ) {
        self.id = id
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.sourceKind = sourceKind
        self.scope = scope
        self.quality = quality
        self.retentionDays = retentionDays
        self.watchedPurgeOverride = watchedPurgeOverride
        self.isEnabled = isEnabled
        self.createdAt = createdAt
        self.lastSyncedAt = lastSyncedAt
        self.lastSyncedItemCount = lastSyncedItemCount
        self.excludedItemIDs = excludedItemIDs
    }
}

struct AutoDownloadPlan: Equatable, Sendable {

    let ruleID: UUID
    let itemsToQueue: [BaseItemDto]
    let matchedItemCount: Int
}

/// Pure planner that evaluates a rule's remote items against existing records & user exclusions.
enum AutoDownloadPlanner {

    static func plan(
        rule: AutoDownloadRule,
        remoteItems: [BaseItemDto],
        existingRecords: [String: DownloadRecord]
    ) -> AutoDownloadPlan {
        guard rule.isEnabled else {
            return AutoDownloadPlan(ruleID: rule.id, itemsToQueue: [], matchedItemCount: 0)
        }

        // Filter to playable media items with valid IDs and server download permission (when present).
        let playable = remoteItems.filter { item in
            guard let id = item.id, !id.isEmpty else { return false }

            if let canDownload = item.canDownload, !canDownload {
                return false
            }

            switch item.type {
            case .movie, .episode, .video, .musicVideo, .audio:
                return true
            default:
                return false
            }
        }

        // Deduplicate BEFORE checking exclusions or applying `latestUnwatched(limit)` so duplicate
        // entries across overlapping library mounts count once and deleting one excludes its twins.
        let eligible = DownloadDeduplicator
            .deduplicate(playable, existingRecords: existingRecords)
            .filter { $0.memberIDs.isDisjoint(with: rule.excludedItemIDs) }
            .map(\.primary)

        let scoped: [BaseItemDto] = switch rule.scope {
        case .allItems:
            eligible
        case .unwatchedOnly:
            eligible.filter { $0.userData?.isPlayed != true }
        case let .latestUnwatched(limit):
            Array(
                eligible
                    .filter { $0.userData?.isPlayed != true }
                    .sorted(by: Self.playbackOrder)
                    .prefix(max(1, limit))
            )
        }

        let toQueue = scoped.filter { item in
            guard let existing = DownloadDeduplicator.matchingMediaRecord(for: item, in: existingRecords) else {
                return true
            }

            // Re-queue missing items, but skip items already completed or in flight.
            switch existing.state {
            case .missing:
                return true
            case .queued, .waiting, .downloading, .paused, .processing, .completed, .failed:
                return false
            }
        }

        return AutoDownloadPlan(
            ruleID: rule.id,
            itemsToQueue: toQueue,
            matchedItemCount: scoped.count
        )
    }

    /// Sorts episodes in natural season/episode order, falling back to dateCreated/premiereDate descending for movies.
    private static func playbackOrder(_ lhs: BaseItemDto, _ rhs: BaseItemDto) -> Bool {
        if lhs.type == .episode, rhs.type == .episode {
            let lhsSeason = lhs.parentIndexNumber ?? Int.max
            let rhsSeason = rhs.parentIndexNumber ?? Int.max
            if lhsSeason != rhsSeason {
                return lhsSeason < rhsSeason
            }
            let lhsEpisode = lhs.indexNumber ?? Int.max
            let rhsEpisode = rhs.indexNumber ?? Int.max
            if lhsEpisode != rhsEpisode {
                return lhsEpisode < rhsEpisode
            }
        }

        let lhsDate = lhs.dateCreated ?? lhs.premiereDate ?? .distantPast
        let rhsDate = rhs.dateCreated ?? rhs.premiereDate ?? .distantPast
        return lhsDate > rhsDate
    }
}
