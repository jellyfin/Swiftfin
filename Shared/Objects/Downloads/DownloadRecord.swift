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
