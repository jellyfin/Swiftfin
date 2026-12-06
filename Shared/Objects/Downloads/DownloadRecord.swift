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

enum DownloadRecordKind: String, Codable, Hashable, Sendable {

    /// Playable media item (Movie, Episode, Video, MusicVideo, Audio).
    case media
    /// Cached parent container metadata (Series, Season, BoxSet, Playlist, Folder).
    case container
}

struct DownloadedSubtitle: Codable, Hashable, Identifiable, Sendable {

    let streamIndex: Int
    let language: String?
    let displayTitle: String
    let codec: String?
    let isForced: Bool
    let isDefault: Bool
    let relativePath: String

    var id: Int {
        streamIndex
    }
}

struct DownloadRecord: Codable, Hashable, Identifiable, Sendable, Storable {

    let id: String
    let userID: String
    let serverID: String
    var item: BaseItemDto
    var kind: DownloadRecordKind
    var parentIDs: [String]
    var options: DownloadOptions
    var state: DownloadTaskState
    var origin: DownloadOrigin
    var isPinned: Bool

    var relativeDirectoryPath: String
    var relativeMediaFilePath: String?
    var downloadedSubtitles: [DownloadedSubtitle]
    var downloadedImages: [String: String]
    var expectedFileSize: Int64?
    var actualFileSize: Int64
    var playSessionID: String?
    var resumeDataRelativePath: String?

    let createdAt: Date
    var completedAt: Date?
    var lastPlayedAt: Date?
    var watchedAt: Date?
    var customRetentionDays: Int?

    init(
        id: String,
        userID: String,
        serverID: String,
        item: BaseItemDto,
        kind: DownloadRecordKind,
        parentIDs: [String] = [],
        options: DownloadOptions = .direct(),
        state: DownloadTaskState = .queued,
        origin: DownloadOrigin = .manual,
        isPinned: Bool = false,
        relativeDirectoryPath: String,
        relativeMediaFilePath: String? = nil,
        downloadedSubtitles: [DownloadedSubtitle] = [],
        downloadedImages: [String: String] = [:],
        expectedFileSize: Int64? = nil,
        actualFileSize: Int64 = 0,
        playSessionID: String? = nil,
        resumeDataRelativePath: String? = nil,
        createdAt: Date = .now,
        completedAt: Date? = nil,
        lastPlayedAt: Date? = nil,
        watchedAt: Date? = nil,
        customRetentionDays: Int? = nil
    ) {
        self.id = id
        self.userID = userID
        self.serverID = serverID
        self.item = item
        self.kind = kind
        self.parentIDs = parentIDs
        self.options = options
        self.state = state
        self.origin = origin
        self.isPinned = isPinned
        self.relativeDirectoryPath = relativeDirectoryPath
        self.relativeMediaFilePath = relativeMediaFilePath
        self.downloadedSubtitles = downloadedSubtitles
        self.downloadedImages = downloadedImages
        self.expectedFileSize = expectedFileSize
        self.actualFileSize = actualFileSize
        self.playSessionID = playSessionID
        self.resumeDataRelativePath = resumeDataRelativePath
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.lastPlayedAt = lastPlayedAt
        self.watchedAt = watchedAt
        self.customRetentionDays = customRetentionDays
    }

    var isMedia: Bool {
        kind == .media
    }

    var isCompletedMedia: Bool {
        kind == .media && state.isCompleted && relativeMediaFilePath != nil
    }

    var displaySizeBytes: Int64 {
        if actualFileSize > 0 {
            return actualFileSize
        }

        if state.totalBytes > 0 {
            return state.totalBytes
        }

        return expectedFileSize ?? 0
    }

    /// Computes expiration date using rule/custom retention days or global default retention days.
    func expirationDate(
        ruleRetentionDays: Int?,
        globalDefaultDays: Int?,
        applyToManualDownloads: Bool
    ) -> Date? {
        guard isMedia, !isPinned, let completedAt else {
            return nil
        }

        if origin == .manual, !applyToManualDownloads, customRetentionDays == nil {
            return nil
        }

        let effectiveDays: Int? = if let customRetentionDays {
            customRetentionDays > 0 ? customRetentionDays : nil
        } else if let ruleRetentionDays {
            ruleRetentionDays > 0 ? ruleRetentionDays : nil
        } else if let globalDefaultDays {
            globalDefaultDays > 0 ? globalDefaultDays : nil
        } else {
            nil
        }

        guard let days = effectiveDays, days > 0 else {
            return nil
        }

        return Calendar.current.date(byAdding: .day, value: days, to: completedAt)
    }

    func daysUntilExpiration(
        now: Date = .now,
        ruleRetentionDays: Int?,
        globalDefaultDays: Int?,
        applyToManualDownloads: Bool
    ) -> Int? {
        guard let expiry = expirationDate(
            ruleRetentionDays: ruleRetentionDays,
            globalDefaultDays: globalDefaultDays,
            applyToManualDownloads: applyToManualDownloads
        ) else {
            return nil
        }

        let seconds = expiry.timeIntervalSince(now)
        return max(0, Int(ceil(seconds / 86400)))
    }
}

struct DownloadEventLogEntry: Codable, Hashable, Identifiable, Sendable {

    let id: UUID
    let timestamp: Date
    let itemID: String
    let itemName: String
    let status: String
    let detail: String?

    init(
        id: UUID = UUID(),
        timestamp: Date = .now,
        itemID: String,
        itemName: String,
        status: String,
        detail: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.itemID = itemID
        self.itemName = itemName
        self.status = status
        self.detail = detail
    }
}

/// Deduplicates playable items across overlapping library mounts, playlists, hardlinks,
/// or multiple rules when Jellyfin assigns different item IDs to the same underlying file.
enum DownloadDeduplicator {

    struct Group: Sendable {

        let primary: BaseItemDto
        let memberIDs: Set<String>
    }

    static func normalizedID(_ id: String) -> String {
        id.replacing("-", with: "").lowercased()
    }

    /// Returns stable file/content identity keys (excluding `item.id`) for a playable item.
    static func contentKeys(for item: BaseItemDto, mediaSourceID: String? = nil) -> Set<String> {
        var keys = Set<String>()
        let source = selectedMediaSource(for: item, mediaSourceID: mediaSourceID)
        let size = source?.size.map(Int64.init)
        let ticks = (source?.runTimeTicks ?? item.runTimeTicks).map(Int64.init)

        if let eTag = source?.eTag?.trimmingCharacters(in: .whitespacesAndNewlines), !eTag.isEmpty {
            let loweredTag = eTag.lowercased()
            if let size, size > 0 {
                keys.insert("etag:\(loweredTag)|size:\(size)")
            } else {
                keys.insert("etag:\(loweredTag)")
            }
        }

        if let rawPath = (source?.path ?? item.path)?.trimmingCharacters(in: .whitespacesAndNewlines), !rawPath.isEmpty {
            keys.insert("path:\(rawPath.lowercased())")

            let fileName = (rawPath as NSString).lastPathComponent.lowercased()
            if !fileName.isEmpty, let size, size > 0, let ticks, ticks > 0 {
                keys.insert("file:\(fileName)|size:\(size)|ticks:\(ticks)")
            }
        }

        return keys
    }

    static func allKeys(for item: BaseItemDto, mediaSourceID: String? = nil) -> Set<String> {
        var keys = contentKeys(for: item, mediaSourceID: mediaSourceID)
        if let id = item.id, !id.isEmpty {
            keys.insert("id:\(normalizedID(id))")
        }
        return keys
    }

    static func allKeys(for record: DownloadRecord) -> Set<String> {
        var keys = allKeys(for: record.item, mediaSourceID: record.options.mediaSourceID)
        keys.insert("id:\(normalizedID(record.id))")
        return keys
    }

    /// Finds an existing media record representing the same item ID or underlying media file.
    static func matchingMediaRecord(
        for item: BaseItemDto,
        mediaSourceID: String? = nil,
        in recordsByID: [String: DownloadRecord]
    ) -> DownloadRecord? {
        if let id = item.id, let direct = recordsByID[id], direct.isMedia {
            return direct
        }

        let candidateKeys = allKeys(for: item, mediaSourceID: mediaSourceID)
        guard !candidateKeys.isEmpty else { return nil }

        let matches = recordsByID.values.filter { record in
            record.isMedia && !candidateKeys.isDisjoint(with: allKeys(for: record))
        }
        return matches.max(by: isLowerPriorityRecord)
    }

    /// Groups duplicate remote items (by normalized ID, `MediaSource.eTag`, path, or
    /// `(filename, size, runTimeTicks)`) and returns one deterministic canonical item per group.
    static func deduplicate(
        _ items: [BaseItemDto],
        existingRecords: [String: DownloadRecord] = [:]
    ) -> [Group] {
        var groups: [[BaseItemDto]] = []
        var keyToGroupIndex: [String: Int] = [:]

        for item in items {
            let keys = allKeys(for: item)
            let matchedIndices = Set(keys.compactMap { keyToGroupIndex[$0] }).sorted()

            if let primaryIndex = matchedIndices.first {
                groups[primaryIndex].append(item)
                for extraIndex in matchedIndices.dropFirst().reversed() {
                    let moved = groups[extraIndex]
                    groups[extraIndex] = []
                    groups[primaryIndex].append(contentsOf: moved)
                    for movedItem in moved {
                        for key in allKeys(for: movedItem) {
                            keyToGroupIndex[key] = primaryIndex
                        }
                    }
                }
                for key in keys {
                    keyToGroupIndex[key] = primaryIndex
                }
            } else {
                let newIndex = groups.count
                groups.append([item])
                for key in keys {
                    keyToGroupIndex[key] = newIndex
                }
            }
        }

        return groups.compactMap { members in
            guard !members.isEmpty else { return nil }

            let memberIDs = Set(members.compactMap(\.id).filter { !$0.isEmpty })
            let primary = members.max { lhs, rhs in
                isLowerPriorityItem(lhs, than: rhs, existingRecords: existingRecords)
            } ?? members[0]
            return Group(primary: primary, memberIDs: memberIDs)
        }
    }

    /// Returns duplicate media record IDs to drop when cleaning up previously persisted state.
    static func duplicateRecordIDs(in recordsByID: [String: DownloadRecord]) -> [String] {
        let media = recordsByID.values.filter(\.isMedia)
        var groups: [[DownloadRecord]] = []
        var keyToGroupIndex: [String: Int] = [:]

        for record in media {
            let keys = allKeys(for: record)
            let matchedIndices = Set(keys.compactMap { keyToGroupIndex[$0] }).sorted()

            if let primaryIndex = matchedIndices.first {
                groups[primaryIndex].append(record)
                for extraIndex in matchedIndices.dropFirst().reversed() {
                    let moved = groups[extraIndex]
                    groups[extraIndex] = []
                    groups[primaryIndex].append(contentsOf: moved)
                    for movedRecord in moved {
                        for key in allKeys(for: movedRecord) {
                            keyToGroupIndex[key] = primaryIndex
                        }
                    }
                }
                for key in keys {
                    keyToGroupIndex[key] = primaryIndex
                }
            } else {
                let newIndex = groups.count
                groups.append([record])
                for key in keys {
                    keyToGroupIndex[key] = newIndex
                }
            }
        }

        var redundantIDs: [String] = []
        for members in groups where members.count > 1 {
            guard let keeper = members.max(by: isLowerPriorityRecord) else { continue }

            for record in members where record.id != keeper.id {
                redundantIDs.append(record.id)
            }
        }
        return redundantIDs
    }

    private static func selectedMediaSource(for item: BaseItemDto, mediaSourceID: String?) -> MediaSourceInfo? {
        guard let sources = item.mediaSources, !sources.isEmpty else { return nil }

        if let mediaSourceID, let match = sources.first(where: { $0.id == mediaSourceID }) {
            return match
        }
        return sources[0]
    }

    private static func stateRank(_ state: DownloadTaskState) -> Int {
        switch state {
        case .completed: 7
        case .processing: 6
        case .downloading: 5
        case .paused: 4
        case .waiting: 3
        case .queued: 2
        case .failed: 1
        case .missing: 0
        }
    }

    private static func isLowerPriorityRecord(_ lhs: DownloadRecord, _ rhs: DownloadRecord) -> Bool {
        let lhsRank = stateRank(lhs.state)
        let rhsRank = stateRank(rhs.state)
        if lhsRank != rhsRank {
            return lhsRank < rhsRank
        }

        if lhs.state.progress != rhs.state.progress {
            return lhs.state.progress < rhs.state.progress
        }
        if lhs.actualFileSize != rhs.actualFileSize {
            return lhs.actualFileSize < rhs.actualFileSize
        }
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt > rhs.createdAt
        }
        return lhs.id > rhs.id
    }

    private static func isLowerPriorityItem(
        _ lhs: BaseItemDto,
        than rhs: BaseItemDto,
        existingRecords: [String: DownloadRecord]
    ) -> Bool {
        let lhsExistingRank = lhs.id.flatMap { existingRecords[$0] }.map { stateRank($0.state) + 1 } ?? 0
        let rhsExistingRank = rhs.id.flatMap { existingRecords[$0] }.map { stateRank($0.state) + 1 } ?? 0
        if lhsExistingRank != rhsExistingRank {
            return lhsExistingRank < rhsExistingRank
        }

        let lhsPlayed = lhs.userData?.isPlayed == true ? 1 : 0
        let rhsPlayed = rhs.userData?.isPlayed == true ? 1 : 0
        if lhsPlayed != rhsPlayed {
            return lhsPlayed < rhsPlayed
        }

        let lhsPos = lhs.userData?.playbackPositionTicks ?? 0
        let rhsPos = rhs.userData?.playbackPositionTicks ?? 0
        if lhsPos != rhsPos {
            return lhsPos < rhsPos
        }

        return (lhs.id ?? "") > (rhs.id ?? "")
    }
}
